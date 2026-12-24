import AppKit
import FerahCore
import SwiftUI

@main
struct FerahApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        @Bindable var model = delegate.model
        MenuBarExtra(isInserted: $model.showsMenuBarIcon) {
            PanelView(model: model)
        } label: {
            MenuBarLabel(model: model)
        }
        .menuBarExtraStyle(.window)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    delegate.showDashboard()
                    model.showSettings()
                }
                .keyboardShortcut(",")
            }
            CommandGroup(replacing: .newItem) {
                Button("Open Dashboard") { delegate.showDashboard() }.keyboardShortcut("0")
                Button("Rescan") { Task { await model.scanAll() } }.keyboardShortcut("r")
            }
        }

        // Menü çubuğu simgesi kapatılınca SwiftUI uygulamayı sonlandırmasın diye ikinci bir sahne gerekir.
        Settings { EmptyView() }
    }
}

private struct MenuBarLabel: View {
    let model: AppModel

    var body: some View {
        HStack {
            Image(nsImage: DiskRing.image(usedFraction: model.disk?.usedFraction ?? 0, isLow: model.isLow))
            Text(AppDelegate.testMarker + (model.disk.map { SizeText.whole($0.free) } ?? "–"))
        }
        .accessibilityLabel(model.disk.map { "Free space: \(SizeText.whole($0.free))" } ?? "Couldn't read free space")
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel(home: AppDelegate.homeDirectory())
    private lazy var dashboard = DashboardWindow(model: model)
    private static let openRequest = Notification.Name("yerel.ferah.panoyu-ac")

    func applicationWillFinishLaunching(_ notification: Notification) {
        handOverIfAlreadyRunning()
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(openRequested), name: Self.openRequest, object: Bundle.main.bundleIdentifier
        )
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.openDashboard = { [weak self] in self?.showDashboard() }
        model.alerts.onOpen = model.openDashboard
        model.start()
        // Mac açılırken sessizce başlar; elle açıldığında pano gelir.
        if !Self.wasLaunchedAtLogin { showDashboard() }
    }

    func showDashboard() { dashboard.show() }

    /// Dock simgesine, Spotlight sonucuna ya da uygulamaya yeniden tıklanınca pano gelir.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showDashboard()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Silme yarıda kesilirse araçlar eksik önbellekle karşılaşabilir; çıkış işin bitmesini bekler.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model.isCleaning else { return .terminateNow }
        model.onCleaningFinished = { sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }

    // MARK: Tek kopya

    /// Ferah zaten açıksa ikinci kopya, menü çubuğuna simge koymadan ilkini öne getirip kapanır.
    private func handOverIfAlreadyRunning() {
        guard let identifier = Bundle.main.bundleIdentifier else { return }
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
            .filter { $0.processIdentifier != getpid() && !$0.isTerminated && $0.isFinishedLaunching }
        guard let first = others.first else { return }
        DistributedNotificationCenter.default().postNotificationName(
            Self.openRequest, object: identifier, userInfo: nil, deliverImmediately: true
        )
        first.activate()
        exit(0)
    }

    @objc private func openRequested() { showDashboard() }

    private static var wasLaunchedAtLogin: Bool {
        let event = NSAppleEventManager.shared().currentAppleEvent
        return event?.eventID == kAEOpenApplication
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    // MARK: Geliştirme sürümü

    /// Deneme sürümü gerçek Ferah'la karışmasın diye menü çubuğunda ve pencerede adını söyler.
    static var testMarker: String {
        #if DEBUG
        String(localized: "Test ")
        #else
        ""
        #endif
    }

    private static func homeDirectory() -> HomeDirectory? {
        #if DEBUG
        // scripts/dene.sh sahte dosyalarla dolu geçici bir ev verir.
        if let path = ProcessInfo.processInfo.environment["FERAH_HOME"] { return HomeDirectory(path: path) }
        #endif
        return .real
    }
}
