import Foundation

enum ChatTiming {
    static let readyTimeout: TimeInterval = 10
    static let sheetTransition: TimeInterval = 0.2
    static let loaderFadeOut: TimeInterval = 0.15
    static let processGoneRetryLimit = 3
    static let processGoneRetryWindow: TimeInterval = 60
    static let launcherFallbackDelay: TimeInterval = 3
    static let launcherFadeIn: TimeInterval = 0.15
    static let launcherBadgeAppear: TimeInterval = 0.22
    static let launcherBadgePulse: TimeInterval = 0.38
    static let bannerAppear: TimeInterval = 0.2
    static let bannerAutoHide: TimeInterval = 5
    static let bannerFadeOut: TimeInterval = 0.15
}

enum PlaceholderMode: Equatable {
    case loading
    case unavailable
}

enum ChatRules {
    static func placeholder(visible: Bool, ready: Bool, failed: Bool) -> PlaceholderMode? {
        guard visible, !ready else { return nil }
        return failed ? .unavailable : .loading
    }

    static func processGoneDecision(previous: [Date], now: Date) -> (remount: Bool, occurrences: [Date]) {
        let recent = previous.filter { $0 <= now && now.timeIntervalSince($0) <= ChatTiming.processGoneRetryWindow }
        let occurrences = recent + [now]
        return (occurrences.count < ChatTiming.processGoneRetryLimit, occurrences)
    }

    static func badgeText(_ total: Int?) -> String {
        guard let total, total > 0 else { return "" }
        return total > 9 ? "9+" : String(total)
    }

    static func shouldShowLauncher(
        launcherVisible: Bool,
        visible: Bool,
        presented: Bool,
        appearance: LauncherAppearance?
    ) -> Bool {
        launcherVisible && !visible && !presented && appearance != nil
    }
}

struct InAppBanner: Equatable {
    let chatId: String
    let conversationId: Int
    let messageId: Int
    let senderName: String?
    let preview: String

    var key: String { "\(conversationId):\(messageId)" }
}

struct InAppBannerQueue {
    private(set) var active: InAppBanner?
    private var shownKeys: Set<String> = []
    private var shownOrder: [String] = []
    private static let rememberedKeys = 500

    mutating func offer(_ banner: InAppBanner, enabled: Bool, chatOnScreen: Bool) -> Bool {
        guard enabled, !chatOnScreen, !shownKeys.contains(banner.key) else { return false }

        shownKeys.insert(banner.key)
        shownOrder.append(banner.key)
        if shownOrder.count > Self.rememberedKeys {
            shownKeys.remove(shownOrder.removeFirst())
        }

        active = banner
        return true
    }

    mutating func dismiss(key: String? = nil) {
        guard key == nil || active?.key == key else { return }
        active = nil
    }
}

struct ChatCopy: Equatable {
    let unavailableTitle: String
    let unavailableBody: String
    let retry: String
    let close: String
    let launcherLabel: String
    let bannerHint: String
    let bannerSenderFallback: String
    private let unreadFormat: String

    func unreadValue(_ total: Int?) -> String? {
        guard let total, total > 0 else { return nil }
        return String(format: unreadFormat, total)
    }

    static func forLocale(_ locale: String?) -> ChatCopy {
        let isFrench = locale?.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("fr") ?? false
        return isFrench ? french : english
    }

    static let english = ChatCopy(
        unavailableTitle: "Chat unavailable",
        unavailableBody: "Check your connection and try again.",
        retry: "Try again",
        close: "Close",
        launcherLabel: "Open chat",
        bannerHint: "Opens the conversation",
        bannerSenderFallback: "Support",
        unreadFormat: "%d unread"
    )

    static let french = ChatCopy(
        unavailableTitle: "Chat indisponible",
        unavailableBody: "Vérifiez votre connexion et réessayez.",
        retry: "Réessayer",
        close: "Fermer",
        launcherLabel: "Ouvrir le chat",
        bannerHint: "Ouvre la conversation",
        bannerSenderFallback: "Support",
        unreadFormat: "%d non lus"
    )
}
