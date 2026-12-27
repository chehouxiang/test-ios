import Foundation
import Security
import SwiftUI

private enum DefaultsKey {
    static let baseURL = "tf.baseURL"
    static let serverID = "tf.serverID"
    static let serverName = "tf.serverName"
    static let theme = "tf.theme"
    static let quality = "tf.quality"
    static let deviceName = "tf.deviceName"
    static let experience = "tf.experience"
}

private enum Keychain {
    static let service = "com.trackferry.ios"

    static func save(_ value: String, for account: String) {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    static func load(for account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(for account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}

@MainActor
final class AuthStore: ObservableObject {
    static let shared = AuthStore()

    @Published var baseURL: String = UserDefaults.standard.string(forKey: DefaultsKey.baseURL) ?? ""
    @Published var token: String = Keychain.load(for: "device") ?? ""
    @Published var serverID: String = UserDefaults.standard.string(forKey: DefaultsKey.serverID) ?? ""
    @Published var serverName: String = UserDefaults.standard.string(forKey: DefaultsKey.serverName) ?? ""
    @Published var isAuthenticated = false
    @Published var me: ClientMeResponse?
    @Published var themeChoice: String = UserDefaults.standard.string(forKey: DefaultsKey.theme) ?? "system"
    @Published var quality: String = UserDefaults.standard.string(forKey: DefaultsKey.quality) ?? "original"
    @Published var deviceName: String = UserDefaults.standard.string(forKey: DefaultsKey.deviceName) ?? UIDevice.current.name
    @Published var experienceMode: String = UserDefaults.standard.string(forKey: DefaultsKey.experience) ?? "home_control"

    private init() {
        APIClient.shared.configure(baseURL: baseURL, token: token)
    }

    nonisolated static var savedBaseURL: String {
        UserDefaults.standard.string(forKey: DefaultsKey.baseURL) ?? ""
    }

    nonisolated static var savedDeviceName: String {
        UserDefaults.standard.string(forKey: DefaultsKey.deviceName) ?? UIDevice.current.name
    }

    var resolvedTheme: TFThemeKey {
        if themeChoice == "system" {
            return UITraitCollection.current.userInterfaceStyle == .dark ? .night : .paper
        }
        return TFThemeKey(rawValue: themeChoice) ?? .paper
    }

    func setTheme(_ choice: String) {
        themeChoice = choice
        UserDefaults.standard.set(choice, forKey: DefaultsKey.theme)
    }

    func setQuality(_ value: String) {
        quality = value
        UserDefaults.standard.set(value, forKey: DefaultsKey.quality)
    }

    func setDeviceName(_ value: String) {
        deviceName = value
        UserDefaults.standard.set(value, forKey: DefaultsKey.deviceName)
    }

    func normalizeBaseURL(_ raw: String) throws -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { throw APIError.invalidURL }
        if !text.hasPrefix("http://") && !text.hasPrefix("https://") {
            text = "http://" + text
        }
        guard let url = URL(string: text), url.host != nil else { throw APIError.invalidURL }
        return text.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    private func checkServerID(_ remote: String, base: String) throws {
        if !serverID.isEmpty && serverID != remote {
            clearSession(keepServerInfo: false)
            throw APIError.http(0, "server_changed", "服务端标识已变化，为防止串服已清除本机登录，请重新连接")
        }
        serverID = remote
        UserDefaults.standard.set(remote, forKey: DefaultsKey.serverID)
        UserDefaults.standard.set(base, forKey: DefaultsKey.baseURL)
        baseURL = base
    }

    func signIn(base raw: String, username: String?, password: String) async throws {
        let base = try normalizeBaseURL(raw)
        let ping = try await APIClient.shared.ping(base: base)
        try checkServerID(ping.server_id, base: base)
        let auth = try await APIClient.shared.auth(
            base: base, username: username, password: password, deviceName: deviceName
        )
        try checkServerID(auth.server_id, base: base)
        serverName = ping.name
        UserDefaults.standard.set(ping.name, forKey: DefaultsKey.serverName)
        token = auth.token
        Keychain.save(auth.token, for: "device")
        APIClient.shared.configure(baseURL: base, token: auth.token)
        await refreshMe()
        isAuthenticated = true
    }

    func finishPairing(base raw: String, pairID: String, token newToken: String, remoteServerID: String, name: String) async throws {
        let base = try normalizeBaseURL(raw)
        try checkServerID(remoteServerID, base: base)
        serverName = name
        UserDefaults.standard.set(name, forKey: DefaultsKey.serverName)
        token = newToken
        Keychain.save(newToken, for: "device")
        APIClient.shared.configure(baseURL: base, token: newToken)
        await refreshMe()
        isAuthenticated = true
    }

    func restoreSession() async -> Bool {
        guard !token.isEmpty, !baseURL.isEmpty else { return false }
        APIClient.shared.configure(baseURL: baseURL, token: token)
        do {
            let ping = try await APIClient.shared.ping(base: baseURL)
            try checkServerID(ping.server_id, base: baseURL)
            serverName = ping.name
            await refreshMe()
            isAuthenticated = true
            return true
        } catch {
            isAuthenticated = false
            return false
        }
    }

    func refreshMe() async {
        if let me = try? await APIClient.shared.me() {
            self.me = me
            if let exp = me.experience {
                experienceMode = exp.mode
                UserDefaults.standard.set(exp.mode, forKey: DefaultsKey.experience)
            }
        }
    }

    func setExperience(_ mode: String) async throws {
        try await APIClient.shared.setExperience(mode)
        experienceMode = mode
        UserDefaults.standard.set(mode, forKey: DefaultsKey.experience)
        await refreshMe()
    }

    func clearSession(keepServerInfo: Bool) {
        token = ""
        isAuthenticated = false
        me = nil
        Keychain.delete(for: "device")
        APIClient.shared.configure(baseURL: keepServerInfo ? baseURL : "", token: "")
        if !keepServerInfo {
            serverID = ""
            serverName = ""
            baseURL = ""
            UserDefaults.standard.removeObject(forKey: DefaultsKey.serverID)
            UserDefaults.standard.removeObject(forKey: DefaultsKey.serverName)
            UserDefaults.standard.removeObject(forKey: DefaultsKey.baseURL)
        }
    }

    func signOut() async {
        try? await APIClient.shared.logout()
        clearSession(keepServerInfo: true)
    }
}

// MARK: - Bonjour Discovery

struct DiscoveredServer: Identifiable, Hashable {
    let id: String
    let name: String
    let address: String
}

@MainActor
final class ServerDiscovery: NSObject, ObservableObject, NetServiceBrowserDelegate, NetServiceDelegate {
    @Published var servers: [DiscoveredServer] = []
    private let browser = NetServiceBrowser()
    private var resolving: [NetService] = []

    nonisolated override init() {
        super.init()
    }

    func start() {
        stop()
        browser.delegate = self
        browser.searchForServices(ofType: "_trackferry._tcp.", inDomain: "local.")
    }

    func stop() {
        browser.stop()
        resolving.forEach { $0.stopMonitoring() }
        resolving.removeAll()
    }

    nonisolated func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        Task { @MainActor in
            service.delegate = self
            self.resolving.append(service)
            service.resolve(withTimeout: 5)
        }
    }

    nonisolated func netServiceDidResolveAddress(_ sender: NetService) {
        let host = sender.hostName ?? ""
        let port = sender.port
        let name = sender.name
        guard !host.isEmpty, port > 0 else { return }
        let addr = "http://\(host):\(port)"
        Task { @MainActor in
            let item = DiscoveredServer(id: "\(name)@\(addr)", name: name, address: addr)
            if !self.servers.contains(item) { self.servers.append(item) }
        }
    }
}
