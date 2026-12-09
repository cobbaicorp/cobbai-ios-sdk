# Changelog

All notable changes to the Cobbai Chat iOS SDK. Versions follow [semantic versioning](https://semver.org).

## 1.0.1 — 2026-12-09

- The SDK tells the Cobbai server its name (`ios`) next to its version, so that the server can tell it apart from other Cobbai SDKs with the same version number.

## 1.0.0 — 2026-12-08

First release.

- The Cobbai support chat in a sheet over your app, UIKit or SwiftUI, iPhone and iPad (iOS 15 or later).
- A launcher button with your chat's colours and an unread badge; hide it or move it per screen, or open the chat from your own button.
- An in-app banner for support replies while the chat is closed.
- Anonymous visitors, identified users (`userId`) or users verified by a signed token (`authToken`), with their details (`metadata`).
- Push notifications for support replies: no code needed to receive the device token, coexistence with your own notifications and other notification libraries, a manual mode, and logout that stops them on the device.
- Events for your app: ready, closed, failed, new reply, unread count, push status.
