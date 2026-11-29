import SwiftUI

extension View {
    /// Liquid Glass on iOS 26+, regular material before.
    /// Standard containers (NavigationStack, TabView, toolbars, sheets, search)
    /// adopt Liquid Glass on their own; use this only for custom floating chrome.
    @ViewBuilder
    func glassBackground<S: Shape>(in shape: S) -> some View {
        if #available(iOS 26, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(.regularMaterial, in: shape)
        }
    }
}
