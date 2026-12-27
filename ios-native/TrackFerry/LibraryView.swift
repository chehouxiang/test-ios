import SwiftUI

struct LibraryView: View {
    @ObservedObject var library = LibraryStore.shared
    @ObservedObject var audio = AudioEngine.shared
    @Environment(\.tfTheme) private var theme
    @State private var segment: Segment = .albums
    @State private var selectedAlbum: AlbumSummary?
    @State private var selectedArtist: ArtistSummary?

    enum Segment: String, CaseIterable {
        case albums = "专辑"
        case artists = "歌手"
        case songs = "歌曲"
    }

    private let columns = [GridItem(.adaptive(minimum: 140), spacing: 14)]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("", selection: $segment) {
                    ForEach(Segment.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, TFLayout.gutter)
                .padding(.bottom, 8)

                if let err = library.lastError {
                    HStack {
                        Text(err).font(TFTypography.micro.font).foregroundColor(theme.palette.bad)
                        Spacer()
                    }
                    .padding(.horizontal, TFLayout.gutter)
                }

                ScrollView {
                    switch segment {
                    case .albums:
                        LazyVGrid(columns: columns, spacing: 16) {
                            ForEach(library.albums) { album in
                                Button { selectedAlbum = album } label: {
                                    VStack(alignment: .leading, spacing: 6) {
                                        TFCoverView(coverID: album.cover ?? "", size: 140, radius: 12)
                                        Text(album.name)
                                            .font(TFTypography.bodyMedium.font)
                                            .foregroundColor(theme.palette.inkBright)
                                            .lineLimit(1)
                                        Text(album.artist)
                                            .font(TFTypography.caption.font)
                                            .foregroundColor(theme.palette.ink2)
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, TFLayout.gutter)
                    case .artists:
                        LazyVGrid(columns: columns, spacing: 16) {
                            ForEach(library.artists, id: \.name) { artist in
                                Button { selectedArtist = artist } label: {
                                    VStack(alignment: .leading, spacing: 6) {
                                        TFCoverView(coverID: artist.cover ?? "", size: 140, radius: 70)
                                        Text(artist.name)
                                            .font(TFTypography.bodyMedium.font)
                                            .foregroundColor(theme.palette.inkBright)
                                            .lineLimit(1)
                                        Text("\(artist.tracks) 首")
                                            .font(TFTypography.caption.font)
                                            .foregroundColor(theme.palette.ink2)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, TFLayout.gutter)
                    case .songs:
                        LazyVStack(spacing: 0) {
                            ForEach(library.tracks.indices, id: \.self) { idx in
                                let t = TFTrack(track: library.tracks[idx])
                                TFTrackRow(
                                    track: t,
                                    isCurrent: audio.currentTrack?.id == t.id,
                                    index: idx,
                                    onPlay: { start([TFTrack](library.tracks.map(TFTrack.init)), at: idx) },
                                    onFavorite: { toggleFavorite(t) }
                                )
                                .padding(.horizontal, TFLayout.gutter)
                            }
                        }
                    }
                    if library.tracks.isEmpty && !library.isSyncing {
                        Text("曲库还是空的，请先在网页里连上一家曲库")
                            .font(TFTypography.body.font)
                            .foregroundColor(theme.palette.ink2)
                            .padding(.top, 60)
                    }
                }
            }
            .background(theme.palette.bg.ignoresSafeArea())
            .navigationTitle("曲库")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    HStack {
                        if !library.tracks.isEmpty {
                            Button {
                                let all = library.tracks.map(TFTrack.init)
                                start(all.shuffled(), at: 0)
                            } label: {
                                Image(systemName: "shuffle")
                                    .foregroundColor(theme.palette.stone)
                            }
                        }
                        Button {
                            Task { await library.sync() }
                        } label: {
                            Image(systemName: library.isSyncing ? "arrow.triangle.2.circlepath" : "arrow.clockwise")
                                .foregroundColor(theme.palette.stone)
                        }
                        .disabled(library.isSyncing)
                    }
                }
            }
            .sheet(item: $selectedAlbum) { album in
                TrackListSheet(
                    title: album.name,
                    subtitle: album.artist,
                    tracks: library.tracks(ofAlbum: album.id),
                    source: .list(album.id)
                )
            }
            .sheet(item: $selectedArtist) { artist in
                TrackListSheet(
                    title: artist.name,
                    subtitle: "\(artist.tracks) 首",
                    tracks: library.tracks(ofArtist: artist.name),
                    source: .search(artist.name)
                )
            }
            .task {
                if library.tracks.isEmpty { await library.sync() }
            }
        }
    }

    private func start(_ items: [TFTrack], at index: Int) {
        guard !items.isEmpty else { return }
        audio.play(queue: items, startIndex: index, source: .library())
    }

    private func toggleFavorite(_ track: TFTrack) {
        Task { _ = try? await library.toggleFavorite(track: track) }
    }
}

struct TrackListSheet: View {
    let title: String
    var subtitle: String = ""
    let tracks: [TFTrack]
    let source: PlaySessionSource
    @ObservedObject var audio = AudioEngine.shared
    @Environment(\.tfTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(tracks.indices, id: \.self) { idx in
                    let t = tracks[idx]
                    TFTrackRow(
                        track: t,
                        isCurrent: audio.currentTrack?.id == t.id,
                        index: idx,
                        onPlay: {
                            audio.play(queue: tracks, startIndex: idx, source: source)
                            dismiss()
                        },
                        onFavorite: { Task { _ = try? await LibraryStore.shared.toggleFavorite(track: t) } }
                    )
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 2, leading: 12, bottom: 2, trailing: 12))
                }
            }
            .listStyle(.plain)
            .background(theme.palette.bg)
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }.foregroundColor(theme.palette.stone)
                }
            }
        }
    }
}
