import Foundation

/// A metadata value sent to Cobbai with the chat user: a string, a number, a boolean or null. Write
/// it as a literal: `["plan": "pro", "seats": 3, "trial": false, "referrer": nil]`.
public enum CobbaiMetadataValue: Equatable, Hashable, Sendable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case null
}

extension CobbaiMetadataValue: ExpressibleByStringLiteral, ExpressibleByIntegerLiteral,
    ExpressibleByFloatLiteral, ExpressibleByBooleanLiteral, ExpressibleByNilLiteral
{
    /// `"pro"`
    public init(stringLiteral value: String) { self = .string(value) }
    /// `3`
    public init(integerLiteral value: Int) { self = .number(Double(value)) }
    /// `4.5`. NaN and infinity are sent as null.
    public init(floatLiteral value: Double) { self = .number(value) }
    /// `true`
    public init(booleanLiteral value: Bool) { self = .bool(value) }
    /// `nil`
    public init(nilLiteral: ()) { self = .null }
}

/// What the chat loads. Changing any of these values with `Cobbai.update(_:)` loads a new page.
/// To change one value, start from `Cobbai.configuration`: `update` replaces the whole configuration.
public struct CobbaiConfiguration: Equatable, Sendable {
    /// The Cobbai server, e.g. `https://app.cobbai.com`. A trailing slash is ignored.
    public var baseURL: URL
    /// The chat connector id from the Cobbai back office.
    public var chatId: String
    /// A signed token identifying your user, when your chat uses authenticated users.
    public var authToken: String?
    /// Your user's id, when your chat identifies users without a signed token.
    public var userId: String?
    /// Your user's details shown with their conversations (the fields of the chat's settings), e.g.
    /// `["plan": "pro"]`. Ignored for anonymous visitors.
    public var metadata: [String: CobbaiMetadataValue]
    /// A language code such as `en` or `fr`. `nil` lets the chat choose.
    public var locale: String?

    /// Only `baseURL` and `chatId` are required; the identity depends on the security mode of your
    /// chat (anonymous: none, `userId`, or a signed `authToken`).
    public init(
        baseURL: URL,
        chatId: String,
        authToken: String? = nil,
        userId: String? = nil,
        metadata: [String: CobbaiMetadataValue] = [:],
        locale: String? = nil
    ) {
        self.baseURL = baseURL
        self.chatId = chatId
        self.authToken = authToken
        self.userId = userId
        self.metadata = metadata
        self.locale = locale
    }
}

/// How the SDK behaves. Fixed for the lifetime of `Cobbai.start(_:options:)`.
public struct CobbaiOptions: Equatable, Sendable {
    /// Load the chat at start-up, before the first open, so it opens instantly and the launcher
    /// badge stays live. Without it, the chat loads on the first open.
    public var prewarm: Bool
    /// Show a native banner for a support reply while the chat is closed.
    public var inAppBanner: Bool

    /// Both on by default.
    public init(prewarm: Bool = true, inAppBanner: Bool = true) {
        self.prewarm = prewarm
        self.inAppBanner = inAppBanner
    }
}
