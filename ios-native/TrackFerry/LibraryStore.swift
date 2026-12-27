import Foundation

@MainActor
final class LibraryStore: ObservableObject {
    static let shared = LibraryStore()

    @Published var tracks: [ClientTrack] = []
    @Published var albums: [AlbumSummary] = []
    @Published var artists: [ArtistSummary] = []
    @Published var playlists: [PlaylistSummary] = []
    @Published var isSyncing = false
    @Published var lastError: String?
    @Published var lastSyncAt: Date?

    private var version: Int64 = 0
    private var catalogTag: String = ""
    private var trackIndex: [Int64: ClientTrack] = [:]
    private let mirrorURL: URL

    init() {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        mirrorURL = dir.appendingPathComponent("tf-library-mirror.json")
        loadMirror()
    }

    private struct Mirror: Codable {
        var version: Int64
        var catalogTag: String
        var tracks: [ClientTrack]
        var albums: [AlbumSummary]
        var artists: [ArtistSummary]
        var playlists: [PlaylistSummary]
    }

    private func loadMirror() {
        guard let data = try? Data(contentsOf: mirrorURL),
              let m = try? JSONDecoder().decode(Mirror.self, from: data) else { return }
        version = m.version
        catalogTag = m.catalogTag
        tracks = m.tracks
        albums = m.albums
        artists = m.artists
        playlists = m.playlists
        rebuildIndex()
    }

    private func saveMirror() {
        let m = Mirror(version: version, catalogTag: catalogTag, tracks: tracks,
                       albums: albums, artists: artists, playlists: playlists)
        if let data = try? JSONEncoder().encode(m) {
            try? data.write(to: mirrorURL, options: .atomic)
        }
    }

    private func rebuildIndex() {
        var idx: [Int64: ClientTrack] = [:]
        idx.reserveCapacity(tracks.count)
        for t in tracks { idx[t.id] = t }
        trackIndex = idx
    }

    func reset() {
        version = 0
        catalogTag = ""
        tracks = []
        albums = []
        artists = []
        playlists = []
        trackIndex = [:]
        try? FileManager.default.removeItem(at: mirrorURL)
    }

