import SwiftUI

public extension View {
    /// Shows or hides the Cobbai launcher while this screen is on display.
    ///
    /// ```swift
    /// HomeView().cobbaiLauncher(visible: true, bottomOffset: 49)  // above a tab bar
    /// CheckoutView().cobbaiLauncher(visible: false)
    /// ```
    ///
    /// Applied when the view appears and whenever the values change. A screen without the
    /// modifier keeps the last values set. `bottomOffset` `nil` leaves the current offset as is.
    func cobbaiLauncher(visible: Bool, bottomOffset: CGFloat? = nil) -> some View {
        modifier(CobbaiLauncherModifier(visible: visible, bottomOffset: bottomOffset))
    }
}

struct CobbaiLauncherModifier: ViewModifier {
    let visible: Bool
    let bottomOffset: CGFloat?

    func body(content: Content) -> some View {
        content
            .onAppear(perform: apply)
            .onChange(of: visible) { _ in apply() }
            .onChange(of: bottomOffset) { _ in apply() }
    }

    @MainActor
    private func apply() {
        if let bottomOffset {
            Cobbai.launcherBottomOffset = bottomOffset
        }
        Cobbai.launcherVisible = visible
    }
}
