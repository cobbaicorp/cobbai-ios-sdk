import CoreGraphics
import Foundation

@MainActor
protocol ChatSurface: AnyObject {
    var hasWebView: Bool { get }
    var currentWebSafeArea: WebSafeArea { get }
    func createWebView(html: String, baseURL: URL)
    func removeWebView()
    func evaluate(_ script: String)
    func render(_ state: ChatRenderState)
}

struct ChatRenderState: Equatable {
    struct Launcher: Equatable {
        var appearance: LauncherAppearance
        var shown: Bool
        var unreadTotal: Int?
        var bottomOffset: CGFloat
    }

    var visible: Bool
    var placeholder: PlaceholderMode?
    var launcher: Launcher?
    var banner: InAppBanner?
    var copy: ChatCopy
}

@MainActor
protocol ChatPushTokens: AnyObject {
    var tokenToRegister: PushToken? { get }
    var pendingUnregister: PushToken? { get }
    func pendingUnregisterSent(_ token: PushToken)
    func tokenRegistered(_ registration: PushRegistration)
}

@MainActor
protocol ChatScheduler {
    func schedule(after delay: TimeInterval, _ action: @escaping @MainActor @Sendable () -> Void) -> ScheduledWork
}

final class ScheduledWork: Sendable {
    private let onCancel: @Sendable () -> Void

    init(onCancel: @escaping @Sendable () -> Void) {
        self.onCancel = onCancel
    }

    func cancel() { onCancel() }
}

@MainActor
final class MainChatScheduler: ChatScheduler {
    func schedule(after delay: TimeInterval, _ action: @escaping @MainActor @Sendable () -> Void) -> ScheduledWork {
        let task = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(max(0, delay) * 1_000_000_000))
            guard !Task.isCancelled else { return }
            action()
        }
        return ScheduledWork { task.cancel() }
    }
}

@MainActor
final class ChatSession {
    private(set) var configuration: CobbaiConfiguration
    let options: CobbaiOptions
    weak var delegate: CobbaiDelegate?
    weak var pushTokens: ChatPushTokens?
    private weak var surface: ChatSurface?

    private let scheduler: ChatScheduler
    private let now: () -> Date

    private(set) var visible = false
    private(set) var presented = false
    private(set) var ready = false
    private(set) var failed = false

    private var processGoneOccurrences: [Date] = []
    private var readyTimeout: ScheduledWork?
    private var launcherFallback: ScheduledWork?
    private(set) var launcherAppearance: LauncherAppearance?
    private(set) var unreadTotal: Int?
    private var lastReportedUnread: Int?
    private var bannerQueue = InAppBannerQueue()
    private(set) var pendingOpenConversationId: Int?
    private var lastSentSafeArea: WebSafeArea?

    var launcherVisible = true {
        didSet { if launcherVisible != oldValue { render() } }
    }

    var launcherBottomOffset: CGFloat = 0 {
        didSet { if launcherBottomOffset != oldValue { render() } }
    }

    init(
        configuration: CobbaiConfiguration,
        options: CobbaiOptions,
        scheduler: ChatScheduler? = nil,
        now: @escaping () -> Date = Date.init
    ) {
        self.configuration = configuration
        self.options = options
        self.scheduler = scheduler ?? MainChatScheduler()
        self.now = now
    }

    func attach(_ surface: ChatSurface) {
        self.surface = surface

        if options.prewarm || visible {
            if !surface.hasWebView { mountWebView() }
        }

        waitForLauncherColours(pageLoaded: options.prewarm)

        scheduleReadyTimeoutIfNeeded()
        render()
    }

    private func waitForLauncherColours(pageLoaded: Bool) {
        guard launcherAppearance == nil else { return }

        if pageLoaded {
            launcherFallback = scheduler.schedule(after: ChatTiming.launcherFallbackDelay) { [weak self] in
                guard let self, self.launcherAppearance == nil else { return }
                self.launcherAppearance = .fallback
                self.render()
            }
        } else {
            launcherAppearance = .fallback
        }
    }

    func detach() {
        readyTimeout?.cancel()
        launcherFallback?.cancel()
        surface?.removeWebView()
        surface = nil
    }

    func open() {
        guard !visible else { return }

        visible = true
        presented = true
        bannerQueue.dismiss()

        if let surface {
            if !surface.hasWebView {
                mountWebView()
            } else if failed && !ready {
                mountWebView()
            }
        }

        sendVisibility()
        scheduleReadyTimeoutIfNeeded()
        render()
        flushPendingOpen()
    }

