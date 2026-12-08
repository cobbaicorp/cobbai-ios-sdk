import UIKit
import UserNotifications

@MainActor
protocol PushChat: AnyObject {
    var pushChatId: String { get }
    func pushMountedState(appActive: Bool) -> PushRules.MountedChat?
    func pushTokenDidChange()
    func showPushBanner(_ banner: InAppBanner)
    func openConversationFromPush(_ conversationId: Int)
}

@MainActor
protocol PushAuthorization: AnyObject {
    func currentStatus() async -> UNAuthorizationStatus
    func request() async -> UNAuthorizationStatus
    func registerForRemoteNotifications()
}

@MainActor
final class PushCenter {
    static let shared = PushCenter(
        authorization: SystemPushAuthorization(),
        defaults: .standard,
        environment: ApsEnvironment.current
    )

    var chatProvider: () -> PushChat? = { nil }
    var statusDidChange: (CobbaiPushStatus) -> Void = { _ in }
    var log: (String) -> Void = { message in
        #if DEBUG
        print("[cobbai][push] \(message)")
        #endif
    }

    var registrationDidArrive: (PushRegistration) -> Void = { PushLogout.shared.remember($0) }

    private let authorization: PushAuthorization
    private let defaults: UserDefaults
    private let environment: ApsEnvironment.Reading

    private(set) var deviceToken: PushToken?
    private(set) var pendingOpen: (chatId: String, conversationId: Int)?
    private var handledTaps = HandledTaps()
    private var authorizationStatus: UNAuthorizationStatus = .notDetermined
    private var registrationFailed = false
    private var reportedStatus: CobbaiPushStatus?
    private var activationObserver: NSObjectProtocol?

    static let enabledKey = "com.cobbai.chat.push.enabled"
    static let unregisterPendingKey = "com.cobbai.chat.push.unregister-pending"

    init(authorization: PushAuthorization, defaults: UserDefaults, environment: ApsEnvironment.Reading) {
        self.authorization = authorization
        self.defaults = defaults
        self.environment = environment
    }

    var enabled: Bool {
        defaults.object(forKey: Self.enabledKey) as? Bool ?? true
    }

    var status: CobbaiPushStatus {
        PushRules.status(
            authorization: authorizationStatus,
            enabled: enabled,
            pushEntitled: environment.pushEntitled,
            registrationFailed: registrationFailed
        )
    }

    var tokenToRegister: PushToken? { enabled ? deviceToken : nil }

    var pendingUnregister: PushToken? {
        enabled || !defaults.bool(forKey: Self.unregisterPendingKey) ? nil : deviceToken
    }

    func refreshAuthorization() async {
        authorizationStatus = await authorization.currentStatus()
        reportStatusIfChanged()
    }

    func observeAppActivation() {
        guard activationObserver == nil else { return }

        activationObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                Task { await self.refreshAuthorization() }
            }
        }
    }

    func registerIfAuthorized() async {
        await refreshAuthorization()
        guard Self.isAuthorized(authorizationStatus) else { return }
        authorization.registerForRemoteNotifications()
    }

    func registerIfStillNeeded() async {
        guard deviceToken == nil || registrationFailed else {
            await refreshAuthorization()
            return
        }
        await registerIfAuthorized()
    }

    func requestPermission() async -> CobbaiPushStatus {
        setEnabled(true)
        authorizationStatus = await authorization.request()
        if Self.isAuthorized(authorizationStatus) {
            authorization.registerForRemoteNotifications()
        }
        reportStatusIfChanged()
        return status
    }

    func setEnabled(_ newValue: Bool) {
        guard newValue != enabled else { return }
        defaults.set(newValue, forKey: Self.enabledKey)
        defaults.set(!newValue, forKey: Self.unregisterPendingKey)

        log(newValue ? "enabled" : "stopped")
        chatProvider()?.pushTokenDidChange()
        reportStatusIfChanged()
    }

    private func reportStatusIfChanged() {
        let current = status
        guard current != reportedStatus else { return }
        reportedStatus = current
        statusDidChange(current)
    }

    private static func isAuthorized(_ status: UNAuthorizationStatus) -> Bool {
        switch status {
        case .denied, .notDetermined: return false
        default: return true
        }
    }

    func didRegister(deviceToken data: Data) {
        guard let token = PushToken(deviceToken: data, environment: environment.environment) else { return }

        registrationFailed = false
        if token != deviceToken {
            deviceToken = token
            log("token \(token.redacted) (\(token.environment.rawValue))")
            chatProvider()?.pushTokenDidChange()
        }
        reportStatusIfChanged()
    }

    func setManualDeviceToken(_ data: Data) async {
        didRegister(deviceToken: data)
        await refreshAuthorization()
    }

    func didFailToRegister(_ error: Error) {
        registrationFailed = true
        log("APNs registration failed: \(error.localizedDescription)")
        reportStatusIfChanged()
    }

    func pendingUnregisterSent(_ token: PushToken) {
        if pendingUnregister == token { defaults.removeObject(forKey: Self.unregisterPendingKey) }
    }

    func willPresent(userInfo: [AnyHashable: Any], title: String?, body: String?, appActive: Bool) -> UNNotificationPresentationOptions? {
        guard let push = CobbaiPushData(userInfo: userInfo) else { return nil }

        let chat = chatProvider()
        let mounted = chat?.pushMountedState(appActive: appActive)
        let decision = PushRules.foreground(push, title: title, body: body, mounted: mounted)

        switch decision {
        case .nothing:
            log("foreground: dropped (chat connected)")
        case .banner(let banner):
            log("foreground: in-app banner")
            chat?.showPushBanner(banner)
        case .system:
            log("foreground: system notification")
        }

        return PushRules.presentationOptions(for: decision)
    }

    @discardableResult
    func handleTap(userInfo: [AnyHashable: Any]) -> Bool {
        guard let push = CobbaiPushData(userInfo: userInfo) else { return false }

        let chat = chatProvider()
        if let chat, chat.pushChatId != push.chatId { return false }
        guard handledTaps.insert(push) else { return true }

        log("tap: conversation \(push.conversationId)")
        if let chat {
            pendingOpen = nil
            chat.openConversationFromPush(push.conversationId)
        } else {
            pendingOpen = (push.chatId, push.conversationId)
        }
        return true
    }

    func chatDidStart(_ chat: PushChat) {
        guard let pendingOpen else { return }
        self.pendingOpen = nil
        guard pendingOpen.chatId == chat.pushChatId else {
            log("tap: dropped, for another chat")
            return
        }
        chat.openConversationFromPush(pendingOpen.conversationId)
    }
}

extension PushCenter: ChatPushTokens {
    func tokenRegistered(_ registration: PushRegistration) {
        registrationDidArrive(registration)
    }
}

@MainActor
final class SystemPushAuthorization: PushAuthorization {
    func currentStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    func request() async -> UNAuthorizationStatus {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        return await currentStatus()
    }

    func registerForRemoteNotifications() {
        UIApplication.shared.registerForRemoteNotifications()
    }
}
