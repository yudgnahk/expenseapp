import Foundation

// Request and response types for the backend. docs/openapi.yaml is the contract:
// change it first, then the Go handler, then these types.

public struct APIErrorBody: Decodable, Sendable {
    public struct Detail: Decodable, Sendable {
        public let code: String
        public let message: String
    }
    public let error: Detail
}

public struct CategoryOption: Codable, Sendable, Hashable {
    public let key: String
    public let name: String
    public init(key: String, name: String) {
        self.key = key
        self.name = name
    }
}

public struct ParseImage: Codable, Sendable {
    public let mediaType: String
    /// Base64. Downscale before sending; the server never stores images.
    public let data: String
    public init(mediaType: String, data: String) {
        self.mediaType = mediaType
        self.data = data
    }
}

public enum ParseKind: String, Codable, Sendable {
    case text, voice, receipt, screenshot, notification, applepay
}

public struct ParseRequest: Encodable, Sendable {
    public var kind: ParseKind
    public var text: String?
    public var images: [ParseImage]?
    public var locale: String
    public var timezone: String
    public var primaryCurrency: String
    public var categories: [CategoryOption]

    public init(kind: ParseKind, text: String? = nil, images: [ParseImage]? = nil,
                locale: Locale = .current, timeZone: TimeZone = .current,
                primaryCurrency: String, categories: [CategoryOption]) {
        self.kind = kind
        self.text = text
        self.images = images
        self.locale = locale.identifier(.bcp47)
        self.timezone = timeZone.identifier
        self.primaryCurrency = primaryCurrency
        self.categories = categories
    }
}

public struct SuggestedTransaction: Decodable, Sendable, Hashable {
    public struct Confidence: Decodable, Sendable, Hashable {
        public let amount: Double?
        public let currency: Double?
        public let category: Double?
        public let occurredAt: Double?
    }
    public let kind: String
    public let amountMinor: Int64
    public let currency: String
    public let occurredAt: Date?
    public let merchant: String?
    public let note: String?
    public let categoryKey: String?
    public let confidence: Confidence
}

public struct ParseResponse: Decodable, Sendable {
    public let transactions: [SuggestedTransaction]
    /// "rules", or the provider that answered.
    public let source: String
    public let remainingQuota: Int?
}

public struct DefaultCategoryDTO: Decodable, Sendable, Hashable {
    public let systemKey: String
    public let kind: String
    public let name: String
    public let icon: String
    public let color: String
}