    func sync(forceFull: Bool = false) async {
        guard !isSyncing else { return }
        isSyncing = true
        lastError = nil
        defer { isSyncing = false }
        do {
            var since = forceFull ? 0 : version
            var cursor: Int64 = 0
            var firstPage = true
            var deletedTracks = Set<Int64>()
            var deletedPlaylists = Set<String>()
            var incomingTracks: [Int64: ClientTrack] = [:]
            var incomingPlaylists: [String: PlaylistSummary] = [:]

            while true {
                var query = [
                    "since": String(since),
                    "limit": "1000",
                    "cursor": String(cursor),
                ]
                if !catalogTag.isEmpty { query["catalog"] = catalogTag }
                let page: LibrarySyncResponse = try await APIClient.shared.request(
                    "/api/client/v1/library/sync", query: query
                )
                if firstPage {
                    if !page.full_sync {
                        incomingTracks = trackIndex
                        incomingPlaylists = Dictionary(uniqueKeysWithValues: playlists.map { ($0.id, $0) })
                    }
                    firstPage = false
                }
                for id in page.deleted_track_ids { deletedTracks.insert(id) }
                for id in page.deleted_playlist_ids { deletedPlaylists.insert(id) }
                for t in page.tracks {
                    incomingTracks[t.id] = t
                    deletedTracks.remove(t.id)
                }
                for p in page.playlists {
                    incomingPlaylists[p.id] = p
                    deletedPlaylists.remove(p.id)
                }
                if !page.albums.isEmpty || !page.artists.isEmpty {
                    albums = page.albums
                    artists = page.artists
                }
                version = page.version
                catalogTag = page.catalog_tag ?? catalogTag

                if page.has_more && page.full_sync {
                    since = 0
                    cursor = page.next_cursor
                    continue
                }
                if page.has_more && !page.full_sync {
                    // 增量一页装不下：退回全量重来，确保镜完整
                    incomingTracks = [:]
                    incomingPlaylists = [:]
                    deletedTracks.removeAll()
                    deletedPlaylists.removeAll()
                    catalogTag = ""
                    since = 0
                    cursor = 0
                    continue
                }
                break
            }

            for id in deletedTracks { incomingTracks.removeValue(forKey: id) }
            for id in deletedPlaylists { incomingPlaylists.removeValue(forKey: id) }
            tracks = incomingTracks.values.sorted { $0.id < $1.id }
            playlists = incomingPlaylists.values.sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            rebuildIndex()
            saveMirror()
            lastSyncAt = Date()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func track(for id: Int64) -> ClientTrack? { trackIndex[id] }

    func unifiedTracks(for ids: [Int64]) -> [TFTrack] {
        ids.compactMap { trackIndex[$0].map(TFTrack.init) }
    }

    func tracks(ofAlbum id: String) -> [TFTrack] {
        tracks.filter { $0.album_id == id }
            .sorted { ($0.disc_no ?? 0, $0.track_no ?? 0, $0.title) < ($1.disc_no ?? 0, $1.track_no ?? 0, $1.title) }
            .map(TFTrack.init)
    }

    func tracks(ofArtist name: String) -> [TFTrack] {
        tracks.filter { $0.artist.localizedCaseInsensitiveContains(name) }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
            .map(TFTrack.init)
    }

    func search(query: String, scope: String = "all") async throws -> (library: [TFTrack], online: [TFTrack]) {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return ([], []) }
        let resp: SearchResponse = try await APIClient.shared.request(
            "/api/client/v1/search", query: ["q": query, "scope": scope]
        )
        let lib = (resp.tracks ?? []).map(TFTrack.init)
        let online = (resp.online ?? []).map(TFTrack.init)
        return (lib, online)
    }

    func lyrics(for track: TFTrack) async -> LyricsResponse? {
        let query: [String: String]
        if track.isOnline {
            let key = track.streamRef.hasPrefix("online:") ? String(track.streamRef.dropFirst("online:".count)) : track.streamRef
            guard !key.isEmpty else { return nil }
            query = ["online": key]
        } else {
            query = ["track": track.streamRef]
        }
        return try? await APIClient.shared.request("/api/client/v1/lyrics", query: query)
    }

    func favorites() async throws -> [TFTrack] {
        let resp: FavoritesResponse = try await APIClient.shared.request(
            "/api/client/v1/favorites", query: ["from": "0", "limit": "200"]
        )
        if let entries = resp.entries, !entries.isEmpty {
            return entries.map(TFTrack.init)
        }
        return (resp.tracks ?? []).map(TFTrack.init)
    }

    func playlistDetail(id: String) async throws -> [TFTrack] {
        let encoded = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        let resp: PlaylistDetailResponse = try await APIClient.shared.request("/api/client/v1/playlists/\(encoded)")
        if let entries = resp.entries, !entries.isEmpty {
            return entries.map(TFTrack.init)
        }
        return (resp.tracks ?? []).map(TFTrack.init)
    }

    func toggleFavorite(track: TFTrack) async throws -> Bool {
        if track.isOnline {
            let key = track.streamRef.hasPrefix("online:") ? String(track.streamRef.dropFirst("online:".count)) : track.streamRef
            let body: [String: Any] = ["online": key, "title": track.title, "artist": track.artist]
            let resp: FavoriteToggleResponse = try await APIClient.shared.request(
                "/api/client/v1/favorites", method: "POST", body: body
            )
            return resp.favorite ?? !track.favorite
        }
        guard let id = Int64(track.streamRef) else { return track.favorite }
        if track.favorite {
            let resp: FavoriteToggleResponse = try await APIClient.shared.request(
                "/api/client/v1/favorites", method: "DELETE", query: ["track_id": String(id)]
            )
            return resp.favorite ?? false
        } else {
            let resp: FavoriteToggleResponse = try await APIClient.shared.request(
                "/api/client/v1/favorites", method: "POST", body: ["track_id": id]
            )
            return resp.favorite ?? true
        }
    }

    func updateLyricOffset(trackID: Int64, offsetMS: Int) async throws {
        let clamped = max(-60000, min(60000, offsetMS))
        let _: EmptyResponse = try await APIClient.shared.request(
            "/api/client/v1/lyrics/offset", method: "PUT",
            body: ["track_id": trackID, "offset_ms": clamped]
        )
    }
}
