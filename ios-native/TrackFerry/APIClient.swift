import Foundation
import UIKit

enum APIError: LocalizedError {
    case invalidURL
    case transport(Error)
    case http(Int, String, String)
    case decode(Error)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "服务器地址无效，请检查后重试"
        case .transport(let err):
            return "连不上服务器：\(err.localizedDescription)"
        case .http(let status, let code, let message):
            if !message.isEmpty { return message }
            return "请求失败（HTTP \(status) \(code)）"
        case .decode(let err):
            return "服务器返回的数据读不懂：\(err.localizedDescription)"
        }
    }
}

struct EmptyResponse: Decodable {}

final class APIClient {
    static let shared = APIClient()

    private var baseURL = ""
    private var token = ""

    private init() {}

    func configure(baseURL: String, token: String) {
        self.baseURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        self.token = token
    }

    var currentBaseURL: String { baseURL }

    func makeURL(_ path: String, query: [String: String] = [:], base: String? = nil) -> URL? {
        let root = (base ?? baseURL).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard var comp = URLComponents(string: root + path) else { return nil }
        if !query.isEmpty {
            comp.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        return comp.url
    }

    func request<T: Decodable>(
        _ path: String,
        method: String = "GET",
        query: [String: String] = [:],
        body: [String: Any]? = nil,
        authenticated: Bool = true,
        experienceHeader: Bool = false,
        base: String? = nil
    ) async throws -> T {
        guard let url = makeURL(path, query: query, base: base) else { throw APIError.invalidURL }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 30
        if authenticated && !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if experienceHeader {
            req.setValue("1", forHTTPHeaderField: "X-TrackFerry-Experience")
        }
        if let body = body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
        }
        let data: Data
        let resp: URLResponse
        do {
            (data, resp) = try await URLSession.shared.data(for: req)
        } catch {
            throw APIError.transport(error)
        }
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if !(200..<300).contains(status) {
            let err = try? JSONDecoder().decode(ErrorResponse.self, from: data)
            throw APIError.http(status, err?.error ?? "", err?.message ?? "")
        }
        if T.self == EmptyResponse.self {
            return EmptyResponse() as! T
        }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw APIError.decode(error)
        }
    }

    // MARK: - Discovery & Auth

    func ping(base: String) async throws -> PingResponse {
        try await request("/api/client/v1/ping", authenticated: false, base: base)
    }

    func auth(base: String, username: String?, password: String, deviceName: String) async throws -> AuthTokenResponse {
        var body: [String: Any] = [
            "password": password,
            "device_name": deviceName,
            "platform": "phone",
            "os_version": UIDevice.current.systemVersion,
            "app_version": AppInfo.version,
        ]
        if let username = username, !username.isEmpty { body["username"] = username }
        return try await request("/api/client/v1/auth", method: "POST", body: body, authenticated: false, base: base)
    }

    func pairStart(base: String, deviceName: String) async throws -> PairStartResponse {
        let body: [String: Any] = [
            "device_name": deviceName,
            "platform": "phone",
            "os_version": UIDevice.current.systemVersion,
            "app_version": AppInfo.version,
        ]
        return try await request("/api/client/v1/pair", method: "POST", body: body, authenticated: false, base: base)
    }

    func pairStatus(base: String, pairID: String) async throws -> PairStatusResponse {
        let encoded = pairID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? pairID
        return try await request("/api/client/v1/pair/\(encoded)", authenticated: false, base: base)
    }

    func me() async throws -> ClientMeResponse {
        try await request("/api/client/v1/me", experienceHeader: true)
    }

    func setExperience(_ mode: String) async throws {
        let _: EmptyResponse = try await request("/api/client/v1/me/experience", method: "PUT", body: ["mode": mode])
    }

    func logout() async throws {
        let _: EmptyResponse = try await request("/api/client/v1/logout", method: "POST")
    }

    // MARK: - Media URLs

    func streamURL(ref: String, quality: String, title: String = "", artist: String = "") -> URL? {
        let encoded = ref.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ref
        var query = ["quality": quality]
        if ref.hasPrefix("online:") {
            if !title.isEmpty { query["title"] = title }
            if !artist.isEmpty { query["artist"] = artist }
        }
        return makeURL("/api/client/v1/stream/\(encoded)", query: query)
    }

    func coverURL(id: String, size: Int = 600) -> URL? {
        guard !id.isEmpty, id != "null" else { return nil }
        if id.hasPrefix("http://") || id.hasPrefix("https://") {
            return URL(string: id)
        }
        let s = size <= 160 ? "160" : (size <= 600 ? "600" : "1024")
        if id.hasPrefix("/") {
            return makeURL(id)
        }
        let encoded = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        return makeURL("/api/client/v1/cover/\(encoded)", query: ["size": s])
    }

    func coverData(id: String, size: Int = 160) async throws -> Data? {
        guard let url = coverURL(id: id, size: size) else { return nil }
        var req = URLRequest(url: url)
        if !token.isEmpty { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return data
        } catch {
            return nil
        }
    }
}

enum AppInfo {
    static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.32.0"
    static let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
}
