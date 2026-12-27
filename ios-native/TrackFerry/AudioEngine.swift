import AVFoundation
import Foundation
import MediaPlayer
import SwiftUI

// MARK: - Bearer Stream Resource Loader

private final class StreamRequestHandler: NSObject, URLSessionDataDelegate {
    private let loadingRequest: AVAssetResourceLoadingRequest
    private var task: URLSessionTask?
    private var session: URLSession?

    init(_ loadingRequest: AVAssetResourceLoadingRequest, realURL: URL, token: String) {
        self.loadingRequest = loadingRequest
        super.init()
        var req = URLRequest(url: realURL)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let dr = loadingRequest.dataRequest, dr.requestedLength > 0 {
            let start = dr.requestedOffset
            let end = start + Int64(dr.requestedLength) - 1
            req.setValue("bytes=\(start)-\(end)", forHTTPHeaderField: "Range")
        }
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        self.session = session
        let task = session.dataTask(with: req)
        self.task = task
        task.resume()
    }

    func cancel() {
        task?.cancel()
        session?.invalidateAndCancel()
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask,
                    didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            loadingRequest.finishLoading(with: APIError.http(
                (response as? HTTPURLResponse)?.statusCode ?? 0, "stream", "音频流读取失败"
            ))
            completionHandler(.cancel)
            return
        }
        if let info = loadingRequest.contentInformationRequest {
            info.contentType = http.mimeType ?? "audio/mpeg"
            info.isByteRangeAccessSupported = true
            var total = http.expectedContentLength
            if let cr = http.value(forHTTPHeaderField: "Content-Range"),
               let afterSlash = cr.split(separator: "/").last,
               let parsed = Int64(afterSlash) {
                total = parsed
            }
            if total > 0 { info.contentLength = total }
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        loadingRequest.dataRequest?.respond(with: data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error = error {
            loadingRequest.finishLoading(with: error)
        } else {
            loadingRequest.finishLoading()
        }
        session.invalidateAndCancel()
    }
}

private final class BearerResourceLoader: NSObject, AVAssetResourceLoaderDelegate {
    let realURL: URL
    let token: String
    private var handlers: [AVAssetResourceLoadingRequest: StreamRequestHandler] = [:]

    init(realURL: URL, token: String) {
        self.realURL = realURL
        self.token = token
        super.init()
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest) -> Bool {
        guard loadingRequest.request.url?.scheme == "tfstream" else { return false }
        handlers[loadingRequest] = StreamRequestHandler(loadingRequest, realURL: realURL, token: token)
        return true
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        didCancel loadingRequest: AVAssetResourceLoadingRequest) {
        handlers.removeValue(forKey: loadingRequest)?.cancel()
    }
}

// MARK: - Audio Engine

@MainActor
final class AudioEngine: NSObject, ObservableObject {
    static let shared = AudioEngine()

    @Published var queue: [TFTrack] = []
    @Published var currentIndex: Int = -1
    @Published var isPlaying = false
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var mode: String = "loop"
    @Published var errorMessage: String?

    private var player: AVPlayer?
    private var timeObserver: Any?
    private var resourceLoader: BearerResourceLoader?
    private var sessionID: String?
    private var sessionRev: Int64 = 0
    private var sessionCheck: String?
    private var coverCache: [String: UIImage] = [:]

    var currentTrack: TFTrack? {
        guard currentIndex >= 0, currentIndex < queue.count else { return nil }
        return queue[currentIndex]
    }

