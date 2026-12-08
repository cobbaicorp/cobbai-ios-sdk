import UIKit

@MainActor
final class CobbaiRuntime {
    static let shared = CobbaiRuntime()

    weak var delegate: CobbaiDelegate? {
        didSet { session?.delegate = delegate }
    }

    var launcherVisible = true {
        didSet { session?.launcherVisible = launcherVisible }
    }

    var launcherBottomOffset: CGFloat = 0 {
        didSet { session?.launcherBottomOffset = launcherBottomOffset }
    }

    private(set) var session: ChatSession?
    private var window: OverlayWindow?
    private var sceneObserver: NSObjectProtocol?

    private init() {
        let push = PushCenter.shared
        push.chatProvider = { [weak self] in self?.session }
        push.statusDidChange = { [weak self] status in self?.delegate?.cobbaiPushStatusDidChange(status) }
        push.observeAppActivation()
    }

    func start(_ configuration: CobbaiConfiguration, options: CobbaiOptions) {
        stop()

        let session = ChatSession(configuration: configuration, options: options)
        session.delegate = delegate
        session.launcherVisible = launcherVisible
        session.launcherBottomOffset = launcherBottomOffset
        session.pushTokens = PushCenter.shared
        self.session = session

        if PushRelay.autoInstallEnabled && !PushRelay.shared.isInPlace && !PushRelay.shared.wasInstalled {
            PushRelay.shared.install()
        }
        PushLogout.shared.resume()
        PushLogout.shared.flush()
        Task { await PushCenter.shared.refreshAuthorization() }

        sceneObserver = NotificationCenter.default.addObserver(
            forName: UIScene.didActivateNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let scene = notification.object as? UIWindowScene
            MainActor.assumeIsolated {
                self?.sceneDidActivate(scene)
            }
        }

        attach(to: Self.activeScene())
        PushCenter.shared.chatDidStart(session)
    }

    func stop() {
        if let sceneObserver {
            NotificationCenter.default.removeObserver(sceneObserver)
        }
        sceneObserver = nil
        session?.detach()
        session = nil
        (window?.rootViewController as? ChatViewController)?.tearDown()
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }

    func open() {
        session?.open()
    }

    func close() {
        session?.close(byUser: false)
    }

    private func attach(to scene: UIWindowScene?) {
        guard let session, window == nil, let scene else { return }

        let controller = ChatViewController(session: session)
        let window = OverlayWindow(windowScene: scene)
        window.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.normal.rawValue + 1)
        window.backgroundColor = .clear
        window.rootViewController = controller
        window.isHidden = false
        self.window = window

        session.attach(controller)
    }

    private func sceneDidActivate(_ scene: UIWindowScene?) {
        guard let scene, session != nil else { return }

        if window == nil {
            attach(to: scene)
        } else if let window, window.windowScene !== scene, session?.visible == false {
            window.windowScene = scene
        }
    }

    private static func activeScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive }
            ?? scenes.first { $0.activationState == .foregroundInactive }
    }
}
