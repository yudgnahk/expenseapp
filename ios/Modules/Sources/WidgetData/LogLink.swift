import Foundation
import Observation

/// "Open the app ready to log", from a widget: `expenseapp://log?category=<id>`.
public struct LogLink: Equatable, Sendable {
    public let categoryId: UUID?

    public init(categoryId: UUID? = nil) { self.categoryId = categoryId }

    /// Nil for any other address, such as the one Shortcuts opens after a test run.
    /// Any app or web page can open these, so a link only ever opens the form: it never saves anything.
    public init?(_ url: URL) {
        guard url.host() == "log", let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        categoryId = parts.queryItems?.first { $0.name == "category" }?.value.flatMap(UUID.init(uuidString:))
    }

    public func url(scheme: String) -> URL? {
        var parts = URLComponents()
        parts.scheme = scheme
        parts.host = "log"
        parts.queryItems = categoryId.map { [URLQueryItem(name: "category", value: $0.uuidString.lowercased())] }
        return parts.url
    }
}

/// Holds a link until the app can show the form: the screens may still be loading, or locked.
@MainActor
@Observable
public final class LinkInbox {
    public static let shared = LinkInbox()

    public var pending: LogLink?

    public init() {}

    public func take() -> LogLink? {
        defer { pending = nil }
        return pending
    }
}
