import SwiftUI

struct ServerLoginView: View {
    @ObservedObject var auth = AuthStore.shared
    @Environment(\.tfTheme) private var theme
    @StateObject private var discovery = ServerDiscovery()

    @State private var baseInput = AuthStore.savedBaseURL
    @State private var username = ""
    @State private var password = ""
    @State private var mode: AuthMode = .password
    @State private var pairSession: PairStartResponse?
    @State private var pairTask: Task<Void, Never>?
    @State private var busy = false
    @State private var message: String?
    @State private var serverInfo: PingResponse?

    enum AuthMode: String, CaseIterable {
        case password = "账号登录"
        case pair = "配对码"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: TFLayout.space4xl) {
                VStack(spacing: 8) {
                    Image(systemName: "music.note.house.fill")
                        .font(.system(size: 48))
                        .foregroundColor(theme.palette.stone)
                    Text("TrackFerry")
                        .font(TFTypography.displayLarge.font)
                        .foregroundColor(theme.palette.inkBright)
                    Text("家里会出声的东西，从今天起听同一个人的")
                        .font(TFTypography.caption.font)
                        .foregroundColor(theme.palette.ink2)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 40)

                VStack(alignment: .leading, spacing: 10) {
                    Text("服务器地址")
                        .font(TFTypography.bodyMedium.font)
                        .foregroundColor(theme.palette.ink2)
                    TextField("http://192.168.1.10:18561", text: $baseInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .padding(.horizontal, 16)
                        .frame(height: TFLayout.searchBoxHeight)
                        .background(theme.palette.elevated)
                        .clipShape(RoundedRectangle(cornerRadius: TFLayout.searchBoxRadius))
                        .foregroundColor(theme.palette.inkBright)

                    if !discovery.servers.isEmpty {
                        Text("局域网发现")
                            .font(TFTypography.micro.font)
                            .foregroundColor(theme.palette.ink3)
                        ForEach(discovery.servers) { server in
                            Button {
                                baseInput = server.address
                                checkServer()
                            } label: {
                                HStack {
                                    Image(systemName: "wifi")
                                    Text("\(server.name)  \(server.address)")
                                        .font(TFTypography.caption.font)
                                    Spacer()
                                }
                                .foregroundColor(theme.palette.teal)
                                .padding(.vertical, 6)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if let info = serverInfo {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(theme.palette.ok)
                            Text("\(info.name) · v\(info.version)")
                                .font(TFTypography.caption.font)
                                .foregroundColor(theme.palette.ok)
                        }
                    }
                }

                HStack(spacing: 10) {
                    ForEach(AuthMode.allCases, id: \.self) { item in
                        TFChip(title: item.rawValue, selected: mode == item) { mode = item }
                    }
                }

                if mode == .password {
                    VStack(spacing: 12) {
                        if serverInfo?.multi_user == true || !username.isEmpty {
                            TextField("用户名", text: $username)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .tfInput(theme: theme)
                        }
                        SecureField("管理密码 / 账号密码", text: $password)
                            .tfInput(theme: theme)
                    }
                } else if let session = pairSession {
                    VStack(spacing: 12) {
                        Text("在网页「设置 → 设备」里确认配对")
                            .font(TFTypography.body.font)
                            .foregroundColor(theme.palette.ink2)
                        Text(session.code)
                            .font(.system(size: 42, weight: .bold, design: .rounded))
                            .tracking(8)
                            .foregroundColor(theme.palette.stone)
                            .padding(.vertical, 12)
                            .frame(maxWidth: .infinity)
                            .background(theme.palette.elevated)
                            .clipShape(RoundedRectangle(cornerRadius: 18))
                        Button("重新获取配对码") { startPairing() }
                            .font(TFTypography.bodyMedium.font)
                            .foregroundColor(theme.palette.teal)
                    }
                } else {
                    Button("生成 6 位配对码") { startPairing() }
                        .font(TFTypography.bodyMedium.font)
                        .foregroundColor(theme.palette.inkOnStone)
                        .frame(maxWidth: .infinity, minHeight: TFLayout.chipHeight)
                        .background(theme.palette.stone)
                        .clipShape(Capsule())
                }

                if let message = message {
                    Text(message)
                        .font(TFTypography.caption.font)
                        .foregroundColor(theme.palette.bad)
                        .multilineTextAlignment(.center)
                }

                if mode == .password {
                    Button(action: signIn) {
                        HStack {
                            if busy { ProgressView().tint(theme.palette.inkOnStone) }
                            Text(busy ? "连接中…" : "连接并登录")
                                .font(TFTypography.bodyMedium.font)
                        }
                        .foregroundColor(theme.palette.inkOnStone)
                        .frame(maxWidth: .infinity, minHeight: TFLayout.chipHeight)
                        .background(theme.palette.stone)
                        .clipShape(Capsule())
                    }
                    .disabled(busy)
                }

                Text("本机直连 NAS，凭据只保存在这台 iPhone 的钥匙串里。支持局域网 HTTP 与公网 HTTPS 反代。")
                    .font(TFTypography.micro.font)
                    .foregroundColor(theme.palette.ink3)
                    .multilineTextAlignment(.center)
                    .padding(.top, 10)
            }
            .padding(.horizontal, TFLayout.gutter)
        }
        .background(theme.palette.bg.ignoresSafeArea())
        .onAppear { discovery.start() }
        .onDisappear { discovery.stop(); pairTask?.cancel() }
    }

    private func checkServer() {
        guard let base = try? auth.normalizeBaseURL(baseInput) else {
            message = "请填写有效的服务器地址"
            return
        }
        busy = true
        message = nil
        serverInfo = nil
        Task {
            do {
                let info = try await APIClient.shared.ping(base: base)
                serverInfo = info
                if !auth.serverID.isEmpty && auth.serverID != info.server_id {
                    message = "这台服务器与上次连接的不是同一个实例，请确认地址"
                }
            } catch {
                message = error.localizedDescription
            }
            busy = false
        }
    }

    private func signIn() {
        guard !password.isEmpty else { message = "请输入密码"; return }
        busy = true
        message = nil
        Task {
            do {
                try await auth.signIn(base: baseInput, username: username.isEmpty ? nil : username, password: password)
                await LibraryStore.shared.sync()
            } catch {
                message = error.localizedDescription
            }
            busy = false
        }
    }

    private func startPairing() {
        guard let base = try? auth.normalizeBaseURL(baseInput) else {
            message = "请填写有效的服务器地址"
            return
        }
        message = nil
        busy = true
        Task {
            do {
                let info = try await APIClient.shared.ping(base: base)
                serverInfo = info
                let session = try await APIClient.shared.pairStart(base: base, deviceName: auth.deviceName)
                pairSession = session
                startPolling(base: base, pairID: session.id, name: info.name)
            } catch {
                message = error.localizedDescription
            }
            busy = false
        }
    }

    private func startPolling(base: String, pairID: String, name: String) {
        pairTask?.cancel()
        pairTask = Task {
            for _ in 0..<90 {
                if Task.isCancelled { return }
                do {
                    let status = try await APIClient.shared.pairStatus(base: base, pairID: pairID)
                    if status.status == "approved", let token = status.token, let sid = status.server_id {
                        try await auth.finishPairing(base: base, pairID: pairID, token: token, remoteServerID: sid, name: name)
                        await LibraryStore.shared.sync()
                        pairSession = nil
                        return
                    }
                    if status.status == "rejected" || status.status == "expired" {
                        pairSession = nil
                        message = "配对已取消或过期，请重新获取配对码"
                        return
                    }
                } catch {
                    // 轮询期间网络短暂波动继续等待
                }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
            pairSession = nil
            message = "配对超时，请重新获取配对码"
        }
    }
}

private extension View {
    func tfInput(theme: TFThemeKey) -> some View {
        padding(.horizontal, 16)
            .frame(height: TFLayout.searchBoxHeight)
            .background(theme.palette.elevated)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .foregroundColor(theme.palette.inkBright)
    }
}
