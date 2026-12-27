import SwiftUI

struct TFThemeEnvironmentKey: EnvironmentKey {
    static let defaultValue: TFThemeKey = .paper
}

extension EnvironmentValues {
    var tfTheme: TFThemeKey {
        get { self[TFThemeEnvironmentKey.self] }
        set { self[TFThemeEnvironmentKey.self] = newValue }
    }
}

extension View {
    func tfTheme(_ key: TFThemeKey) -> some View {
        environment(\.tfTheme, key)
    }
}

private let coverCache = NSCache<NSString, UIImage>()

@MainActor
private final class CoverState: ObservableObject {
    @Published var image: UIImage?
    @Published var loadedID: String = ""

    nonisolated init() {}
}

struct TFCoverView: View {
    let coverID: String
    var size: CGFloat = TFLayout.trackCoverSize
    var radius: CGFloat = TFLayout.trackCoverRadius
    @Environment(\.tfTheme) private var theme
    @StateObject private var state = CoverState()

    var body: some View {
        Group {
            if let image = state.image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    theme.palette.waterTop
                    Image(systemName: "music.note")
                        .foregroundColor(theme.palette.stone)
                        .font(.system(size: size * 0.35))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius))
        .onAppear { loadIfNeeded() }
        .onChange(of: coverID) { _, _ in
            state.image = nil
            state.loadedID = ""
            loadIfNeeded()
        }
    }

    private func loadIfNeeded() {
        guard !coverID.isEmpty, coverID != "null", state.loadedID != coverID else { return }
        let expectedID = coverID
        state.loadedID = expectedID
        if let cached = coverCache.object(forKey: expectedID as NSString) {
            state.image = cached
            return
        }
        guard let url = APIClient.shared.coverURL(id: expectedID, size: 160) else { return }
        let token = AuthStore.shared.token
        Task.detached { [weak state] in
            var req = URLRequest(url: url)
            if !token.isEmpty { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
            guard let data = try? await URLSession.shared.data(for: req).0,
                  let img = UIImage(data: data) else { return }
            coverCache.setObject(img, forKey: expectedID as NSString)
            await MainActor.run {
                guard let state = state, state.loadedID == expectedID else { return }
                state.image = img
            }
        }
    }
}

struct TFTrackRow: View {
    let track: TFTrack
    var isCurrent: Bool = false
    var index: Int?
    var onPlay: () -> Void
    var onFavorite: (() -> Void)?
    @Environment(\.tfTheme) private var theme

    var body: some View {
        HStack(spacing: TFLayout.spaceXl) {
            if let index = index {
                Text("\(index + 1)")
                    .font(TFTypography.micro.font)
                    .foregroundColor(theme.palette.ink3)
                    .frame(width: 22, alignment: .trailing)
            }
            TFCoverView(coverID: track.cover)
            VStack(alignment: .leading, spacing: 3) {
                Text(track.title)
                    .font(TFTypography.bodyMedium.font)
                    .foregroundColor(isCurrent ? theme.palette.stone : theme.palette.inkBright)
                    .lineLimit(1)
                Text(track.artist.isEmpty ? (track.album.isEmpty ? "未知歌手" : track.album) : track.artist)
                    .font(TFTypography.caption.font)
                    .foregroundColor(theme.palette.ink2)
                    .lineLimit(1)
                if let dead = track.dead, !dead.isEmpty {
                    Text(dead)
                        .font(TFTypography.micro.font)
                        .foregroundColor(theme.palette.bad)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if let onFavorite = onFavorite, !track.isOnline {
                Button(action: onFavorite) {
                    Image(systemName: track.favorite ? "heart.fill" : "heart")
                        .foregroundColor(track.favorite ? theme.palette.heart : theme.palette.ink3)
                        .font(.system(size: 17))
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
            }
            Text(track.formattedDuration)
                .font(TFTypography.micro.font)
                .foregroundColor(theme.palette.ink3)
        }
        .frame(minHeight: TFLayout.trackRowMinHeight)
        .contentShape(Rectangle())
        .onTapGesture(perform: onPlay)
    }
}

struct TFSectionHeader: View {
    let title: String
    var subtitle: String?
    @Environment(\.tfTheme) private var theme

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(TFTypography.sheetTitle.font)
                .foregroundColor(theme.palette.inkBright)
            if let subtitle = subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(TFTypography.caption.font)
                    .foregroundColor(theme.palette.ink3)
            }
            Spacer()
        }
        .padding(.top, 8)
    }
}

struct TFChip: View {
    let title: String
    let selected: Bool
    let action: () -> Void
    @Environment(\.tfTheme) private var theme

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(TFTypography.bodyMedium.font)
                .foregroundColor(selected ? theme.palette.inkOnStone : theme.palette.ink2)
                .padding(.horizontal, TFLayout.space4xl)
                .frame(height: TFLayout.chipHeight)
                .background(selected ? theme.palette.stone : theme.palette.elevated)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
