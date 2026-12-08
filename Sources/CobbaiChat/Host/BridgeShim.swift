import WebKit

enum BridgeShim {
    static let handlerName = "cobbai"

    static let source = """
    (function () {
      if (window.ReactNativeWebView) { return; }
      var handlers = window.webkit && window.webkit.messageHandlers;
      var handler = handlers && handlers.\(handlerName);
      if (!handler) { return; }
      Object.defineProperty(window, 'ReactNativeWebView', {
        value: Object.freeze({
          postMessage: function (data) { handler.postMessage(String(data)); }
        }),
        writable: false,
        configurable: false
      });
    })();
    """

    @MainActor
    static func userScript() -> WKUserScript {
        WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true)
    }
}
