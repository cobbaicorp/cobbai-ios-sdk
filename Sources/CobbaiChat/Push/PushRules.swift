import Foundation
import UserNotifications

struct PushToken: Equatable, Sendable {
    let token: String
    let environment: ApsEnvironment

    var provider: String { "apns" }

    init?(deviceToken: Data, environment: ApsEnvironment) {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        self.init(token: hex, environment: environment)
    }

    init?(token: String, environment: ApsEnvironment) {
        guard BridgeValidators.isPushToken(token) else { return nil }
        self.token = token
        self.environment = environment
    }

    var redacted: String { token.count <= 6 ? "…<redacted>" : "…\(token.suffix(6))" }
}

enum ForegroundDecision: Equatable {
    case nothing
    case banner(InAppBanner)
    case system
}

enum PushRules {
    struct MountedChat: Equatable {
        var chatId: String
        var connected: Bool
        var bannerEnabled: Bool
    }

    static func foreground(_ push: CobbaiPushData, title: String?, body: String?, mounted: MountedChat?) -> ForegroundDecision {
        guard let mounted, mounted.chatId == push.chatId else { return .system }
        if mounted.connected { return .nothing }
        guard mounted.bannerEnabled else { return .system }

        guard let preview = trimmed(body) else {
            return .nothing
        }

        return .banner(InAppBanner(
            chatId: push.chatId,
            conversationId: push.conversationId,
            messageId: push.messageId,
            senderName: trimmed(title),
            preview: preview
        ))
    }

    private static func trimmed(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        return value
    }

    static func presentationOptions(for decision: ForegroundDecision) -> UNNotificationPresentationOptions {
        switch decision {
        case .nothing, .banner: return []
        case .system: return [.banner, .list, .sound]
        }
    }

    static func status(
        authorization: UNAuthorizationStatus,
        enabled: Bool,
        pushEntitled: Bool,
        registrationFailed: Bool
    ) -> CobbaiPushStatus {
        switch authorization {
        case .denied:
            return .denied
        case .notDetermined:
            return pushEntitled ? .notAsked : .unavailable
        default:
            guard pushEntitled, !registrationFailed else { return .unavailable }
            return enabled ? .granted : .stopped
        }
    }
}

struct HandledTaps {
    private var keys: [String] = []
    static let capacity = 100

    mutating func insert(_ push: CobbaiPushData) -> Bool {
        let key = "\(push.chatId):\(push.messageId)"
        guard !keys.contains(key) else { return false }

        keys.append(key)
        if keys.count > Self.capacity {
            keys.removeFirst(keys.count - Self.capacity)
        }
        return true
    }
}
