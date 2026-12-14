import Foundation

public enum APIError: Error, Equatable, Sendable {
    /// The server answered with its error envelope.
    case server(status: Int, code: String, message: String)
    case invalidResponse
    case notSignedIn
}

/// Supplies the current access token. The real one (week 3) reads the Keychain
/// and refreshes through POST /v1/auth/refresh; tokens never go in UserDefaults or SQLite.
public protocol AccessTokenProvider: Sendable {
    func accessToken() async throws -> String?
}

public struct NoToken: AccessTokenProvider {
    public init() {}
    public func accessToken() async throws -> String? { nil }
}

/// A thin async client for the backend in backend/. One method per route in docs/openapi.yaml.
public struct APIClient: Sendable {
    public let baseURL: URL
    let session: URLSession
    let tokens: any AccessTokenProvider

    public init(baseURL: URL, tokens: any AccessTokenProvider = NoToken(), session: URLSession = .shared) {
        self.baseURL = baseURL
        self.tokens = tokens
        self.session = session
    }

    static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.keyEncodingStrategy = .convertToSnakeCase
        e.dateEncodingStrategy = .iso8601
        return e
    }

    static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        // Go writes RFC 3339 times, sometimes with fractional seconds.
        d.dateDecodingStrategy = .custom { decoder in
            let s = try decoder.singleValueContainer().decode(String.self)
            if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(s) {
                return date
            }
            return try Date.ISO8601FormatStyle().parse(s)
        }
        return d
    }

    // MARK: Routes

    public func health() async throws -> Bool {
        struct Health: Decodable { let status: String }
        let h: Health = try await send("GET", "healthz", authenticated: false)
        return h.status == "ok"
    }

    /// POST /v1/parse. Try `QuickTextParser` on device first; call this only when it returns nil.
    public func parse(_ request: ParseRequest) async throws -> ParseResponse {
        try await send("POST", "v1/parse", body: Self.encoder.encode(request))
    }

    public func defaultCategories(locale: Locale = .current) async throws -> [DefaultCategoryDTO] {
        struct Wrapper: Decodable { let categories: [DefaultCategoryDTO] }
        let lang = locale.language.languageCode?.identifier ?? "en"
        let w: Wrapper = try await send("GET", "v1/categories/defaults",
                                        query: [URLQueryItem(name: "locale", value: lang)], authenticated: false)
        return w.categories
    }

    // MARK: Transport

    func send<Response: Decodable>(_ method: String, _ path: String, query: [URLQueryItem] = [],
                                   body: Data? = nil,
                                   authenticated: Bool = true) async throws -> Response {
        var url = baseURL.appending(path: path)
        if !query.isEmpty { url.append(queryItems: query) }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if authenticated {
            guard let token = try await tokens.accessToken() else { throw APIError.notSignedIn }
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            if let e = try? Self.decoder.decode(APIErrorBody.self, from: data) {
                throw APIError.server(status: http.statusCode, code: e.error.code, message: e.error.message)
            }
            throw APIError.server(status: http.statusCode, code: "unknown", message: "")
        }
        return try Self.decoder.decode(Response.self, from: data)
    }
}
