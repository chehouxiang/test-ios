import SwiftUI

struct SettingsView: View {
    @ObservedObject var auth = AuthStore.shared
    @ObservedObject var library = LibraryStore.shared
    @Environment(\.tfTheme) private var theme
    @State private var deviceName = AuthStore.savedDeviceName
    @State private var message: String?
    @State private var confirmSignOut = false

    private let themes: [(key: String, label: String)] = [
        ("system", "跟随系统"),
        ("paper", "暖宣纸"),
        ("mist", "晨雾青"),
        ("night", "夜渡深青"),
        ("obsidian", "玄墨纯黑"),
    ]

    private let qualities: [(key: String, label: String)] = [
        ("original", "原音质"),
        ("320", "320 kbps"),
        ("192", "192 kbps"),
        ("128", "128 kbps"),
    ]

    var body: some View {
        NavigationStack {
            List {
                Section("外观") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("主题").font(TFTypography.bodyMedium.font).foregroundColor(theme.palette.inkBright)
                        WrapChips(items: themes, selected: auth.themeChoice) { key in auth.setTheme(key) }
                    }
                    .padding(.vertical, 6)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("本机播放音质").font(TFTypography.bodyMedium.font).foregroundColor(theme.palette.inkBright)
                        WrapChips(items: qualities, selected: auth.quality) { key in auth.setQuality(key) }
                    }
                    .padding(.vertical, 6)
                }
                .listRowBackground(theme.palette.elevated)

                if auth.experienceMode == "home_control" || auth.me?.experience?.can_change_mode == true {
                    Section("播放体验") {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("当前设备模式").font(TFTypography.bodyMedium.font).foregroundColor(theme.palette.inkBright)
                            WrapChips(
                                items: [
                                    (key: "home_control", label: "全功能模式"),
                                    (key: "local_player", label: "纯听模式"),
                                ],
                                selected: auth.experienceMode
                            ) { mode in
                                Task {
                                    do { try await auth.setExperience(mode) }
                                    catch { message = error.localizedDescription }
                                }
                            }
                        }
                        .padding(.vertical, 6)
                    }
                    .listRowBackground(theme.palette.elevated)
                }

                Section("设备与曲库") {
                    HStack {
                        Text("设备名")
                        Spacer()
                        TextField("iPhone", text: $deviceName)
                            .multilineTextAlignment(.trailing)
                            .foregroundColor(theme.palette.ink2)
                            .onChange(of: deviceName) { _, newValue in auth.setDeviceName(newValue) }
                    }
                    Button("立即同步曲库") {
                        Task { await library.sync(forceFull: true) }
                    }
                    .foregroundColor(theme.palette.stone)
                    Button("清除本机曲库镜像") {
                        library.reset()
                        message = "已清除，下次打开会重新同步"
                    }
                    .foregroundColor(theme.palette.bad)
                }
                .listRowBackground(theme.palette.elevated)

                Section("服务器与账号") {
                    infoRow("实例", auth.serverName.isEmpty ? "TrackFerry" : auth.serverName)
                    infoRow("地址", auth.baseURL)
                    infoRow("服务端标识", auth.serverID.isEmpty ? "—" : String(auth.serverID.prefix(8)))
                    infoRow("账号", auth.me?.user.name ?? auth.me?.user.username ?? "—")
                    infoRow("角色", auth.me?.user.role == "admin" ? "管理员" : "成员")
                    infoRow("客户端", "iOS \(AppInfo.version) (\(AppInfo.build))")
                }
                .listRowBackground(theme.palette.elevated)

                Section {
                    Button(role: .destructive) { confirmSignOut = true } label: {
                        HStack {
                            Image(systemName: "rectangle.portrait.and.arrow.right")
                            Text("退出登录")
                        }
                    }
                }
                .listRowBackground(theme.palette.elevated)
            }
            .listStyle(.insetGrouped)
            .background(theme.palette.bg)
            .navigationTitle("设置")
            .alert("退出登录", isPresented: $confirmSignOut) {
                Button("取消", role: .cancel) {}
                Button("退出", role: .destructive) {
                    Task { await auth.signOut(); library.reset(); AudioEngine.shared.stop() }
                }
            } message: {
                Text("会吊销这台设备的令牌，本机曲库镜像也会清除。")
            }
            .overlay(alignment: .bottom) {
                if let message = message {
                    Text(message)
                        .font(TFTypography.caption.font)
                        .foregroundColor(theme.palette.inkBright)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(theme.palette.elevated2)
                        .clipShape(Capsule())
                        .padding(.bottom, 20)
                }
            }
        }
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundColor(theme.palette.ink2)
            Spacer()
            Text(value)
                .foregroundColor(theme.palette.ink3)
                .font(TFTypography.caption.font)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }
}

private struct WrapChips: View {
    let items: [(key: String, label: String)]
    let selected: String
    let onSelect: (String) -> Void
    @Environment(\.tfTheme) private var theme

    var body: some View {
        let columns = [GridItem(.adaptive(minimum: 96), spacing: 8)]
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(items, id: \.key) { item in
                Button { onSelect(item.key) } label: {
                    Text(item.label)
                        .font(TFTypography.caption.font)
                        .foregroundColor(selected == item.key ? theme.palette.inkOnStone : theme.palette.ink2)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .padding(.horizontal, 8)
                        .background(selected == item.key ? theme.palette.stone : theme.palette.elevated2)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }
}
