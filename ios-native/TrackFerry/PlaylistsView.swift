import SwiftUI

struct PlaylistsView: View {
    @ObservedObject var library = LibraryStore.shared
    @ObservedObject var audio = AudioEngine.shared
    @Environment(\.tfTheme) private var theme
    @State private var segment: Segment = .favorites
    @State private var favoriteTracks: [TFTrack] = []
    @State private var selectedPlaylist: PlaylistSummary?
    @State private var detailTracks: [TFTrack] = []
    @State private var loading = false
    @State private var error: String?

    enum Segment: String, CaseIterable {
        case favorites = "收藏"
        case playlists = "歌单"
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("", selection: $segment) {
                    ForEach(Segment.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, TFLayout.gutter)
                .padding(.bottom, 8)

                if let error = error {
                    Text(error)
                        .font(TFTypography.caption.font)
                        .foregroundColor(theme.palette.bad)
                        .padding(.horizontal, TFLayout.gutter)
                }

                ScrollView {
                    if segment == .favorites {
                        LazyVStack(spacing: 0) {
                            ForEach(favoriteTracks.indices, id: \.self) { idx in
                                let t = favoriteTracks[idx]
                                TFTrackRow(
                                    track: t,
                                    isCurrent: audio.currentTrack?.id == t.id,
                                    index: idx,
                                    onPlay: { audio.play(queue: favoriteTracks, startIndex: idx, source: .favorites()) },
                                    onFavorite: { Task { await removeFavorite(t) } }
                                )
                                .padding(.horizontal, TFLayout.gutter)
                            }
                        }
                        if favoriteTracks.isEmpty && !loading {
                            Text("还没有收藏的歌，在曲库里点爱心就能加进来")
                                .font(TFTypography.body.font)
                                .foregroundColor(theme.palette.ink2)
                                .padding(.top, 60)
                        }
                    } else {
                        LazyVStack(spacing: 10) {
                            ForEach(library.playlists) { pl in
                                Button { openPlaylist(pl) } label: {
                                    HStack(spacing: 12) {
                                        TFCoverView(coverID: pl.cover ?? "", size: 56, radius: 10)
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(pl.name)
                                                .font(TFTypography.bodyMedium.font)
                                                .foregroundColor(theme.palette.inkBright)
                                                .lineLimit(1)
                                            Text("\(pl.count) 首\(pl.read_only == true ? " · 只读" : "")")
                                                .font(TFTypography.caption.font)
                                                .foregroundColor(theme.palette.ink2)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .foregroundColor(theme.palette.ink3)
                                    }
                                    .padding(10)
                                    .background(theme.palette.elevated)
                                    .clipShape(RoundedRectangle(cornerRadius: 14))
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, TFLayout.gutter)
                        }
                        if library.playlists.isEmpty {
                            Text("还没有歌单，去网页里建一张吧")
                                .font(TFTypography.body.font)
                                .foregroundColor(theme.palette.ink2)
                                .padding(.top, 60)
                        }
                    }
                }
            }
            .background(theme.palette.bg.ignoresSafeArea())
            .navigationTitle("歌单与收藏")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { Task { await reload() } } label: {
                        Image(systemName: "arrow.clockwise").foregroundColor(theme.palette.stone)
                    }
                    .disabled(loading)
                }
            }
            .sheet(item: $selectedPlaylist) { pl in
                TrackListSheet(
                    title: pl.name,
                    subtitle: "\(pl.count) 首",
                    tracks: detailTracks,
                    source: .list(pl.id)
                )
            }
            .task { await reload() }
        }
    }

    private func reload() async {
        loading = true
        error = nil
        do {
            favoriteTracks = try await library.favorites()
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }

    private func openPlaylist(_ pl: PlaylistSummary) {
        selectedPlaylist = pl
        detailTracks = []
        Task {
            do {
                detailTracks = try await library.playlistDetail(id: pl.id)
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func removeFavorite(_ track: TFTrack) async {
        do {
            let on = try await library.toggleFavorite(track: track)
            if !on { favoriteTracks.removeAll { $0.id == track.id } }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
