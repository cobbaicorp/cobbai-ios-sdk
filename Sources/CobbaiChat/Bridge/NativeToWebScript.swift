import Foundation

enum NativeToWebScript {
    static func make(_ type: NativeToWebType, payload: [String: Any]) -> String {
        let envelope: [String: Any] = ["type": type.rawValue, "payload": payload]
        let data = json(envelope)
        return "window.dispatchEvent(new MessageEvent('message', { data: \(json(data)) })); true;"
    }

    static func visibility(_ visible: Bool) -> String {
        make(.visibility, payload: ["visible": visible])
    }

    static func safeArea(_ insets: WebSafeArea) -> String {
        make(.safeArea, payload: insets.jsonObject)
    }

    static func openConversation(_ conversationId: Int) -> String {
        make(.openConversation, payload: ["conversation_id": conversationId])
    }

    enum PushTokenAction: String {
        case register
        case unregister
    }

    static func pushToken(_ action: PushTokenAction, _ token: PushToken) -> String {
        var payload: [String: Any] = ["action": action.rawValue, "token": token.token, "provider": token.provider]
        if action == .register { payload["apns_environment"] = token.environment.rawValue }
        return make(.pushToken, payload: payload)
    }

    static func json(_ value: Any) -> String {
        guard
            isValidJSON(value),
            let data = try? JSONSerialization.data(
                withJSONObject: value,
                options: [.fragmentsAllowed, .sortedKeys, .withoutEscapingSlashes]
            ),
            let string = String(data: data, encoding: .utf8)
        else {
            return "null"
        }

        return string
    }

    private static func isValidJSON(_ value: Any) -> Bool {
        if let number = value as? Double { return number.isFinite }
        if value is String || value is NSNumber || value is NSNull { return true }
        return JSONSerialization.isValidJSONObject(value)
    }
}
