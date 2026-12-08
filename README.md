# Cobbai Chat — iOS SDK

Add the Cobbai support chat to your native iOS app (UIKit or SwiftUI): a launcher button over your
screens, the chat in a sheet, an unread badge, a banner for new replies, and push notifications.

Installing takes six steps and about 15 minutes. Steps 1 to 3 give you a working chat. Steps 4 to 6
identify your users, place the launcher and turn on push notifications.

## Before you start

- iOS 15 or later (iPhone and iPad), Xcode 16 or later.
- Your **Cobbai address** (e.g. `https://app.cobbai.com`) and your **chat ID**. Both are in
  Cobbai, in the chat's settings › **Install**.
- For push notifications: an Apple Developer account that can create an APNs key.

## 1. Add the SDK

In Xcode: **File › Add Package Dependencies…**, paste this URL, choose **Up to Next Major Version**
from `1.0.0`, and add the **CobbaiChat** library to your app target.

```
https://github.com/cobbaicorp/cobbai-ios-sdk.git
```

Or in a `Package.swift`:

```swift
.package(url: "https://github.com/cobbaicorp/cobbai-ios-sdk.git", from: "1.0.0")
```

The SDK is installed through Swift Package Manager only. It has no dependencies.

## 2. Add the privacy descriptions

Users can send photos and videos in the chat. In your target's **Info** tab (or `Info.plist`), add:

| Key | Example text |
|---|---|
| `NSCameraUsageDescription` (required) | Take a photo or video to send to support. |
| `NSMicrophoneUsageDescription` (required) | Record sound when you send a video to support. |
| `NSPhotoLibraryUsageDescription` (recommended) | Choose photos to send to support. |

Without the first two, iOS closes your app when the user picks the camera in the chat.

## 3. Start the chat

Call `Cobbai.start` once, in `application(_:didFinishLaunchingWithOptions:)`:

```swift
import CobbaiChat

func application(_ application: UIApplication,
                 didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
    Cobbai.start(CobbaiConfiguration(
        baseURL: URL(string: "https://app.cobbai.com")!,   // your Cobbai address
        chatId: "your-chat-id"
    ))
    return true
}
```

**SwiftUI app without an app delegate?** Add one, and start the chat there as above:

```swift
@main
struct MyApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup { RootView() }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        Cobbai.start(CobbaiConfiguration(baseURL: URL(string: "https://app.cobbai.com")!, chatId: "your-chat-id"))
        return true
    }
}
```

**Run your app.** The launcher appears in the bottom-right corner. Tap it, send a message: the
conversation shows in your Cobbai inbox. The chat loads in the background at launch, so it opens
at once.

## 4. Identify your user

Pass the signed-in user in the configuration. Which field to use depends on the chat's
**Security** settings in Cobbai:

