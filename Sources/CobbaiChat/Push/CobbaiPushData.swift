import Foundation

struct CobbaiPushData: Equatable, Sendable {
    let chatId: String
    let conversationId: Int
    let messageId: Int

    init?(userInfo: [AnyHashable: Any]) {
        guard
            userInfo["cobbai"] as? String == "1",
            let chatId = userInfo["cobbai_chat_id"] as? String, !chatId.isEmpty,
            let conversationId = Self.positiveInteger(userInfo["cobbai_conversation_id"]),
            let messageId = Self.positiveInteger(userInfo["cobbai_message_id"])
        else {
            return nil
        }

        self.chatId = chatId
        self.conversationId = conversationId
        self.messageId = messageId
    }

    private static func positiveInteger(_ value: Any?) -> Int? {
        guard
            let string = value as? String,
            !string.isEmpty,
            string.allSatisfy({ $0.isASCII && $0.isNumber }),
            let number = Int(string),
            number > 0
        else {
            return nil
        }

        return number
    }
}
