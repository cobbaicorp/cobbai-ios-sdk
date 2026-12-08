import UIKit
import UserNotifications

/// The SDK's entry point. Call `start(_:options:)` once, at start-up.
///
/// ```swift
/// Cobbai.delegate = self
/// Cobbai.start(CobbaiConfiguration(baseURL: url, chatId: "…", userId: user.id, locale: "en"))
/// ```
@MainActor
public enum Cobbai {
    private static var runtime: CobbaiRuntime { .shared }

    /// The version of this SDK, e.g. for your logs or a support request.
    public nonisolated static let sdkVersion = SDKVersion.current

    /// Receives the chat's events. Held weakly.
    public static var delegate: CobbaiDelegate? {
        get { runtime.delegate }
        set { runtime.delegate = newValue }
    }

    /// Whether the SDK's launcher button shows (while the chat is closed). Set it per screen, or
    /// use the SwiftUI modifier `.cobbaiLauncher(visible:bottomOffset:)`.
    public static var launcherVisible: Bool {
        get { runtime.launcherVisible }
        set { runtime.launcherVisible = newValue }
    }

    /// How far above the bottom safe-area edge the launcher sits, in points — e.g. the height of
    /// your tab bar without its safe-area part (49 for a standard `UITabBar`). The launcher keeps
    /// another 16 pt from that edge and from the right one.
    public static var launcherBottomOffset: CGFloat {
        get { runtime.launcherBottomOffset }
        set { runtime.launcherBottomOffset = max(0, newValue) }
    }

    /// The configuration of the running chat, `nil` before `start` and after `stop`.
    public static var configuration: CobbaiConfiguration? { runtime.session?.configuration }

    /// The options of the running chat, `nil` before `start` and after `stop`.
    public static var options: CobbaiOptions? { runtime.session?.options }

    /// Mounts the chat over the app's active window scene (as soon as one is active). With
    /// `prewarm` the chat loads now, so it opens instantly and the unread badge stays live.
    /// Calling it again replaces the previous chat.
    public static func start(_ configuration: CobbaiConfiguration, options: CobbaiOptions = CobbaiOptions()) {
        runtime.start(configuration, options: options)
    }

    /// Changes what the chat loads (login, logout, locale): when a value changed, the chat loads a
    /// new page for it. No effect before `start`.
    public static func update(_ configuration: CobbaiConfiguration) {
        // After logout(), registers are unregistered at once until the app gives the next user.
        PushLogout.shared.resume()
        runtime.session?.update(configuration)
    }

    /// Removes the chat, its launcher and its window.
    public static func stop() {
        runtime.stop()
    }

    /// Opens the chat — from your own button when `launcherVisible` is false, for instance.
    public static func open() {
        runtime.open()
    }

    /// Closes the chat from your code (logout, deep link). `cobbaiDidClose()` is not called: it
    /// reports closes made by the user.
    public static func close() {
        runtime.close()
    }

    /// True from `open()` (or a launcher tap) until the chat is closed.
    public static var isOpen: Bool { runtime.session?.visible ?? false }

    // MARK: Push

    /// Whether Cobbai pushes reach this device. Changes are reported through
    /// `CobbaiDelegate.cobbaiPushStatusDidChange(_:)`.
    public static var pushStatus: CobbaiPushStatus { PushCenter.shared.status }

    /// Asks the user for notification permission through the system prompt (alert and sound; the
    /// SDK never sets the icon badge). The system shows the prompt once; later calls return the
    /// answer. Also turns Cobbai pushes back on after `setPushEnabled(false)`. The SDK never calls
    /// it on its own.
    @discardableResult
    public static func requestPushPermission() async -> CobbaiPushStatus {
        await PushCenter.shared.requestPermission()
    }

    /// Turns Cobbai pushes off (`false`) or on again for this device while the user stays logged
    /// in, e.g. an app's "chat notifications" switch. Kept across launches. The system permission
    /// and the app's other notifications are not affected.
    public static func setPushEnabled(_ enabled: Bool) {
        PushCenter.shared.setEnabled(enabled)
    }

    /// Call it when your user logs out: unregisters this device from Cobbai pushes, without the chat
    /// being loaded. Returns once the server answered, or the request was kept to be sent again
    /// later (no network, no answer within 15 s). Then give the chat the next user's configuration
    /// with `update(_:)`: the device registers again for whoever the chat user is then.
    public static func logout() async {
        await PushLogout.shared.logout()
    }

    /// Puts the push relay back after another library took the notification-centre delegate without
    /// chaining (a warning says so in debug builds), or installs it when your `Info.plist` sets
    /// `CobbaiPushAutoInstall` to `NO`. Returns whether the relay is in place.
    @discardableResult
    public static func reinstallPushRelay() -> Bool {
        PushRelay.shared.install()
        return PushRelay.shared.isInPlace
    }

    // MARK: Push, manual mode

    /// Manual mode (`CobbaiPushAutoInstall` = `NO`, your own notification code): give the SDK the
    /// APNs device token from `application(_:didRegisterForRemoteNotificationsWithDeviceToken:)`.
    public static func setPushDeviceToken(_ deviceToken: Data) {
        Task { await PushCenter.shared.setManualDeviceToken(deviceToken) }
    }

    /// Manual mode: call it from `userNotificationCenter(_:willPresent:withCompletionHandler:)`.
    /// For a Cobbai push it returns the options to pass to the completion handler (the SDK may show
    /// its in-app banner instead); `nil` for any other notification, which is yours.
    public static func presentationOptions(for notification: UNNotification) -> UNNotificationPresentationOptions? {
        let content = notification.request.content
        return PushCenter.shared.willPresent(
            userInfo: content.userInfo,
            title: content.title,
            body: content.body,
            appActive: UIApplication.shared.applicationState == .active
        )
    }

    /// Manual mode: call it from `userNotificationCenter(_:didReceive:withCompletionHandler:)`,
    /// including for the tap that launched the app. `true` when it was a Cobbai push: the SDK opens
    /// its conversation.
    @discardableResult
    public static func handlePushResponse(_ response: UNNotificationResponse) -> Bool {
        let userInfo = response.notification.request.content.userInfo
        guard isCobbaiPush(userInfo) else { return false }
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier {
            PushCenter.shared.handleTap(userInfo: userInfo)
        }
        return true
    }

    /// True for a Cobbai push. Return early on it in your own notification delegate methods: the
    /// SDK handles it.
    public nonisolated static func isCobbaiPush(_ userInfo: [AnyHashable: Any]) -> Bool {
        CobbaiPushData(userInfo: userInfo) != nil
    }
}
