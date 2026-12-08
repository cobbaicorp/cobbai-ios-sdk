import Foundation

/// An error reported through `CobbaiDelegate.cobbaiDidFail(_:)`.
public struct CobbaiError: Error, Equatable, Sendable {
    /// `chat_error`, `init_script_load_error`, `ready_timeout` or `webview_process_gone`.
    public var code: String
    /// A description for your logs, in English. Not meant for your users.
    public var message: String

    /// Errors come from the SDK: you do not need to create one.
    public init(code: String, message: String) {
        self.code = code
        self.message = message
    }
}

/// A support reply, reported whether or not the chat is open.
public struct CobbaiNewMessage: Equatable, Sendable {
    /// Who wrote the reply.
    public enum Speaker: String, Sendable {
        /// A human agent.
        case agent
        /// An automatic or AI reply.
        case auto
    }

    /// The conversation the reply belongs to.
    public var conversationId: Int
    /// The reply itself: one event per id.
    public var messageId: Int
    public var speaker: Speaker
    /// Display text, never HTML.
    public var senderName: String?
    /// The reply as plain text, at most about 100 characters. Display text, never HTML.
    public var preview: String?
    /// True while the chat surface is open.
    public var chatVisible: Bool

    /// Messages come from the SDK: you do not need to create one (except in your tests).
    public init(
        conversationId: Int,
        messageId: Int,
        speaker: Speaker,
        senderName: String? = nil,
        preview: String? = nil,
        chatVisible: Bool
    ) {
        self.conversationId = conversationId
        self.messageId = messageId
        self.speaker = speaker
        self.senderName = senderName
        self.preview = preview
        self.chatVisible = chatVisible
    }
}

/// Whether Cobbai pushes reach this device.
public enum CobbaiPushStatus: String, Sendable {
    /// The user has not been asked for notification permission yet.
    case notAsked = "not-asked"
    /// Notifications are allowed and Cobbai pushes are on.
    case granted
    /// The user refused notifications (they can change it in Settings).
    case denied
    /// Permission is granted, but the app turned Cobbai pushes off (`Cobbai.setPushEnabled(false)`).
    case stopped
    /// Pushes cannot work in this build (no `aps-environment` entitlement, simulator without token).
    case unavailable
}
