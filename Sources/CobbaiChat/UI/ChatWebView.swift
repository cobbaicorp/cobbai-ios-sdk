import ObjectiveC
import UIKit
import WebKit

@MainActor
enum ChatWebViewFactory {
    static func make(coordinator: WebViewCoordinator) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.dataDetectorTypes = []
        configuration.userContentController.addUserScript(BridgeShim.userScript())
        configuration.userContentController.add(coordinator, name: BridgeShim.handlerName)

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.navigationDelegate = coordinator
        webView.uiDelegate = coordinator

        #if DEBUG
        if #available(iOS 16.4, *) {
            webView.isInspectable = true
        }
        #endif

        InputAccessoryRemover.apply(to: webView)
        return webView
    }

    static func dismantle(_ webView: WKWebView) {
        webView.stopLoading()
        webView.configuration.userContentController.removeScriptMessageHandler(forName: BridgeShim.handlerName)
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.removeFromSuperview()
    }
}

@MainActor
final class WebViewCoordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
    var baseURL: URL
    weak var session: ChatSession?
    weak var webView: WKWebView?
    private let openURL: (URL) -> Void

    init(baseURL: URL, session: ChatSession?, openURL: @escaping (URL) -> Void) {
        self.baseURL = baseURL
        self.session = session
        self.openURL = openURL
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.webView === webView else { return }

        let securityOrigin = message.frameInfo.securityOrigin
        let origin = ExternalLinks.Origin(
            scheme: securityOrigin.protocol,
            host: securityOrigin.host,
            port: securityOrigin.port
        )
        guard
            ExternalLinks.acceptsMessage(isMainFrame: message.frameInfo.isMainFrame, origin: origin, baseURL: baseURL),
            let parsed = BridgeMessage.parse(message.body)
        else {
            return
        }

        session?.handle(parsed)
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        guard let targetFrame = navigationAction.targetFrame else {
            decisionHandler(.allow)
            return
        }

        switch ExternalLinks.decision(
            for: navigationAction.request.url,
            isMainFrame: targetFrame.isMainFrame,
            baseURL: baseURL,
            linkActivated: navigationAction.navigationType == .linkActivated
        ) {
        case .allow:
            decisionHandler(.allow)
        case .openExternally(let url):
            openURL(url)
            decisionHandler(.cancel)
        case .cancel:
            decisionHandler(.cancel)
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard webView === self.webView else { return }
        session?.webContentProcessDidTerminate()
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if case .openExternally(let url) = ExternalLinks.newWindowDecision(for: navigationAction.request.url) {
            openURL(url)
        }
        return nil
    }
}

@MainActor
enum InputAccessoryRemover {
    private static let classPrefix = "CobbaiNoInputAccessory_"

    static func apply(to webView: WKWebView) {
        guard let contentView = webView.scrollView.subviews.first(where: {
            String(describing: type(of: $0)).hasPrefix("WKContent")
        }) else {
            return
        }

        let baseClass: AnyClass = object_getClass(contentView) ?? type(of: contentView)
        let baseName = NSStringFromClass(baseClass)
        guard !baseName.hasPrefix(classPrefix) else { return }
        guard !baseName.hasPrefix("NSKVONotifying_"), baseName.hasPrefix("WKContent") else { return }

        let subclassName = classPrefix + baseName
        var subclass: AnyClass? = NSClassFromString(subclassName)

        if subclass == nil, let newClass = objc_allocateClassPair(baseClass, subclassName, 0) {
            let block: @convention(block) (AnyObject) -> AnyObject? = { _ in nil }
            let selector = #selector(getter: UIResponder.inputAccessoryView)
            class_addMethod(newClass, selector, imp_implementationWithBlock(block), "@@:")
            objc_registerClassPair(newClass)
            subclass = newClass
        }

        if let subclass {
            object_setClass(contentView, subclass)
        }
    }
}