    func close(byUser: Bool) {
        guard visible else { return }

        pendingOpenConversationId = nil
        visible = false
        readyTimeout?.cancel()
        sendVisibility()
        render()

        if byUser {
            delegate?.cobbaiDidClose()
        }
    }

    func surfaceDidFinishDismiss() {
        guard !visible else { return }

        presented = false

        if !options.prewarm {
            surface?.removeWebView()
            ready = false
            failed = false
            unreadTotal = nil
            lastSentSafeArea = nil
        }

        render()
    }

    func update(_ newConfiguration: CobbaiConfiguration) {
        guard newConfiguration != configuration else { return }

        let chatChanged = newConfiguration.chatId != configuration.chatId
            || HostDocument.normalizedBaseURL(newConfiguration.baseURL) != HostDocument.normalizedBaseURL(configuration.baseURL)
        configuration = newConfiguration

        if chatChanged {
            pendingOpenConversationId = nil
            bannerQueue.dismiss()
            launcherFallback?.cancel()
            launcherAppearance = nil
        }

        unreadTotal = nil
        lastReportedUnread = nil

        ready = false
        failed = false
        readyTimeout?.cancel()

        if surface?.hasWebView == true {
            mountWebView()
        }
        if surface != nil {
            waitForLauncherColours(pageLoaded: surface?.hasWebView == true)
        }

        scheduleReadyTimeoutIfNeeded()
        render()
    }

    func retry() {
        mountWebView()
        render()
    }

    func bannerTapped(_ banner: InAppBanner) {
        bannerQueue.dismiss()
        guard banner.chatId == configuration.chatId else {
            render()
            return
        }

        pendingOpenConversationId = banner.conversationId
        render()
        flushPendingOpen()
    }

    func bannerDidAutoHide(key: String) {
        bannerQueue.dismiss(key: key)
        render()
    }

