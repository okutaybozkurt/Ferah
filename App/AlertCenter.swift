import FerahCore
import Foundation
import Observation
import UserNotifications

/// Bildirim ayarları, izni ve gönderimi.
@Observable
final class AlertCenter: NSObject {
    var settings: AlertSettings {
        didSet { save() }
    }
    private(set) var isDenied = false

    /// Bildirime tıklanınca çağrılır.
    @ObservationIgnored var onOpen: () -> Void = {}
    @ObservationIgnored private let defaults: UserDefaults
    private enum Key {
        static let enabled = "bildirimAcik"
        static let free = "bosAlanEsigiGB"
        static let cleanable = "temizlenebilirEsigiGB"
        static let lastAlert = "sonBildirim"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let base = AlertSettings()
        settings = AlertSettings(
            isEnabled: defaults.object(forKey: Key.enabled) as? Bool ?? base.isEnabled,
            freeBelowGB: defaults.object(forKey: Key.free) as? Int ?? base.freeBelowGB,
            cleanableAtLeastGB: defaults.object(forKey: Key.cleanable) as? Int ?? base.cleanableAtLeastGB
        )
        super.init()
    }

    private func save() {
        defaults.set(settings.isEnabled, forKey: Key.enabled)
        defaults.set(settings.freeBelowGB, forKey: Key.free)
        defaults.set(settings.cleanableAtLeastGB, forKey: Key.cleanable)
    }

    private var lastAlert: Date? { defaults.object(forKey: Key.lastAlert) as? Date }

    func isWorthScanning(free: Int64) -> Bool {
        AlertPolicy.isWorthScanning(free: free, lastAlert: lastAlert, settings: settings)
    }

    func alertIfNeeded(free: Int64, cleanable: Int64, suggested: Int64) async {
        guard AlertPolicy.shouldAlert(free: free, cleanable: cleanable, lastAlert: lastAlert, settings: settings),
              await send(free: free, cleanable: cleanable, suggested: suggested) else { return }
        defaults.set(Date.now, forKey: Key.lastAlert)
    }

    @discardableResult
    func send(free: Int64, cleanable: Int64, suggested: Int64) async -> Bool {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "\(SizeText.string(free)) of free space left")
        content.body = suggested >= SizeText.gigabyte
            ? String(localized: "\(SizeText.string(cleanable)) can be cleaned, and you probably don't need \(SizeText.string(suggested)) of it any more.")
            : String(localized: "\(SizeText.string(cleanable)) can be cleaned. You decide what gets deleted.")
        content.sound = .default
        do {
            try await UNUserNotificationCenter.current()
                .add(UNNotificationRequest(identifier: "yer-azaldi", content: content, trigger: nil))
            await refreshPermission()
            return !isDenied
        } catch {
            await refreshPermission()
            return false
        }
    }

    func requestPermissionIfNeeded() async {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        if settings.isEnabled { _ = try? await center.requestAuthorization(options: [.alert, .sound]) }
        await refreshPermission()
    }

    private func open() { onOpen() }

    func refreshPermission() async {
        isDenied = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }
}

extension AlertCenter: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        await open()
    }
}
