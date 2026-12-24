import AppKit
import SwiftUI

/// Ferah'ın ana penceresi. Kapatılınca uygulama arka planda çalışmayı sürdürür.
final class DashboardWindow {
    private let window: NSWindow

    init(model: AppModel) {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 860, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: true
        )
        window.title = AppDelegate.testMarker + "Ferah"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 760, height: 560)
        window.contentView = NSHostingView(rootView: DashboardView(model: model))
        window.center()
        window.setFrameAutosaveName("pano")
    }

    func show() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }
}
