import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

extension View {
    /// Inline (small) navigation title on iOS; no-op elsewhere.
    @ViewBuilder
    func inlineTitle() -> some View {
        #if os(iOS)
        self.navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }

    /// Hides the tab bar while reading so the page is uninterrupted.
    @ViewBuilder
    func hidesTabBar() -> some View {
        #if os(iOS)
        self.toolbarVisibility(.hidden, for: .tabBar)
        #else
        self
        #endif
    }

    /// Keeps the screen on while a prayer is open.
    @ViewBuilder
    func keepsScreenAwake(_ enabled: Bool) -> some View {
        #if os(iOS)
        self.onAppear { UIApplication.shared.isIdleTimerDisabled = enabled }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
            .onChange(of: enabled) { _, newValue in UIApplication.shared.isIdleTimerDisabled = newValue }
        #else
        self
        #endif
    }
}

extension View {
    /// On a display with a vertical bar (iPhone Duo's cover screen) keep the reader's own
    /// controls in the bar rather than the tab bar, which the reader hides anyway.
    func prefersToolbarItemsInVerticalBar() -> some View {
        modifier(VerticalBarCompression())
    }

    /// Minimizes the floating bottom reader toolbar while scrolling down on iOS 27+.
    func minimizesReaderBarOnScroll() -> some View {
        modifier(ReaderBarMinimization())
    }

    /// Soft edge fading at both top and bottom scroll edges so text doesn't collide
    /// sharply underneath floating Liquid Glass bars.
    func softScrollEdges() -> some View {
        self.scrollEdgeEffectStyle(.soft, for: [.top, .bottom])
    }
}

private struct ReaderBarMinimization: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        #if os(iOS) && canImport(SwiftUICore, _version: 8.0)
        if #available(iOS 27.0, *) {
            content.toolbarMinimizationBehavior(.onScrollDown, for: .bottomBar)
        } else {
            content
        }
        #else
        content
        #endif
    }
}

private struct VerticalBarCompression: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        #if os(iOS) && canImport(SwiftUICore, _version: 8.0.85)
        if #available(iOS 27.1, *) {
            content.toolbarVerticalCompressionBehavior(.prefersToolbarItems)
        } else {
            content
        }
        #else
        content
        #endif
    }
}

/// Keeps a text-only item (Done, Reset) in the horizontal bar: the vertical bar shows icons.
struct HorizontalBarOnly<C: ToolbarContent>: ToolbarContent {
    let content: C
    init(@ToolbarContentBuilder content: () -> C) { self.content = content() }

    @ToolbarContentBuilder
    var body: some ToolbarContent {
        #if os(iOS) && canImport(SwiftUICore, _version: 8.0.85)
        if #available(iOS 27.1, *) {
            content.axisBehavior(.horizontalOnly)
        } else {
            content
        }
        #else
        content
        #endif
    }
}

extension ToolbarItemPlacement {
    /// Bottom floating bar on iPhone; primary action area elsewhere.
    static var readerBar: ToolbarItemPlacement {
        #if os(iOS)
        .bottomBar
        #else
        .primaryAction
        #endif
    }
}
