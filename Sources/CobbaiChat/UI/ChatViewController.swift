import UIKit
import WebKit

@MainActor
final class ChatViewController: UIViewController, ChatSurface {
    private let session: ChatSession
    private let openURL: (URL) -> Void

    private let backdrop = UIView()
    private let sheet = UIView()
    private let placeholder = PlaceholderView()
    private let launcher = LauncherButton()
    private let banner = InAppBannerView()

    private var webView: WKWebView?
    private var coordinator: WebViewCoordinator?
    private var state: ChatRenderState?

    private var sheetOnScreen = false
    private var sheetAnimator: UIViewPropertyAnimator?
    private var keyboardOverlap: CGFloat = 0
    private var renderingAfterDismiss = false
    private weak var previousKeyWindow: UIWindow?
    private var accessibilityHiddenWindows: [UIWindow] = []
    private var appPresentsModal = false
    private var modalWatch: Timer?

    init(session: ChatSession, openURL: @escaping (URL) -> Void = { UIApplication.shared.open($0) }) {
        self.session = session
        self.openURL = openURL
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        backdrop.backgroundColor = UIColor.black.withAlphaComponent(0.4)
        backdrop.alpha = 0
        backdrop.isHidden = true
        backdrop.accessibilityElementsHidden = true

        sheet.backgroundColor = .clear
        sheet.accessibilityIdentifier = "cobbai-chat-sheet"

        placeholder.isHidden = true
        placeholder.onClose = { [weak self] in self?.session.close(byUser: true) }
        placeholder.onRetry = { [weak self] in self?.session.retry() }

        launcher.addTarget(self, action: #selector(launcherTapped), for: .touchUpInside)
        banner.onTap = { [weak self] in self?.session.bannerTapped($0) }
        banner.onAutoHide = { [weak self] in self?.session.bannerDidAutoHide(key: $0) }

        view.addSubview(banner)
        view.addSubview(launcher)
        view.addSubview(backdrop)
        view.addSubview(sheet)
        sheet.addSubview(placeholder)

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(keyboardWillChangeFrame(_:)),
                           name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        center.addObserver(self, selector: #selector(keyboardWillChangeFrame(_:)),
                           name: UIResponder.keyboardWillHideNotification, object: nil)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        layoutContent()
        session.webSafeAreaDidChange()
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        view.setNeedsLayout()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.horizontalSizeClass != traitCollection.horizontalSizeClass {
            view.setNeedsLayout()
        }
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        guard let app = appTopViewController else { return .default }
        let style = app.preferredStatusBarStyle
        guard style == .default else { return style }
        let dark = (app.viewIfLoaded?.window?.traitCollection ?? app.traitCollection).userInterfaceStyle == .dark
        return dark ? .lightContent : .darkContent
    }

    override var prefersStatusBarHidden: Bool {
        appTopViewController?.prefersStatusBarHidden ?? false
    }

    override var prefersHomeIndicatorAutoHidden: Bool {
        appTopViewController(child: \.childForHomeIndicatorAutoHidden)?.prefersHomeIndicatorAutoHidden ?? false
    }

    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge {
        appTopViewController(child: \.childForScreenEdgesDeferringSystemGestures)?.preferredScreenEdgesDeferringSystemGestures ?? []
    }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        appTopViewController(child: nil)?.supportedInterfaceOrientations ?? super.supportedInterfaceOrientations
    }

    private var appTopViewController: UIViewController? {
        appTopViewController(child: \.childForStatusBarStyle)
    }

    private func appTopViewController(child: KeyPath<UIViewController, UIViewController?>?) -> UIViewController? {
        let appWindows = view.window?.windowScene?.windows.filter {
            $0 !== view.window && !$0.isHidden && $0.windowLevel == .normal
        } ?? []
        var top = (appWindows.first(where: \.isKeyWindow) ?? appWindows.first)?.rootViewController
        while true {
            if let presented = top?.presentedViewController, !presented.isBeingDismissed {
                top = presented
            } else if let child, let next = top?[keyPath: child] {
                top = next
            } else {
                break
            }
        }
        return top
    }

