import SwiftUI

struct ContentView: View {
    @ObservedObject var auth = AuthStore.shared
    @ObservedObject var audio = AudioEngine.shared
    @ObservedObject var library = LibraryStore.shared
    @Environment(\.colorScheme) private var colorScheme
    @State private var tab: Int = 0

    private var themeKey: TFThemeKey {
        if auth.themeChoice == "system" {
            return colorScheme == .dark ? .night : .paper
        }
        return TFThemeKey(rawValue: auth.themeChoice) ?? .paper
    }

    var body: some View {
        Group {
            if auth.isAuthenticated {
                mainView
            } else {
                ServerLoginView()
            }
        }
        .tfTheme(themeKey)
        .task {
            let ok = await auth.restoreSession()
            if ok { await library.sync() }
        }
    }

    private var mainView: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $tab) {
                NowPlayingView()
                    .tabItem {
                        Label("此刻", systemImage: "music.quarternote.3")
                    }
                    .tag(0)
                LibraryView()
                    .tabItem {
                        Label("曲库", systemImage: "square.stack.3d.up")
                    }
                    .tag(1)
                SearchView()
                    .tabItem {
                        Label("搜索", systemImage: "magnifyingglass")
                    }
                    .tag(2)
                PlaylistsView()
                    .tabItem {
                        Label("歌单", systemImage: "heart.rectangle")
                    }
                    .tag(3)
                SettingsView()
                    .tabItem {
                        Label("设置", systemImage: "gearshape")
                    }
                    .tag(4)
            }
            .tint(themeKey.palette.stone)

            if let track = audio.currentTrack {
                miniPlayer(track: track)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 62)
            }
        }
    }

    private func miniPlayer(track: TFTrack) -> some View {
        let palette = themeKey.palette
        return HStack(spacing: 10) {
            Button {
                tab = 0
            } label: {
                HStack(spacing: 10) {
                    TFCoverView(coverID: track.cover, size: 40, radius: 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .font(TFTypography.bodyMedium.font)
                            .foregroundColor(palette.inkBright)
                            .lineLimit(1)
                        Text(track.artist)
                            .font(TFTypography.micro.font)
                            .foregroundColor(palette.ink2)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(action: audio.toggle) {
                Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 18))
                    .foregroundColor(palette.stone)
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)
            Button(action: audio.next) {
                Image(systemName: "forward.fill")
                    .font(.system(size: 16))
                    .foregroundColor(palette.ink2)
                    .frame(width: 30, height: 34)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(palette.sheetSolid.opacity(0.96))
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
    }
}
