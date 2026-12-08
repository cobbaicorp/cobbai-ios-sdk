import CobbaiChatHooks
import UIKit
import UserNotifications

@MainActor
final class PushRelay: NSObject {
    static let shared = PushRelay(center: PushCenter.shared)

    static let autoInstallKey = "CobbaiPushAutoInstall"

    private let center: PushCenter
    private(set) weak var chainedDelegate: UNUserNotificationCenterDelegate?
    private var installed = false
    var wasInstalled: Bool { installed }
    private var activationObserver: NSObjectProtocol?
    private var warnedNotInPlace = false
    private let forwarding = ForwardingGuard()

    init(center: PushCenter) {
        self.center = center
    }

    static var autoInstallEnabled: Bool {
        guard let value = Bundle.main.object(forInfoDictionaryKey: autoInstallKey) else { return true }
        return (value as? Bool) ?? ((value as? String).map { !["no", "false", "0"].contains($0.lowercased()) } ?? true)
    }

    func install() {
        let notificationCenter = UNUserNotificationCenter.current()
        if !isInPlace {
            let previous = notificationCenter.delegate
            if previous !== self { chainedDelegate = previous }
            notificationCenter.delegate = self
            installed = true
            warnedNotInPlace = false
            center.log("relay installed" + (chainedDelegate.map { ", chained to \(type(of: $0))" } ?? ""))
        }

        hookApplicationDelegate()
        observeActivation()
        Task { await center.registerIfAuthorized() }
    }

    var isInPlace: Bool { UNUserNotificationCenter.current().delegate === self }

    private func hookApplicationDelegate() {
        guard let appDelegate = UIApplication.shared.delegate else { return }

        CobbaiHookAppDelegate(
            appDelegate,
            { token in
                let data = token
                Self.onMain { PushCenter.shared.didRegister(deviceToken: data) }
            },
            { error in
                let failure = UncheckedBox(error)
                Self.onMain { PushCenter.shared.didFailToRegister(failure.value) }
            }
        )
    }

    private func observeActivation() {
        guard activationObserver == nil else { return }

        activationObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                let relay = PushRelay.shared
                Task { await relay.center.registerIfStillNeeded() }
                relay.warnIfReplaced()
            }
        }
    }

    private func warnIfReplaced() {
        guard installed, !isInPlace, !warnedNotInPlace else { return }
        warnedNotInPlace = true
        #if DEBUG
        let other = UNUserNotificationCenter.current().delegate.map { "\(type(of: $0))" } ?? "nil"
        print("[cobbai][push] \(other) became the UNUserNotificationCenter delegate after Cobbai. If it does not pass the notifications it does not handle on to the previous delegate, Cobbai pushes are no longer handled: call Cobbai.reinstallPushRelay() after it has started. If it does, nothing to do.")
        #endif
    }

    nonisolated static func onMain(_ body: @escaping @MainActor @Sendable () -> Void) {
        if Thread.isMainThread {
            MainActor.assumeIsolated(body)
        } else {
            DispatchQueue.main.async { MainActor.assumeIsolated(body) }
        }
    }

    private var appActive: Bool { UIApplication.shared.applicationState == .active }
}

extension PushRelay: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping @Sendable (UNNotificationPresentationOptions) -> Void
    ) {
        let centerBox = UncheckedBox(center)
        let notificationBox = UncheckedBox(notification)
        Self.onMain { [self] in
            let center = centerBox.value
            let notification = notificationBox.value
            let content = notification.request.content

            if let options = self.center.willPresent(
                userInfo: content.userInfo,
                title: content.title,
                body: content.body,
                appActive: self.appActive
            ) {
                completionHandler(options)
                return
            }

            var forwarded = false
            if let chained = self.chainedDelegate,
               chained.responds(to: #selector(UNUserNotificationCenterDelegate.userNotificationCenter(_:willPresent:withCompletionHandler:))) {
                forwarded = self.forwarding.run("willPresent:" + notification.request.identifier) {
                    chained.userNotificationCenter?(center, willPresent: notification, withCompletionHandler: completionHandler)
                }
            }
            if !forwarded {
                completionHandler([])
            }
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping @Sendable () -> Void
    ) {
        let centerBox = UncheckedBox(center)
        let responseBox = UncheckedBox(response)
        Self.onMain { [self] in
            let center = centerBox.value
            let response = responseBox.value
            let userInfo = response.notification.request.content.userInfo

            if CobbaiPushData(userInfo: userInfo) != nil {
                if response.actionIdentifier == UNNotificationDefaultActionIdentifier {
                    self.center.handleTap(userInfo: userInfo)
                }
                completionHandler()
                return
            }

            var forwarded = false
            if let chained = self.chainedDelegate,
               chained.responds(to: #selector(UNUserNotificationCenterDelegate.userNotificationCenter(_:didReceive:withCompletionHandler:))) {
                forwarded = self.forwarding.run("didReceive:" + response.notification.request.identifier) {
                    chained.userNotificationCenter?(center, didReceive: response, withCompletionHandler: completionHandler)
                }
            }
            if !forwarded {
                completionHandler()
            }
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, openSettingsFor notification: UNNotification?) {
        let centerBox = UncheckedBox(center)
        let notificationBox = UncheckedBox(notification)
        Self.onMain { [self] in
            let center = centerBox.value
            let notification = notificationBox.value
            if let chained = self.chainedDelegate,
               chained.responds(to: #selector(UNUserNotificationCenterDelegate.userNotificationCenter(_:openSettingsFor:))) {
                _ = self.forwarding.run("openSettings") {
                    chained.userNotificationCenter?(center, openSettingsFor: notification)
                }
            }
        }
    }
}

@objc(CobbaiPushAutoInstaller)
final class PushAutoInstaller: NSObject {
    @objc static func installAtLaunch() {
        MainActor.assumeIsolated {
            guard PushRelay.autoInstallEnabled else {
                PushCenter.shared.log("auto install off (CobbaiPushAutoInstall = NO)")
                return
            }
            PushCenter.shared.log("launch install")
            PushRelay.shared.install()
        }
    }
}

final class ForwardingGuard {
    private var running: Set<String> = []

    func run(_ key: String, _ body: () -> Void) -> Bool {
        guard running.insert(key).inserted else { return false }
        defer { running.remove(key) }
        body()
        return true
    }
}

struct UncheckedBox<Value>: @unchecked Sendable {
    let value: Value
    init(_ value: Value) { self.value = value }
}