| The chat's security setting | Pass |
|---|---|
| Anonymous | Nothing: each device is its own visitor. |
| Authenticated user | `userId`: your user's unique ID, never shared between users. |
| Verified user (JWT) | `authToken`: a short-lived token your backend signs for the current user (see the chat's Security step). |

```swift
Cobbai.start(CobbaiConfiguration(
    baseURL: URL(string: "https://app.cobbai.com")!,
    chatId: "your-chat-id",
    userId: currentUser?.id,                  // or authToken: tokenFromYourBackend
    metadata: ["plan": "pro", "seats": 3],    // optional: shown with the user's conversations
    locale: "fr"                              // optional: the chat's language, otherwise the chat's settings
))
```

When the user **logs in**, switches account or changes language, change those values in the
current configuration and hand it back. `update` replaces the whole configuration: start from
`Cobbai.configuration`, not from a new one, or the metadata and the language are lost. The chat
reloads for them (nothing happens if nothing changed):

```swift
if var configuration = Cobbai.configuration {
    configuration.userId = user.id            // or authToken = newToken
    configuration.metadata = ["plan": "pro", "seats": 3]
    Cobbai.update(configuration)
}
```

When the user **logs out**:

```swift
await Cobbai.logout()                         // stops their push notifications on this device
if var configuration = Cobbai.configuration {
    configuration.userId = nil                // no user, nor their metadata
    configuration.metadata = [:]
    Cobbai.update(configuration)
}
```

## 5. Place the launcher

The launcher shows on every screen, 16 pt from the bottom-right corner, while the chat is closed.
It steps aside by itself while your app presents a sheet, an alert or a full-screen cover.

Keep it above your tab bar, and hide it where it is in the way (e.g. checkout):

```swift
// SwiftUI
HomeView().cobbaiLauncher(visible: true, bottomOffset: 49)    // 49 pt: a standard tab bar
CheckoutView().cobbaiLauncher(visible: false)

// UIKit, e.g. in viewWillAppear
Cobbai.launcherVisible = true
Cobbai.launcherBottomOffset = 49
```

`bottomOffset` is measured from the bottom of the safe area. A screen that sets nothing keeps the
previous values.

**Your own button instead:** hide the launcher and open the chat from your code.

```swift
Cobbai.launcherVisible = false
Cobbai.open()                                 // e.g. from a "Help" button
```

To show your own unread badge, see `cobbaiUnreadCountDidChange(_:)` in [Events](#events).

## 6. Turn on push notifications

Cobbai notifies the user of each support reply while your app is in the background or closed.
Notifications go through Apple directly: you do not need Firebase. Your app's own notifications
are not affected.

1. **Xcode:** your app target › **Signing & Capabilities** › **+ Capability** › **Push
   Notifications**.
2. **Apple:** developer.apple.com › Certificates, IDs & Profiles › **Keys** › **+** › tick **Apple
   Push Notifications service (APNs)**, for **Sandbox & Production** › download the `.p8` file.
   Note its **Key ID** and your **Team ID** (top right of the page). An APNs key you already use
   for your own notifications works too.
3. **Cobbai:** the chat's settings › **Install** › **Mobile** › Mobile push notifications › iPhone:
   upload the `.p8`, then enter the Key ID, the Team ID and your app's bundle ID.
4. **Permission.** If your app already asks the user for notification permission, there is
   nothing to do: the device is registered as soon as the user allows notifications. Otherwise ask
   at a meaningful moment, for example after login (not at first launch):

   ```swift
   let status = await Cobbai.requestPushPermission()   // the system prompt
   ```

That is all: there is no code to add to your app delegate. At launch the SDK takes care of the
device token and of Cobbai's notifications, and passes every other notification on to your own
handlers.

What the user gets:

- **App in the background or closed:** a notification with the agent's name and the beginning of
  the reply. Tapping it opens your app, the chat and that conversation.
- **App open:** the reply appears in the chat, or in the SDK's banner at the top of the screen
  while the chat is closed. No duplicate system notification.

**Simulator:** permission and the in-app behaviour can be tested there, but notifications from
Cobbai only reach a real iPhone.

## Check your integration

| Check | Expected |
|---|---|
| Launch the app | The launcher appears; on a screen where you hid it, it does not. |
| Open the chat, send a message | It shows in your Cobbai inbox, with the user and metadata you passed. |
| Log out, log in as another user | The chat shows the other user's conversations. |
| Real iPhone: allow notifications, put the app in the background, reply from the inbox | A notification arrives; tapping it opens that conversation. |
| Log out, reply again to the first user | No notification on this device. |

| Problem | Cause |
|---|---|
| No launcher | `Cobbai.start` not called, `launcherVisible` is `false`, or the chat failed to load: see `cobbaiDidFail(_:)` (wrong address or chat ID). |
| "Chat unavailable" | No network, or the Cobbai address cannot be reached from the device. |
| `pushStatus` is `unavailable` | The Push Notifications capability is missing from the build you are running. |
| `granted` but no notification | The key, Key ID, Team ID or bundle ID in Cobbai does not match the app, or the device is a simulator. |
| Debug console: `the notification relay is not installed` | Another library replaced the notification delegate after launch: see [Other notification libraries](#other-notification-libraries). |

---

## Reference

### API

| API | Use |
|---|---|
| `Cobbai.start(_:options:)` | Mount the chat. Calling it again replaces the chat. |
| `Cobbai.update(_:)` | New user, token, metadata or language: the chat reloads (only if something changed). |
| `Cobbai.open()`, `Cobbai.close()`, `Cobbai.isOpen` | Open or close the chat from your code. `close()` does not call `cobbaiDidClose()`. |
| `Cobbai.launcherVisible`, `Cobbai.launcherBottomOffset`, `.cobbaiLauncher(visible:bottomOffset:)` | The launcher, per screen. |
| `Cobbai.stop()` | Remove the chat entirely. |
| `Cobbai.configuration`, `Cobbai.options`, `Cobbai.sdkVersion` | What is running. Include `sdkVersion` when you contact Cobbai support. |
| `await Cobbai.requestPushPermission()` | The system prompt (iOS shows it once; later calls return the answer). Also turns Cobbai notifications back on. |
| `Cobbai.pushStatus` | `notAsked`, `granted`, `denied`, `stopped` (turned off by your app) or `unavailable` (no Push Notifications capability). |
| `Cobbai.setPushEnabled(_:)` | Turn Cobbai notifications off or on for this device while the user stays logged in, e.g. a "support notifications" switch. Kept across launches. |
| `await Cobbai.logout()` | Stop the user's Cobbai notifications on this device. Works with the chat closed; if the device is offline, it is sent at the next launch. |
| `Cobbai.isCobbaiPush(_:)` | `true` for a Cobbai notification's `userInfo`. |
| `Cobbai.reinstallPushRelay()` | See [Other notification libraries](#other-notification-libraries). |

### Options

`Cobbai.start(configuration, options: CobbaiOptions(prewarm: true, inAppBanner: true))`:

| Option | Default | |
|---|---|---|
| `prewarm` | `true` | Load the chat at launch, so it opens at once and the badge stays live. With `false`, it loads when first opened. |
| `inAppBanner` | `true` | The banner for a reply while the app is open and the chat closed. With `false`, no banner: the reply waits in the chat and the launcher badge. |

### Events

Set `Cobbai.delegate` (held weakly) to an object adopting `CobbaiDelegate`. Every method is
optional.

| Method | When |
|---|---|
| `cobbaiDidBecomeReady()` | The chat is loaded. |
| `cobbaiDidClose()` | The user closed the chat. |
| `cobbaiDidFail(_:)` | `code`: `init_script_load_error` (server unreachable), `ready_timeout` (not ready 10 s after opening), `webview_process_gone` (iOS stopped the chat's web view; the SDK reloads it), `chat_error`. |
| `cobbaiDidReceive(_:)` | A support reply: `conversationId`, `speaker` (`agent` or `auto`), `senderName`, `preview`, `chatVisible`. |
| `cobbaiUnreadCountDidChange(_:)` | Unread support replies across the user's conversations. |
| `cobbaiPushStatusDidChange(_:)` | The push status changed. |

The SDK plays no sound: play your own in `cobbaiDidReceive(_:)` if you want one.

### What the user sees

- **The chat** opens as a sheet from the bottom over a dimmed app; on iPad it is centred, at most
  540 pt wide. The user closes it with its close button or a downward swipe on its header.
- **Loading** shows a loader; a failure shows "Chat unavailable" with **Try again**.
- **The keyboard** never covers the message field.
- **Links** in replies open in Safari (or Mail, Phone); the chat stays open.
- **New replies while the chat is closed:** the launcher badge (`9+` above nine) and a banner for 5
  seconds; tapping the banner opens that conversation.
- **Notifications:** one per conversation, the latest reply replacing the previous one. The SDK
  never asks for permission on its own and never changes your app icon's badge.
- **VoiceOver** stays inside the chat while it is open. Texts are in English or French.

### Other notification libraries

At launch, after `application(_:didFinishLaunchingWithOptions:)`, the SDK becomes the
notification-centre delegate and keeps yours: every notification that is not Cobbai's goes to your
delegate unchanged, and your own `didRegisterForRemoteNotificationsWithDeviceToken` still runs.

- Set your own `UNUserNotificationCenter` delegate **in** `didFinishLaunchingWithOptions`, as Apple
  recommends.
- A library that sets its delegate later without passing notifications on (the SDK warns in debug
  builds): call `Cobbai.reinstallPushRelay()` once that library has started. A library that does
  pass on the notifications it does not handle needs nothing (if the relay is reinstalled anyway,
  a notification is never handed back and forth between the two).
- Code that reads every notification (e.g. Firebase's `didReceiveRemoteNotification`): return early
  when `Cobbai.isCobbaiPush(userInfo)` is `true`.

### Handling notifications yourself (manual mode)

To keep full control, add `CobbaiPushAutoInstall` = `NO` (Boolean) to your `Info.plist`, register
for remote notifications yourself, and hand Cobbai's notifications to the SDK:

```swift
func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
    Cobbai.setPushDeviceToken(deviceToken)
}

func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
    if let options = Cobbai.presentationOptions(for: notification) { return completionHandler(options) }
    completionHandler([.banner, .sound]) // your own notifications
}

func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                            withCompletionHandler completionHandler: @escaping () -> Void) {
    if Cobbai.handlePushResponse(response) { return completionHandler() }
    // your own notifications
    completionHandler()
}
```

### Privacy

The SDK ships its privacy manifest. It declares, linked to the user, not used for tracking, for
the app's functionality: the user ID, the device ID (the push token), customer support data and
other user content (the conversation). Xcode merges it into your app's privacy report; add what
your own `metadata` sends (e.g. an email address) to your app's answers in App Store Connect, and
photos or videos if your users attach them in the chat.

Notifications show the agent's name and the beginning of the
reply: the text goes through Apple and may appear on the lock screen. Cobbai stores the device
token for the chat user and deletes it at logout or when Apple reports it invalid.

### Versions

The SDK follows semantic versioning: 1.0.x versions fix bugs, 1.x versions add features without
breaking changes, and a new major version may need changes in your app (rare, announced). Backend
changes never break a released SDK version. What changed in each version: [CHANGELOG](CHANGELOG.md).

## License

Proprietary. Use of this SDK is subject to the [LICENSE](LICENSE) included in the package and to
your agreement with Cobbai.
