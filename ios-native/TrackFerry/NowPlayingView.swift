import SwiftUI

struct NowPlayingView: View {
    @ObservedObject var audio = AudioEngine.shared
    @ObservedObject var library = LibraryStore.shared
    @Environment(\.tfTheme) private var theme
    @State private var parsed: ParsedLyrics = ParsedLyrics(lines: [], offsetMS: 0)
    @State private var showQueue = false
    @State private var dragging = false
    @State private var scratchTime: Double = 0
    @State private var favoriteBusy = false

    private var activeLine: Int? {
        guard !parsed.isEmpty else { return nil }
        return parsed.index(at: Int64((dragging ? scratchTime : audio.currentTime) * 1000))
    }

    var body: some View {
        NavigationStack {
            Group {
                if let track = audio.currentTrack {
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(spacing: 20) {
                                TFCoverView(coverID: track.cover, size: 210, radius: 18)
                                    .shadow(color: .black.opacity(0.12), radius: 16, y: 8)
                                    .padding(.top, 8)

                                HStack(alignment: .center) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(track.title)
                                            .font(TFTypography.titleHero.font)
                                            .foregroundColor(theme.palette.inkBright)
                                            .lineLimit(1)
                                        Text(track.artist.isEmpty ? track.album : "\(track.artist)\(track.album.isEmpty ? "" : " · \(track.album)")")
                                            .font(TFTypography.body.font)
                                            .foregroundColor(theme.palette.ink2)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    if !track.isOnline {
                                        Button {
                                            Task { await toggleFavorite(track) }
                                        } label: {
                                            Image(systemName: track.favorite ? "heart.fill" : "heart")
                                                .font(.system(size: 22))
                                                .foregroundColor(track.favorite ? theme.palette.heart : theme.palette.ink3)
                                                .frame(width: 40, height: 40)
                                        }
                                        .buttonStyle(.plain)
                                        .disabled(favoriteBusy)
                                    }
                                }

                                VStack(spacing: 6) {
                                    Slider(value: Binding(
                                        get: { dragging ? scratchTime : audio.currentTime },
                                        set: { newValue in
                                            dragging = true
                                            scratchTime = newValue
                                        }
                                    ), in: 0...max(audio.duration, 1), onEditingChanged: { editing in
                                        if !editing {
                                            dragging = false
                                            audio.seek(to: scratchTime)
                                        }
                                    })
                                    .tint(theme.palette.stone)
                                    HStack {
                                        Text(formatTime(dragging ? scratchTime : audio.currentTime))
                                        Spacer()
                                        Text(formatTime(audio.duration))
                                    }
                                    .font(TFTypography.micro.font)
                                    .foregroundColor(theme.palette.ink3)
                                }

                                HStack(spacing: 26) {
                                    Button(action: audio.previous) {
                                        Image(systemName: "backward.fill")
                                            .font(.system(size: 26))
                                            .foregroundColor(theme.palette.inkBright)
                                    }
                                    Button(action: audio.toggle) {
                                        Image(systemName: audio.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                            .font(.system(size: 56))
                                            .foregroundColor(theme.palette.stone)
                                    }
                                    Button(action: audio.next) {
                                        Image(systemName: "forward.fill")
                                            .font(.system(size: 26))
                                            .foregroundColor(theme.palette.inkBright)
                                    }
                                }
                                .buttonStyle(.plain)

                                HStack(spacing: 18) {
                                    Button { cycleMode() } label: {
                                        Label(modeTitle, systemImage: modeIcon)
                                            .font(TFTypography.caption.font)
                                            .foregroundColor(theme.palette.teal)
                                    }
                                    Spacer()
                                    Button { showQueue = true } label: {
                                        Label("播放队列 · \(audio.queue.count)", systemImage: "list.bullet")
                                            .font(TFTypography.caption.font)
                                            .foregroundColor(theme.palette.ink2)
                                    }
                                }
                                .buttonStyle(.plain)

                                if !parsed.isEmpty {
                                    VStack(spacing: 14) {
                                        TFSectionHeader(title: "歌词")
                                        ForEach(parsed.lines.indices, id: \.self) { idx in
                                            let line = parsed.lines[idx]
                                            Button {
                                                audio.seek(to: Double(line.timeMS) / 1000.0 - Double(parsed.offsetMS) / 1000.0)
                                                audio.play()
                                            } label: {
                                                Text(line.text)
                                                    .font(activeLine == idx ? TFTypography.lyricActive.font : TFTypography.lyricIdle.font)
                                                    .foregroundColor(activeLine == idx ? theme.palette.stoneHi : theme.palette.ink3)
                                                    .frame(maxWidth: .infinity, alignment: .leading)
                                                    .padding(.vertical, 4)
                                            }
                                            .buttonStyle(.plain)
                                            .id(idx)
                                        }
                                    }
                                    .padding(.top, 6)
                                } else if let err = audio.errorMessage {
                                    Text(err)
                                        .font(TFTypography.caption.font)
                                        .foregroundColor(theme.palette.bad)
                                }
                            }
                            .padding(.horizontal, TFLayout.gutter)
                            .padding(.bottom, 40)
                        }
                        .onChange(of: activeLine) { _, newValue in
                            if let line = newValue {
                                withAnimation(.easeOut(duration: 0.25)) {
                                    proxy.scrollTo(line, anchor: .center)
                                }
                            }
                        }
                    }
                } else {
                    VStack(spacing: 16) {
                        Image(systemName: "music.note.list")
                            .font(.system(size: 56))
                            .foregroundColor(theme.palette.stone)
                        Text("此刻还没有在播的歌")
                            .font(TFTypography.sheetTitle.font)
                            .foregroundColor(theme.palette.inkBright)
                        Text("去曲库或搜索里点一首，让家里响起同一个人的声音")
                            .font(TFTypography.caption.font)
                            .foregroundColor(theme.palette.ink2)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 40)
                }
            }
            .background(theme.palette.bg.ignoresSafeArea())
            .navigationTitle("此刻")
        }
        .sheet(isPresented: $showQueue) { QueueView() }
        .task(id: audio.currentTrack?.id) { await loadLyrics() }
    }

    private var modeTitle: String {
        switch audio.mode {
        case "order": return "顺序"
        case "one": return "单曲"
        case "shuffle": return "随机"
        default: return "列表循环"
        }
    }

    private var modeIcon: String {
        switch audio.mode {
        case "order": return "arrow.right"
        case "one": return "repeat.1"
        case "shuffle": return "shuffle"
        default: return "repeat"
        }
    }

    private func cycleMode() {
        let order = ["loop", "order", "one", "shuffle"]
        let idx = order.firstIndex(of: audio.mode) ?? 0
        audio.setMode(order[(idx + 1) % order.count])
    }

    private func formatTime(_ seconds: Double) -> String {
        let s = max(0, Int(seconds))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    private func loadLyrics() async {
        guard let track = audio.currentTrack else {
            parsed = ParsedLyrics(lines: [], offsetMS: 0)
            return
        }
        if let resp = await library.lyrics(for: track), !resp.rawLRC.isEmpty {
            parsed = LyricsParser.parse(resp.rawLRC, offsetMS: resp.offsetMS)
        } else {
            parsed = ParsedLyrics(lines: [], offsetMS: 0)
        }
    }

    private func toggleFavorite(_ track: TFTrack) async {
        favoriteBusy = true
        defer { favoriteBusy = false }
        do {
            let on = try await library.toggleFavorite(track: track)
            if var current = audio.currentTrack, audio.currentIndex >= 0 {
                current.favorite = on
                audio.queue[audio.currentIndex] = current
                audio.objectWillChange.send()
            }
        } catch {
            audio.errorMessage = error.localizedDescription
        }
    }
}

struct QueueView: View {
    @ObservedObject var audio = AudioEngine.shared
    @Environment(\.tfTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(audio.queue.indices, id: \.self) { idx in
                    let track = audio.queue[idx]
                    TFTrackRow(track: track, isCurrent: idx == audio.currentIndex, index: idx, onPlay: {
                        audio.play(at: idx)
                    }, onFavorite: nil)
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) { audio.remove(at: idx) } label: {
                            Label("移出", systemImage: "trash")
                        }
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 2, leading: 12, bottom: 2, trailing: 12))
                }
            }
            .listStyle(.plain)
            .background(theme.palette.bg)
            .navigationTitle("播放队列")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }.foregroundColor(theme.palette.stone)
                }
            }
        }
    }
}