    func handle(_ message: BridgeMessage) {
        switch message.type {
        case .ready:
            readyTimeout?.cancel()
            failed = false
            ready = true
            delegate?.cobbaiDidBecomeReady()
            sendVisibility()
            sendSafeArea(force: true)
            sendPushTokens()
            flushPendingOpen()
            render()

        case .close:
            close(byUser: true)

        case .error:
            let code = (message.payload["code"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "chat_error"
            let text = (message.payload["message"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                ?? "Chat failed to initialize"
            if !ready {
                failed = true
                readyTimeout?.cancel()
            }
            delegate?.cobbaiDidFail(CobbaiError(code: code, message: text))
            render()

        case .newMessage:
            guard let event = BridgeValidators.newMessage(message.payload) else { return }

            delegate?.cobbaiDidReceive(CobbaiNewMessage(
                conversationId: event.conversationId,
                messageId: event.messageId,
                speaker: event.speaker,
                senderName: event.senderName,
                preview: event.preview,
                chatVisible: visible
            ))

            if let preview = event.preview {
                let banner = InAppBanner(
                    chatId: configuration.chatId,
                    conversationId: event.conversationId,
                    messageId: event.messageId,
                    senderName: event.senderName,
                    preview: preview
                )
                if bannerQueue.offer(banner, enabled: options.inAppBanner, chatOnScreen: visible || presented) {
                    render()
                }
            }

        case .unread:
            guard let total = BridgeValidators.unread(message.payload) else { return }
            unreadTotal = total
            if lastReportedUnread != total {
                lastReportedUnread = total
                delegate?.cobbaiUnreadCountDidChange(total)
            }
            render()

        case .launcher:
            guard let appearance = BridgeValidators.launcher(message.payload) else { return }
            launcherFallback?.cancel()
            launcherAppearance = appearance
            render()

        case .pushTokenRegistered:
            guard let registration = BridgeValidators.pushTokenRegistered(message.payload) else { return }
            pushTokens?.tokenRegistered(PushRegistration(
                baseURL: HostDocument.normalizedBaseURL(configuration.baseURL),
                chatId: configuration.chatId,
                token: registration.token,
                provider: registration.provider,
                secret: registration.unregisterSecret
            ))
        }
    }

    func webContentProcessDidTerminate() {
        let decision = ChatRules.processGoneDecision(previous: processGoneOccurrences, now: now())
        processGoneOccurrences = decision.occurrences

        let hint = decision.remount
            ? "Attempting automatic remount."
            : "Automatic remount disabled after repeated failures."
        delegate?.cobbaiDidFail(CobbaiError(
            code: "webview_process_gone",
            message: "WebView content process was terminated (platform=ios). \(hint)"
        ))

        if decision.remount {
            mountWebView()
        } else {
            ready = false
            failed = true
            readyTimeout?.cancel()
        }

        render()
    }

    func webSafeAreaDidChange() {
        sendSafeArea(force: false)
    }

    private func mountWebView() {
        guard let surface else { return }

        ready = false
        failed = false
        let safeArea = surface.currentWebSafeArea
        lastSentSafeArea = safeArea
        surface.createWebView(
            html: HostDocument.html(for: configuration, safeArea: safeArea),
            baseURL: HostDocument.loadBaseURL(for: configuration)
        )
        scheduleReadyTimeoutIfNeeded()
    }

    private func scheduleReadyTimeoutIfNeeded() {
        readyTimeout?.cancel()
        readyTimeout = nil
        guard visible, !ready, !failed, surface?.hasWebView == true else { return }

        readyTimeout = scheduler.schedule(after: ChatTiming.readyTimeout) { [weak self] in
            guard let self, self.visible, !self.ready, !self.failed else { return }
            self.failed = true
            self.delegate?.cobbaiDidFail(CobbaiError(code: "ready_timeout", message: "Chat did not become ready in time"))
            self.render()
        }
    }

    private func sendVisibility() {
        guard ready, let surface, surface.hasWebView else { return }
        surface.evaluate(NativeToWebScript.visibility(visible))
    }

    private func sendSafeArea(force: Bool) {
        guard ready, let surface, surface.hasWebView else { return }

        let insets = surface.currentWebSafeArea
        guard force || insets != lastSentSafeArea else { return }
        lastSentSafeArea = insets
        surface.evaluate(NativeToWebScript.safeArea(insets))
    }

    private func sendPushTokens() {
        guard ready, let surface, surface.hasWebView, let pushTokens else { return }

        if let token = pushTokens.pendingUnregister {
            surface.evaluate(NativeToWebScript.pushToken(.unregister, token))
            pushTokens.pendingUnregisterSent(token)
        }
        if let token = pushTokens.tokenToRegister {
            surface.evaluate(NativeToWebScript.pushToken(.register, token))
        }
    }

    private func flushPendingOpen() {
        guard let conversationId = pendingOpenConversationId else { return }

        guard visible else {
            open()
            return
        }

        guard ready, let surface, surface.hasWebView else { return }
        surface.evaluate(NativeToWebScript.openConversation(conversationId))
        pendingOpenConversationId = nil
    }

    private func render() {
        guard let surface else { return }

        let launcher = launcherAppearance.map {
            ChatRenderState.Launcher(
                appearance: $0,
                shown: ChatRules.shouldShowLauncher(
                    launcherVisible: launcherVisible,
                    visible: visible,
                    presented: presented,
                    appearance: $0
                ),
                unreadTotal: unreadTotal,
                bottomOffset: launcherBottomOffset
            )
        }

        surface.render(ChatRenderState(
            visible: visible,
            placeholder: ChatRules.placeholder(visible: visible, ready: ready, failed: failed),
            launcher: launcher,
            banner: bannerQueue.active,
            copy: ChatCopy.forLocale(configuration.locale)
        ))
    }
}

extension ChatSession: PushChat {
    var pushChatId: String { configuration.chatId }

    func pushMountedState(appActive: Bool) -> PushRules.MountedChat? {
        guard let surface else { return nil }
        return PushRules.MountedChat(
            chatId: configuration.chatId,
            connected: ready && !failed && surface.hasWebView && appActive,
            bannerEnabled: options.inAppBanner
        )
    }

    func pushTokenDidChange() {
        sendPushTokens()
    }

    func showPushBanner(_ banner: InAppBanner) {
        if bannerQueue.offer(banner, enabled: options.inAppBanner, chatOnScreen: visible || presented) {
            render()
        }
    }

    func openConversationFromPush(_ conversationId: Int) {
        bannerQueue.dismiss()
        pendingOpenConversationId = conversationId
        render()
        flushPendingOpen()
    }
}