    override init() {
        super.init()
        setupRemoteCommands()
        NotificationCenter.default.addObserver(
            self, selector: #selector(itemDidEnd),
            name: .AVPlayerItemDidPlayToEndTime, object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(itemFailed),
            name: .AVPlayerItemFailedToPlayToEndTime, object: nil
        )
    }

    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.play() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.toggle() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.next() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previous() }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(to: e.positionTime) }
            return .success
        }
    }

    func play(queue items: [TFTrack], startIndex: Int = 0, source: PlaySessionSource? = nil) {
        guard !items.isEmpty else { return }
        let start = max(0, min(startIndex, items.count - 1))
        let listChanged = self.queue != items
        self.queue = items
        self.currentIndex = start
        self.errorMessage = nil
        self.sessionID = nil
        if listChanged, let source = source {
            Task { await createSession(source: source, startIndex: start) }
        }
        loadCurrent()
    }

    func play(at index: Int) {
        guard index >= 0, index < queue.count else { return }
        currentIndex = index
        loadCurrent()
    }

    func play() {
        guard player != nil else {
            if !queue.isEmpty { loadCurrent() }
            return
        }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        player?.play()
        isPlaying = true
    }

    func pause() {
        player?.pause()
        isPlaying = false
    }

    func toggle() {
        if isPlaying { pause() } else { play() }
    }

    func next() {
        guard !queue.isEmpty else { return }
        if mode == "one" {
            seek(to: 0)
            play()
            return
        }
        if currentIndex + 1 < queue.count {
            currentIndex += 1
            loadCurrent()
        } else if mode == "order" {
            pause()
        } else {
            currentIndex = 0
            loadCurrent()
        }
    }

    func previous() {
        guard !queue.isEmpty else { return }
        if currentTime > 4 {
            seek(to: 0)
            return
        }
        if currentIndex > 0 {
            currentIndex -= 1
        } else {
            currentIndex = mode == "order" ? 0 : max(0, queue.count - 1)
        }
        loadCurrent()
    }

    func seek(to seconds: Double) {
        guard let player = player else { return }
        let clamped = max(0, min(seconds, duration))
        player.seek(to: CMTime(seconds: clamped, preferredTimescale: 600))
        currentTime = clamped
        updateNowPlaying()
    }

    func setMode(_ value: String) {
        mode = value
        Task {
            try? await sendOps([
                PlaySessionOp(op: "mode", key: UUID().uuidString, slot: nil, round: nil,
                              position_ms: nil, seq: nil, paused: nil, mode: value)
            ])
        }
    }

    func remove(at index: Int) {
        guard index >= 0, index < queue.count else { return }
        queue.remove(at: index)
        if queue.isEmpty {
            stop()
            return
        }
        if index < currentIndex {
            currentIndex -= 1
        } else if index == currentIndex {
            currentIndex = min(currentIndex, queue.count - 1)
            loadCurrent()
        }
    }

    func reorder(from source: Int, to destination: Int) {
        guard source >= 0, source < queue.count, destination >= 0, destination < queue.count else { return }
        let moved = queue.remove(at: source)
        queue.insert(moved, at: destination)
        if source == currentIndex {
            currentIndex = destination
        } else if source < currentIndex && destination >= currentIndex {
            currentIndex -= 1
        } else if source > currentIndex && destination <= currentIndex {
            currentIndex += 1
        }
    }

    func stop() {
        player?.pause()
        player = nil
        resourceLoader = nil
        isPlaying = false
        currentTime = 0
        duration = 0
        currentIndex = -1
        queue = []
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func loadCurrent() {
        guard let track = currentTrack,
              let realURL = APIClient.shared.streamURL(
                  ref: track.streamRef,
                  quality: AuthStore.shared.quality,
                  title: track.title,
                  artist: track.artist
              ),
              var comp = URLComponents(url: realURL, resolvingAgainstBaseURL: false) else {
            errorMessage = "无法构造音频地址"
            return
        }
        comp.scheme = "tfstream"
        guard let disguised = comp.url else { return }

        if let observer = timeObserver { player?.removeTimeObserver(observer) }
        let asset = AVURLAsset(url: disguised)
        let loader = BearerResourceLoader(realURL: realURL, token: AuthStore.shared.token)
        asset.resourceLoader.setDelegate(loader, queue: DispatchQueue.main)
        resourceLoader = loader
        let item = AVPlayerItem(asset: asset)
        if player == nil {
            player = AVPlayer(playerItem: item)
        } else {
            player?.replaceCurrentItem(with: item)
        }
        currentTime = 0
        duration = track.durationMS > 0 ? Double(track.durationMS) / 1000.0 : 0
        installTimeObserver()
        updateNowPlaying()
        play()
    }

    private func installTimeObserver() {
        guard let player = player else { return }
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            Task { @MainActor in
                guard let self = self else { return }
                self.currentTime = time.seconds
                if let d = self.player?.currentItem?.duration.seconds, d.isFinite, d > 0 {
                    self.duration = d
                }
            }
        }
    }

    @objc private nonisolated func itemDidEnd() {
        Task { @MainActor in self.next() }
    }

    @objc private nonisolated func itemFailed(_ note: Notification) {
        let err = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
        let message = err?.localizedDescription ?? "这首歌暂时放不了"
        Task { @MainActor in
            self.errorMessage = message
            self.isPlaying = false
        }
    }

    private func updateNowPlaying() {
        guard let track = currentTrack else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyAlbumTitle: track.album,
            MPMediaItemPropertyPlaybackDuration: max(duration, Double(track.durationMS) / 1000.0),
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
        if !track.cover.isEmpty, let image = coverCache[track.cover] {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        prefetchCover(track.cover)
    }

    private func prefetchCover(_ id: String) {
        guard !id.isEmpty, coverCache[id] == nil,
              let url = APIClient.shared.coverURL(id: id, size: 600) else { return }
        let token = AuthStore.shared.token
        Task.detached { [weak self] in
            var req = URLRequest(url: url)
            if !token.isEmpty { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
            guard let data = try? await URLSession.shared.data(for: req).0,
                  let image = UIImage(data: data) else { return }
            await MainActor.run {
                guard let self = self else { return }
                self.coverCache[id] = image
                if self.currentTrack?.cover == id { self.updateNowPlaying() }
            }
        }
    }

    // MARK: - Server Play Session (best effort)

    private func createSession(source: PlaySessionSource, startIndex: Int) async {
        guard let first = currentTrack else { return }
        let key = UUID().uuidString
        var body: [String: Any] = [
            "key": key,
            "source": (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(source))) ?? ["type": "songs"],
            "mode": mode,
        ]
        if first.isOnline {
            let online = first.streamRef.hasPrefix("online:") ? String(first.streamRef.dropFirst("online:".count)) : first.streamRef
            body["online"] = online
        } else if let id = Int64(first.streamRef) {
            body["track_id"] = id
        }
        do {
            let resp: PlaySessionResponse = try await APIClient.shared.request(
                "/api/client/v1/play-sessions", method: "POST", body: body
            )
            sessionID = resp.id
            sessionRev = resp.rev ?? 0
            sessionCheck = resp.check
        } catch {
            // 旧服务端不支持时仅本机播放
            sessionID = nil
        }
    }

    private func sendOps(_ ops: [PlaySessionOp]) async throws {
        guard let sid = sessionID else { return }
        let payload = PlaySessionOpsRequest(rev: sessionRev, check: sessionCheck, ops: ops)
        let data = try JSONEncoder().encode(payload)
        let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        let resp: PlaySessionResponse = try await APIClient.shared.request(
            "/api/client/v1/play-sessions/\(sid)/ops", method: "POST", body: obj
        )
        if let rev = resp.rev { sessionRev = rev }
        if let check = resp.check { sessionCheck = check }
    }
}
