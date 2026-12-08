import Foundation

/// Events from the chat. Every method is optional.
@MainActor
public protocol CobbaiDelegate: AnyObject {
    /// The chat finished loading and is ready to use.
    func cobbaiDidBecomeReady()
    /// The user closed the chat. Not called when your code calls `Cobbai.close()`.
    func cobbaiDidClose()
    /// The chat could not load or stopped working. It shows its own retry screen: this is for your
    /// logs and analytics.
    func cobbaiDidFail(_ error: CobbaiError)
    /// A support reply arrived. The SDK plays no sound: your app decides.
    func cobbaiDidReceive(_ message: CobbaiNewMessage)
    /// The number of support replies the user has not read, across their conversations.
    func cobbaiUnreadCountDidChange(_ total: Int)
    /// `Cobbai.pushStatus` changed (permission answered, pushes stopped or resumed…).
    func cobbaiPushStatusDidChange(_ status: CobbaiPushStatus)
}

/// Empty defaults: implement only the events you need.
public extension CobbaiDelegate {
    func cobbaiDidBecomeReady() {}
    func cobbaiDidClose() {}
    func cobbaiDidFail(_ error: CobbaiError) {}
    func cobbaiDidReceive(_ message: CobbaiNewMessage) {}
    func cobbaiUnreadCountDidChange(_ total: Int) {}
    func cobbaiPushStatusDidChange(_ status: CobbaiPushStatus) {}
}
