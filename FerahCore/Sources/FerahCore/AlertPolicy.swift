import Foundation

public struct AlertSettings: Sendable, Equatable {
    public var isEnabled = true
    public var freeBelowGB = 50
    public var cleanableAtLeastGB = 5

    public init(isEnabled: Bool = true, freeBelowGB: Int = 50, cleanableAtLeastGB: Int = 5) {
        self.isEnabled = isEnabled
        self.freeBelowGB = freeBelowGB
        self.cleanableAtLeastGB = cleanableAtLeastGB
    }
}

public enum AlertPolicy {
    static let quietPeriod: TimeInterval = 7 * 24 * 60 * 60

    /// Tarama pilden yer; yalnızca bildirim ihtimali varsa yapılır.
    public static func isWorthScanning(free: Int64, lastAlert: Date?, now: Date = .now, settings: AlertSettings) -> Bool {
        guard settings.isEnabled, free < Int64(settings.freeBelowGB) * SizeText.gigabyte else { return false }
        guard let lastAlert else { return true }
        // Saat geri alınmışsa ileri tarihli kayıt bildirimi sonsuza dek susturmasın.
        return lastAlert > now || now.timeIntervalSince(lastAlert) >= quietPeriod
    }

    public static func shouldAlert(
        free: Int64, cleanable: Int64, lastAlert: Date?, now: Date = .now, settings: AlertSettings
    ) -> Bool {
        isWorthScanning(free: free, lastAlert: lastAlert, now: now, settings: settings)
            && cleanable >= Int64(settings.cleanableAtLeastGB) * SizeText.gigabyte
    }
}
