import Foundation

/// 1 GB = 1024³ bayt: `du -h`, `df -h` ve diskin "460 GB" görünen boyutuyla aynı hesap.
public enum SizeText {
    public static let gigabyte: Int64 = 1 << 30

    public static func string(_ bytes: Int64, locale: Locale = .current) -> String {
        let value = Double(max(0, bytes))
        let gb = value / Double(gigabyte)
        if gb >= 100 { return number(gb, digits: 0, locale) + " GB" }
        if gb >= 0.95 { return number(gb, digits: 1, locale) + " GB" }
        let mb = value / 1_048_576
        if mb >= 1 { return number(mb, digits: 0, locale) + " MB" }
        return bytes <= 0 ? "0 MB" : String(localized: "< 1 MB")
    }

    public static func files(_ count: Int) -> String {
        String(localized: "\(count) files")
    }

    /// Menü çubuğu için kısa biçim.
    public static func whole(_ bytes: Int64, locale: Locale = .current) -> String {
        number((Double(max(0, bytes)) / Double(gigabyte)).rounded(.down), digits: 0, locale) + " GB"
    }

    private static func number(_ value: Double, digits: Int, _ locale: Locale) -> String {
        value.formatted(.number.precision(.fractionLength(0...digits)).locale(locale))
    }
}

public enum AgeText {
    public static func string(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)
        ).day ?? 0
        return switch days {
        case ..<1: String(localized: "today")
        case 1: String(localized: "yesterday")
        case 2..<14: String(localized: "\(days) days ago")
        case 14..<60: String(localized: "\(days / 7) weeks ago")
        case 60..<365: String(localized: "\(days / 30) months ago")
        default: String(localized: "more than \(days / 365) years ago")
        }
    }
}
