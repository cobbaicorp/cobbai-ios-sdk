import Foundation

enum WebToNativeType: String, CaseIterable {
    case ready = "cobbai:ready"
    case close = "cobbai:close"
    case newMessage = "cobbai:new-message"
    case unread = "cobbai:unread"
    case launcher = "cobbai:launcher"
    case error = "cobbai:error"
    case pushTokenRegistered = "cobbai:push-token-registered"
}

enum NativeToWebType: String {
    case appState = "cobbai:app-state"
    case network = "cobbai:network"
    case openConversation = "cobbai:open-conversation"
    case pushToken = "cobbai:push-token"
    case safeArea = "cobbai:safe-area"
    case visibility = "cobbai:visibility"
}

struct BridgeMessage {
    let type: WebToNativeType
    let payload: [String: Any]

    static func parse(_ body: Any) -> BridgeMessage? {
        guard
            let raw = body as? String,
            let data = raw.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
            let envelope = object as? [String: Any],
            let typeString = envelope["type"] as? String,
            let type = WebToNativeType(rawValue: typeString)
        else {
            return nil
        }

        switch envelope["payload"] {
        case nil, is NSNull, is [Any]:
            return BridgeMessage(type: type, payload: [:])
        case let payload as [String: Any]:
            return BridgeMessage(type: type, payload: payload)
        default:
            return nil
        }
    }
}

struct NewMessagePayload: Equatable {
    let conversationId: Int
    let messageId: Int
    let speaker: CobbaiNewMessage.Speaker
    let senderName: String?
    let preview: String?
}

struct LauncherAppearance: Equatable {
    let backgroundColor: String
    let textColor: String

    static let fallback = LauncherAppearance(backgroundColor: "#2D2D30", textColor: "#FFFFFF")
}

struct PushTokenRegisteredPayload: Equatable {
    let token: String
    let provider: String
    let unregisterSecret: String
}

enum BridgeValidators {
    static func newMessage(_ payload: [String: Any]) -> NewMessagePayload? {
        guard
            let conversationId = positiveInteger(payload["conversation_id"]),
            let messageId = positiveInteger(payload["message_id"]),
            let speakerString = payload["speaker"] as? String,
            let speaker = CobbaiNewMessage.Speaker(rawValue: speakerString)
        else {
            return nil
        }

        return NewMessagePayload(
            conversationId: conversationId,
            messageId: messageId,
            speaker: speaker,
            senderName: displayText(payload["sender_name"], maxLength: 80),
            preview: displayText(payload["preview"], maxLength: 160)
        )
    }

    static func unread(_ payload: [String: Any]) -> Int? {
        guard let total = integer(payload["total"]), total >= 0 else { return nil }
        return total
    }

    static func launcher(_ payload: [String: Any]) -> LauncherAppearance? {
        guard
            let background = payload["background_color"] as? String, HexColor.isValid(background),
            let text = payload["text_color"] as? String, HexColor.isValid(text)
        else {
            return nil
        }

        return LauncherAppearance(backgroundColor: background, textColor: text)
    }

    static func pushTokenRegistered(_ payload: [String: Any]) -> PushTokenRegisteredPayload? {
        guard
            let token = payload["token"] as? String, isPushToken(token),
            let provider = payload["provider"] as? String, provider == "apns" || provider == "fcm",
            let secret = payload["unregister_secret"] as? String, isUnregisterSecret(secret)
        else {
            return nil
        }

        return PushTokenRegisteredPayload(token: token, provider: provider, unregisterSecret: secret)
    }

    static func integer(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else {
            return nil
        }

        let double = number.doubleValue
        guard double.isFinite, double.rounded() == double, abs(double) <= 9_007_199_254_740_991 else {
            return nil
        }

        return Int(double)
    }

    static func positiveInteger(_ value: Any?) -> Int? {
        guard let number = integer(value), number > 0 else { return nil }
        return number
    }

    static func displayText(_ value: Any?, maxLength: Int) -> String? {
        guard let string = value as? String else { return nil }

        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.unicodeScalars.count <= maxLength else { return nil }
        return trimmed
    }

    static func isPushToken(_ value: String) -> Bool {
        let allowed = Set(":_-.")
        return (1...4096).contains(value.count)
            && value.allSatisfy { ($0.isASCII && ($0.isLetter || $0.isNumber)) || allowed.contains($0) }
    }

    static func isUnregisterSecret(_ value: String) -> Bool {
        value.count == 64 && value.allSatisfy { $0.isASCII && ($0.isNumber || ("a"..."f").contains($0)) }
    }
}

enum HexColor {
    static func isValid(_ value: String) -> Bool {
        components(value) != nil
    }

    static func components(_ value: String) -> (red: Double, green: Double, blue: Double, alpha: Double)? {
        guard value.hasPrefix("#") else { return nil }

        let digits = Array(value.dropFirst())
        guard [3, 4, 6, 8].contains(digits.count), digits.allSatisfy({ $0.isASCII && $0.isHexDigit }) else {
            return nil
        }

        let expanded: [Character] = digits.count <= 4 ? digits.flatMap { [$0, $0] } : digits
        var channels: [Double] = stride(from: 0, to: expanded.count, by: 2).map {
            Double(Int(String(expanded[$0...$0 + 1]), radix: 16) ?? 0) / 255
        }
        if channels.count == 3 { channels.append(1) }

        return (channels[0], channels[1], channels[2], channels[3])
    }
}
