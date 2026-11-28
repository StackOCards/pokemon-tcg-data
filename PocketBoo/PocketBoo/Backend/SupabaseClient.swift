import Foundation

/// Read from Info.plist, which is populated from Config/Secrets.xcconfig
/// (git-ignored). Missing config simply means "live mode unavailable".
struct SupabaseConfig {
    let url: URL
    let anonKey: String

    static func fromBundle(_ bundle: Bundle = .main) -> SupabaseConfig? {
        guard
            let host = (bundle.object(forInfoDictionaryKey: "SupabaseHost") as? String)?.trimmingCharacters(in: .whitespaces),
            let key = (bundle.object(forInfoDictionaryKey: "SupabaseAnonKey") as? String)?.trimmingCharacters(in: .whitespaces),
            !host.isEmpty, !key.isEmpty, !host.contains("$("),
            let url = URL(string: host.hasPrefix("http") ? host : "https://\(host)")
        else { return nil }
        return SupabaseConfig(url: url, anonKey: key)
    }
}

struct AuthSession: Codable, Equatable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
    var userId: UUID
    var email: String?
}

enum BackendError: LocalizedError {
    case notConfigured
    case notSignedIn
    case emailConfirmationRequired
    case server(status: Int, message: String)
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: return "PocketBoo isn't connected to a backend yet. Add your Supabase keys (see README) or use demo mode."
        case .notSignedIn: return "Please sign in again."
        case .emailConfirmationRequired: return "Check your inbox to confirm your email, then sign in."
        case .server(_, let message): return message
        case .decoding(let detail): return "Unexpected response from the server. (\(detail))"
        }
    }
}

/// Minimal Supabase client: GoTrue auth, PostgREST tables/RPC, Edge Functions.
/// Deliberately tiny to avoid a heavy dependency for a handful of endpoints.
@MainActor
final class SupabaseClient {
    let config: SupabaseConfig
    private(set) var session: AuthSession? {
        didSet { KeychainStore.save(session, account: Self.sessionAccount) }
    }
    private let http: URLSession
    private static let sessionAccount = "supabase.session"

    init(config: SupabaseConfig, http: URLSession = .shared) {
        self.config = config
        self.http = http
        self.session = KeychainStore.load(AuthSession.self, account: Self.sessionAccount)
    }

    var isSignedIn: Bool { session != nil }
    var userId: UUID? { session?.userId }

    // MARK: - Auth

    private struct AuthResponse: Decodable {
        struct User: Decodable { let id: UUID; let email: String? }
        let accessToken: String?
        let refreshToken: String?
        let expiresIn: Double?
        let user: User?
        // sign-up without a session returns the user at the top level
        let id: UUID?
    }

    func signUp(email: String, password: String) async throws {
        let response: AuthResponse = try await send(
            path: "auth/v1/signup", method: "POST", body: ["email": email, "password": password], authorized: false)
        guard response.accessToken != nil else { throw BackendError.emailConfirmationRequired }
        try adopt(response, email: email)
    }

    func signIn(email: String, password: String) async throws {
        let response: AuthResponse = try await send(
            path: "auth/v1/token", query: [URLQueryItem(name: "grant_type", value: "password")], method: "POST",
            body: ["email": email, "password": password], authorized: false)
        try adopt(response, email: email)
    }

    func signOut() async {
        if session != nil {
            _ = try? await sendRaw(path: "auth/v1/logout", method: "POST", body: EmptyBody?.none, authorized: true)
        }
        session = nil
    }

    private func adopt(_ r: AuthResponse, email: String?) throws {
        guard let access = r.accessToken, let refresh = r.refreshToken, let user = r.user else {
            throw BackendError.decoding("missing session")
        }
        session = AuthSession(accessToken: access, refreshToken: refresh,
                              expiresAt: Date().addingTimeInterval(r.expiresIn ?? 3600),
                              userId: user.id, email: user.email ?? email)
    }

    private var refreshTask: Task<Void, Error>?

    private func validAccessToken() async throws -> String {
        guard let current = session else { throw BackendError.notSignedIn }
        if current.expiresAt.timeIntervalSinceNow > 60 { return current.accessToken }
        if let task = refreshTask {
            try await task.value
        } else {
            let task = Task { [weak self] in
                guard let self else { return }
                defer { self.refreshTask = nil }
                do {
                    let r: AuthResponse = try await self.send(
                        path: "auth/v1/token", query: [URLQueryItem(name: "grant_type", value: "refresh_token")],
                        method: "POST", body: ["refresh_token": current.refreshToken], authorized: false)
                    try self.adopt(r, email: current.email)
                } catch BackendError.server(let status, _) where (400..<500).contains(status) {
                    self.session = nil
                    throw BackendError.notSignedIn
                }
            }
            refreshTask = task
            try await task.value
        }
        guard let token = session?.accessToken else { throw BackendError.notSignedIn }
        return token
    }

