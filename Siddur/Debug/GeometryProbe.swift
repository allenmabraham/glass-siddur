#if DEBUG && os(iOS)
import SwiftUI
import UIKit
import os

/// Development aid: logs the window, screen, safe-area and trait geometry the app
/// actually receives, so unfamiliar devices (foldables, new displays) can be inspected
/// from the command line with `log show --predicate 'subsystem == "com.rowshr.siddur"'`.
enum GeometryProbe {
    static let log = Logger(subsystem: "com.rowshr.siddur", category: "geometry")

    @MainActor
    static func dump(_ label: String) {
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            let screen = scene.screen
            let t = scene.traitCollection
            let geometry = scene.effectiveGeometry
            log.notice("[\(label)] scene bounds=\(String(describing: geometry.coordinateSpace.bounds)) interfaceOrientation=\(geometry.interfaceOrientation.rawValue) activationState=\(scene.activationState.rawValue)")
            log.notice("[\(label)] screen bounds=\(String(describing: screen.bounds)) nativeBounds=\(String(describing: screen.nativeBounds)) scale=\(screen.scale) native=\(screen.nativeScale)")
            log.notice("[\(label)] traits idiom=\(t.userInterfaceIdiom.rawValue) h=\(t.horizontalSizeClass.rawValue) v=\(t.verticalSizeClass.rawValue) displayScale=\(t.displayScale) layoutDirection=\(t.layoutDirection.rawValue)")
            for window in scene.windows {
                log.notice("[\(label)] window frame=\(String(describing: window.frame)) safeArea=\(String(describing: window.safeAreaInsets)) key=\(window.isKeyWindow)")
            }
        }
    }
}

struct GeometryProbeModifier: ViewModifier {
    @Environment(\.horizontalSizeClass) private var h
    @Environment(\.verticalSizeClass) private var v
    @Environment(DeviceContext.self) private var device
    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                GeometryProbe.log.notice("[swiftui] root frame=\(String(describing: frame)) h=\(String(describing: h)) v=\(String(describing: v))")
                GeometryProbe.dump("change")
            }
            .background {
                GeometryReader { proxy in
                    Color.clear
                        .onChange(of: proxy.foldRegions, initial: true) { _, folds in
                            GeometryProbe.log.notice("[fold] regions=\(String(describing: folds)) size=\(String(describing: proxy.size))")
                        }
                }
            }
            .onChange(of: device.hinge, initial: true) { _, hinge in
                GeometryProbe.log.notice("[hinge] \(String(describing: hinge))")
            }
    }
}
#endif
