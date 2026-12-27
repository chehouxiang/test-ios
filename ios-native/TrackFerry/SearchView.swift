import SwiftUI

struct SearchView: View {
    @ObservedObject var library = LibraryStore.shared
    @ObservedObject var audio = AudioEngine.shared
    @Environment(\.tfTheme) private var theme
    @State private var query = ""
    @State private var scope: Scope = .all
    @State private var remoteLibrary: [TFTrack] = []
    @State private var online: [TFTrack] = []
    @State private var searching = false
    @State private var error: String?
    @FocusState private var focused: Bool

    enum Scope: String, CaseIterable {
        case all = "曲库 + 在线"
        case library = "只看曲库"
    }

    private var localMatches: [TFTrack] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return [] }
        return library.tracks.filter {
            $0.title.lowercased().contains(q) || $0.artist.lowercased().contains(q)
                || ($0.album ?? "").lowercased().contains(q)
        }.prefix(100).map(TFTrack.init)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(theme.palette.ink3)
                    TextField("搜歌名、歌手或专辑", text: $query)
                        .foregroundColor(theme.palette.inkBright)
                        .focused($focused)
                        .submitLabel(.search)
                        .onSubmit { performRemoteSearch() }
                    if !query.isEmpty {
                        Button { query = ""; remoteLibrary = []; online = []; error = nil } label: {
                            Image(systemName: "xmark.circle.fill").foregroundColor(theme.palette.ink3)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .frame(height: TFLayout.searchBoxHeight)
                .background(theme.palette.elevated)
                .clipShape(RoundedRectangle(cornerRadius: TFLayout.searchBoxRadius))
                .padding(.horizontal, TFLayout.gutter)

                HStack(spacing: 10) {
                    ForEach(Scope.allCases, id: \.self) { item in
                        TFChip(title: item.rawValue, selected: scope == item) {
                            scope = item
                            if !query.isEmpty { performRemoteSearch() }
                        }
                    }
                    Spacer()
                    if searching { ProgressView().tint(theme.palette.stone) }
                }
                .padding(.horizontal, TFLayout.gutter)

                if let error = error {
                    Text(error)
                        .font(TFTypography.caption.font)
                        .foregroundColor(theme.palette.bad)
                        .padding(.horizontal, TFLayout.gutter)
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        let lib = remoteLibrary.isEmpty ? localMatches : remoteLibrary
                        if !lib.isEmpty {
                            TFSectionHeader(title: "曲库", subtitle: "\(lib.count) 首")
                            ForEach(lib.indices, id: \.self) { idx in
                                let t = lib[idx]
                                TFTrackRow(
                                    track: t,
                                    isCurrent: audio.currentTrack?.id == t.id,
                                    index: idx,
                                    onPlay: { audio.play(queue: lib, startIndex: idx, source: .search(query)) },
                                    onFavorite: { Task { _ = try? await library.toggleFavorite(track: t) } }
                                )
                                .padding(.horizontal, TFLayout.gutter)
                            }
                        }
                        if !online.isEmpty {
                            TFSectionHeader(title: "在线音源", subtitle: "\(online.count) 首")
                            ForEach(online.indices, id: \.self) { idx in
                                let t = online[idx]
                                TFTrackRow(
                                    track: t,
                                    isCurrent: audio.currentTrack?.id == t.id,
                                    index: idx,
                                    onPlay: { audio.play(queue: online, startIndex: idx, source: .search(query)) },
                                    onFavorite: nil
                                )
                                .padding(.horizontal, TFLayout.gutter)
                            }
                        }
                        if query.isEmpty {
                            Text("输入关键词，先在本机曲库里找，再按需查在线音源")
                                .font(TFTypography.body.font)
                                .foregroundColor(theme.palette.ink2)
                                .padding(.top, 60)
                                .frame(maxWidth: .infinity)
                        } else if lib.isEmpty && online.isEmpty && !searching {
                            Text("没有找到这首歌")
                                .font(TFTypography.body.font)
                                .foregroundColor(theme.palette.ink2)
                                .padding(.top, 60)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .padding(.bottom, 30)
                }
            }
            .background(theme.palette.bg.ignoresSafeArea())
            .navigationTitle("搜索")
        }
    }

    private func performRemoteSearch() {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        focused = false
        searching = true
        error = nil
        Task {
            do {
                let res = try await library.search(query: q, scope: scope == .all ? "all" : "library")
                remoteLibrary = res.library
                online = res.online
            } catch {
                self.error = error.localizedDescription
            }
            searching = false
        }
    }
}