    private struct RelayedAppearance: Equatable {
        var statusBarStyle: UIStatusBarStyle
        var statusBarHidden: Bool
        var homeIndicatorHidden: Bool
        var deferredEdges: UIRectEdge.RawValue
        var orientations: UIInterfaceOrientationMask.RawValue
    }

    private var relayedAppearance: RelayedAppearance?

    private func refreshRelayedAppearance() {
        let current = RelayedAppearance(
            statusBarStyle: preferredStatusBarStyle,
            statusBarHidden: prefersStatusBarHidden,
            homeIndicatorHidden: prefersHomeIndicatorAutoHidden,
            deferredEdges: preferredScreenEdgesDeferringSystemGestures.rawValue,
            orientations: supportedInterfaceOrientations.rawValue
        )
        guard current != relayedAppearance else { return }
        let previous = relayedAppearance
        relayedAppearance = current
        guard let previous else { return }

        if previous.statusBarStyle != current.statusBarStyle || previous.statusBarHidden != current.statusBarHidden {
            setNeedsStatusBarAppearanceUpdate()
        }
        if previous.homeIndicatorHidden != current.homeIndicatorHidden {
            setNeedsUpdateOfHomeIndicatorAutoHidden()
        }
        if previous.deferredEdges != current.deferredEdges {
            setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
        }
        if previous.orientations != current.orientations, #available(iOS 16.0, *) {
            setNeedsUpdateOfSupportedInterfaceOrientations()
        }
    }

    var hasWebView: Bool { webView != nil }

    var currentWebSafeArea: WebSafeArea {
        loadViewIfNeeded()
        let frame = sheetFrame()
        return SheetGeometry.webSafeArea(
            bounds: view.bounds,
            systemInsets: systemInsets,
            sheetFrame: frame,
            keyboardApplied: keyboardOverlap > 0
        )
    }

    func createWebView(html: String, baseURL: URL) {
        loadViewIfNeeded()
        removeWebView()

        let coordinator = WebViewCoordinator(baseURL: baseURL, session: session, openURL: openURL)
        let webView = ChatWebViewFactory.make(coordinator: coordinator)
        coordinator.webView = webView
        webView.accessibilityIdentifier = "cobbai-chat-webview"
        webView.frame = sheet.bounds
        sheet.insertSubview(webView, belowSubview: placeholder)

        self.coordinator = coordinator
        self.webView = webView
        webView.loadHTMLString(html, baseURL: baseURL)
    }

    func removeWebView() {
        guard let webView else { return }
        coordinator?.session = nil
        ChatWebViewFactory.dismantle(webView)
        self.webView = nil
        coordinator = nil
    }

    func evaluate(_ script: String) {
        webView?.evaluateJavaScript(script, completionHandler: nil)
    }

    func render(_ next: ChatRenderState) {
        loadViewIfNeeded()
        let previous = state
        state = next

        if next.visible && previous?.visible != true {
            presentSheet()
        } else if !next.visible && previous?.visible == true {
            dismissSheet()
        }

        applyPlaceholder(next.placeholder, copy: next.copy, visible: next.visible)

        applyLauncher()

        banner.apply(next.banner, appearance: next.launcher?.appearance ?? .fallback, copy: next.copy)

        if previous?.launcher?.bottomOffset != next.launcher?.bottomOffset || previous?.banner != next.banner {
            view.setNeedsLayout()
        }
    }

    private func applyLauncher() {
        guard var launcherState = state?.launcher, let copy = state?.copy else {
            launcher.isHidden = true
            updateModalWatch(launcherWanted: false)
            return
        }

        updateModalWatch(launcherWanted: launcherState.shown)
        launcherState.shown = launcherState.shown && !appPresentsModal
        launcher.isHidden = false
        launcher.apply(launcherState, copy: copy, afterDismiss: renderingAfterDismiss)
    }

    private func updateModalWatch(launcherWanted: Bool) {
        guard launcherWanted else {
            modalWatch?.invalidate()
            modalWatch = nil
            appPresentsModal = false
            return
        }

        appPresentsModal = Self.appPresentsModal(besides: view.window)
        guard modalWatch == nil else { return }

        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.refreshRelayedAppearance()
                let presenting = Self.appPresentsModal(besides: self.view.window)
                if presenting != self.appPresentsModal {
                    self.appPresentsModal = presenting
                    self.applyLauncher()
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        modalWatch = timer
    }

    private static func appPresentsModal(besides overlay: UIWindow?) -> Bool {
        let appWindows = overlay?.windowScene?.windows.filter {
            $0 !== overlay && !$0.isHidden && $0.windowLevel == .normal
        } ?? []
        return appWindows.contains { window in
            guard let presented = window.rootViewController?.presentedViewController else { return false }
            return !presented.isBeingDismissed
        }
    }

    private var systemInsets: SheetGeometry.Insets {
        let insets = view.safeAreaInsets
        return SheetGeometry.Insets(top: insets.top, left: insets.left, bottom: insets.bottom, right: insets.right)
    }

    private func sheetFrame() -> CGRect {
        SheetGeometry.sheetFrame(
            bounds: view.bounds,
            systemInsets: systemInsets,
            keyboardOverlap: keyboardOverlap,
            regularWidth: traitCollection.horizontalSizeClass == .regular
        )
    }

    private var offscreenTransform: CGAffineTransform {
        CGAffineTransform(translationX: 0, y: view.bounds.height - sheetFrame().minY + 1)
    }

    private func layoutContent() {
        backdrop.frame = view.bounds

        let frame = sheetFrame()
        sheet.bounds = CGRect(origin: .zero, size: frame.size)
        sheet.center = CGPoint(x: frame.midX, y: frame.midY)
        webView?.frame = sheet.bounds
        placeholder.frame = sheet.bounds
        if !sheetOnScreen && sheetAnimator == nil {
            sheet.transform = offscreenTransform
        }

        let insets = view.safeAreaInsets
        let bottomOffset = max(0, state?.launcher?.bottomOffset ?? 0)
        launcher.frame = CGRect(
            x: view.bounds.maxX - insets.right - LauncherButton.edgeOffset - LauncherButton.size,
            y: view.bounds.maxY - insets.bottom - bottomOffset - LauncherButton.edgeOffset - LauncherButton.size,
            width: LauncherButton.size,
            height: LauncherButton.size
        )

        let available = view.bounds.width - insets.left - insets.right - 24
        let bannerWidth = max(0, min(InAppBannerView.maxWidth, available))
        let bannerHeight = banner.systemLayoutSizeFitting(
            CGSize(width: bannerWidth, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        ).height
        let bannerTransform = banner.transform
        banner.transform = .identity
        banner.frame = CGRect(
            x: insets.left + 12 + (available - bannerWidth) / 2,
            y: insets.top + 8,
            width: bannerWidth,
            height: bannerHeight
        )
        banner.transform = bannerTransform
    }

    private func presentSheet() {
        let window = view.window
        if let keyWindow = window?.windowScene?.windows.first(where: \.isKeyWindow), keyWindow !== window {
            previousKeyWindow = keyWindow
        }
        (window as? OverlayWindow)?.allowsKey = true
        window?.makeKey()

        sheetAnimator?.stopAnimation(true)
        sheetAnimator = nil
        if !sheetOnScreen {
            view.layoutIfNeeded()
            sheet.transform = offscreenTransform
            backdrop.alpha = 0
        }
        sheetOnScreen = true
        backdrop.isHidden = false
        sheet.accessibilityViewIsModal = true
        hideAppWindowsFromAccessibility()

        let animator = UIViewPropertyAnimator(
            duration: ChatTiming.sheetTransition,
            timingParameters: UICubicTimingParameters(
                controlPoint1: CGPoint(x: 0.215, y: 0.61), controlPoint2: CGPoint(x: 0.355, y: 1)
            )
        )
        animator.addAnimations {
            self.sheet.transform = .identity
            self.backdrop.alpha = 1
        }
        animator.addCompletion { [weak self] _ in
            self?.sheetAnimator = nil
            UIAccessibility.post(notification: .screenChanged, argument: self?.sheet)
        }
        sheetAnimator = animator
        animator.startAnimation()
        setNeedsStatusBarAppearanceUpdate()
    }

    private func dismissSheet() {
        view.endEditing(true)
        webView?.endEditing(true)
        keyboardOverlap = 0

        sheetAnimator?.stopAnimation(true)
        let animator = UIViewPropertyAnimator(
            duration: ChatTiming.sheetTransition,
            timingParameters: UICubicTimingParameters(
                controlPoint1: CGPoint(x: 0.55, y: 0.055), controlPoint2: CGPoint(x: 0.675, y: 0.19)
            )
        )
        animator.addAnimations {
            self.sheet.transform = self.offscreenTransform
            self.backdrop.alpha = 0
        }
        animator.addCompletion { [weak self] position in
            guard let self, position == .end else { return }
            self.sheetAnimator = nil
            self.sheetOnScreen = false
            self.backdrop.isHidden = true
            self.sheet.accessibilityViewIsModal = false
            self.restoreAppWindowsAccessibility()
            (self.view.window as? OverlayWindow)?.allowsKey = false
            self.previousKeyWindow?.makeKey()
            self.previousKeyWindow = nil
            self.setNeedsStatusBarAppearanceUpdate()

            self.renderingAfterDismiss = true
            self.session.surfaceDidFinishDismiss()
            self.renderingAfterDismiss = false
        }
        sheetAnimator = animator
        animator.startAnimation()
    }

    func tearDown() {
        modalWatch?.invalidate()
        modalWatch = nil
        sheetAnimator?.stopAnimation(true)
        sheetAnimator = nil
        restoreAppWindowsAccessibility()
        (view.window as? OverlayWindow)?.allowsKey = false
        previousKeyWindow?.makeKey()
        previousKeyWindow = nil
    }

    private func hideAppWindowsFromAccessibility() {
        guard accessibilityHiddenWindows.isEmpty, let window = view.window else { return }
        let behind = (window.windowScene?.windows ?? []).filter {
            $0 !== window && $0.windowLevel < window.windowLevel && !$0.accessibilityElementsHidden
        }
        for appWindow in behind {
            appWindow.accessibilityElementsHidden = true
            accessibilityHiddenWindows.append(appWindow)
        }
    }

    private func restoreAppWindowsAccessibility() {
        accessibilityHiddenWindows.forEach { $0.accessibilityElementsHidden = false }
        accessibilityHiddenWindows.removeAll()
    }

    private func applyPlaceholder(_ mode: PlaceholderMode?, copy: ChatCopy, visible: Bool) {
        if let mode {
            placeholder.layer.removeAllAnimations()
            placeholder.apply(mode: mode, copy: copy)
            placeholder.alpha = 1
            placeholder.isHidden = false
        } else if !placeholder.isHidden {
            if visible {
                UIView.animate(withDuration: ChatTiming.loaderFadeOut, delay: 0, options: [.curveLinear]) {
                    self.placeholder.alpha = 0
                } completion: { finished in
                    if finished, self.state?.placeholder == nil {
                        self.placeholder.isHidden = true
                    }
                }
            } else {
                placeholder.isHidden = true
                placeholder.alpha = 0
            }
        }
    }

    @objc private func keyboardWillChangeFrame(_ notification: Notification) {
        let info = notification.userInfo
        let endFrame = (info?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue ?? .null
        let duration = (info?[UIResponder.keyboardAnimationDurationUserInfoKey] as? NSNumber)?.doubleValue ?? 0.25
        let curve = (info?[UIResponder.keyboardAnimationCurveUserInfoKey] as? NSNumber)?.uintValue ?? 7

        var overlap: CGFloat = 0
        if state?.visible == true, notification.name != UIResponder.keyboardWillHideNotification,
           let screenSpace = view.window?.screen.coordinateSpace {
            let frameInView = view.convert(endFrame, from: screenSpace)
            overlap = SheetGeometry.keyboardOverlap(keyboardFrame: frameInView, bounds: view.bounds)
        }

        guard overlap != keyboardOverlap else { return }
        keyboardOverlap = overlap

        UIView.animate(withDuration: duration, delay: 0, options: UIView.AnimationOptions(rawValue: curve << 16)) {
            self.layoutContent()
        }
        session.webSafeAreaDidChange()
    }

    @objc private func launcherTapped() {
        session.open()
    }
}

@MainActor
final class OverlayWindow: UIWindow {
    var allowsKey = false

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === rootViewController?.view ? nil : hit
    }

    override var canBecomeKey: Bool { allowsKey }
}