    // MARK: - PostgREST

    func rpc<T: Decodable, P: Encodable>(_ function: String, params: P) async throws -> T {
        try await send(path: "rest/v1/rpc/\(function)", method: "POST", body: params, authorized: true)
    }

    func rpc<T: Decodable>(_ function: String) async throws -> T {
        try await rpc(function, params: EmptyBody())
    }

    func rpcVoid<P: Encodable>(_ function: String, params: P) async throws {
        try await sendRaw(path: "rest/v1/rpc/\(function)", method: "POST", body: params, authorized: true)
    }

    func rpcVoid(_ function: String) async throws {
        try await rpcVoid(function, params: EmptyBody())
    }

    func upsert(_ table: String, _ row: some Encodable, onConflict: String) async throws {
        _ = try await sendRaw(path: "rest/v1/\(table)", query: [URLQueryItem(name: "on_conflict", value: onConflict)],
                              method: "POST", body: row, authorized: true,
                              extraHeaders: ["Prefer": "resolution=merge-duplicates,return=minimal"])
    }

    // MARK: - Edge Functions

    func invoke<T: Decodable, B: Encodable>(_ function: String, body: B) async throws -> T {
        try await send(path: "functions/v1/\(function)", method: "POST", body: body, authorized: true)
    }

    // MARK: - Transport

    struct EmptyBody: Codable {}

    private func send<T: Decodable, B: Encodable>(path: String, query: [URLQueryItem] = [], method: String,
                                                  body: B?, authorized: Bool) async throws -> T {
        let data = try await sendRaw(path: path, query: query, method: method, body: body, authorized: authorized)
        do {
            return try BackendCoding.decoder.decode(T.self, from: data.isEmpty ? Data("null".utf8) : data)
        } catch {
            throw BackendError.decoding(String(describing: error).prefix(160).description)
        }
    }

    @discardableResult
    private func sendRaw<B: Encodable>(path: String, query: [URLQueryItem] = [], method: String, body: B?,
                                       authorized: Bool, extraHeaders: [String: String] = [:]) async throws -> Data {
        var components = URLComponents(url: config.url.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }
        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue(config.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var bearer = config.anonKey
        if authorized { bearer = try await validAccessToken() }
        request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
        extraHeaders.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        if let body { request.httpBody = try BackendCoding.encoder.encode(body) }

        let (data, response) = try await http.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            if status == 401, authorized { session = nil; throw BackendError.notSignedIn }
            throw BackendError.server(status: status, message: Self.errorMessage(from: data) ?? "Request failed (\(status)).")
        }
        return data
    }

    private static func errorMessage(from data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        for key in ["message", "msg", "error_description", "error"] {
            if let s = json[key] as? String, !s.isEmpty { return s }
        }
        return nil
    }
}

enum BackendCoding {
    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        d.dateDecodingStrategy = .custom { decoder in
            let c = try decoder.singleValueContainer()
            let raw = try c.decode(String.self)
            if let date = parseTimestamp(raw) { return date }
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Bad date: \(raw)")
        }
        return d
    }()

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.keyEncodingStrategy = .convertToSnakeCase
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    /// Postgres emits microsecond precision ("2026-11-28T09:12:03.123456+00:00");
    /// ISO8601DateFormatter only handles milliseconds, so trim first.
    static func parseTimestamp(_ raw: String) -> Date? {
        var s = raw.replacingOccurrences(of: " ", with: "T")
        if let dot = s.firstIndex(of: ".") {
            let fracStart = s.index(after: dot)
            let fracEnd = s[fracStart...].firstIndex(where: { !$0.isNumber }) ?? s.endIndex
            let digits = s[fracStart..<fracEnd]
            let ms = String(digits.prefix(3)).padding(toLength: 3, withPad: "0", startingAt: 0)
            s.replaceSubrange(fracStart..<fracEnd, with: ms)
        }
        if s.hasSuffix("+00") { s += ":00" }
        return withFraction.date(from: s) ?? plain.date(from: s)
    }

    private static let withFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let plain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
}
