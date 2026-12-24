import Foundation

/// Neyin ne zaman silindiğinin kaydı. Silme geri alınamadığı için kullanıcı sonradan bakabilmelidir.
public struct CleanupRecord: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let date: Date
    public let names: [String]
    public let bytes: Int64

    /// Gerçekten dosya silinmediyse kayıt oluşmaz.
    public init?(_ result: CleanupResult, date: Date = .now) {
        let cleaned = result.items.filter { $0.cleanedBytes > 0 }
        guard !cleaned.isEmpty else { return nil }
        id = UUID()
        self.date = date
        names = cleaned.map(\.part.title)
        bytes = result.expectedGain
    }
}

public enum CleanupHistory {
    public static let limit = 100

    public static func decode(_ data: Data?) -> [CleanupRecord] {
        data.flatMap { try? JSONDecoder().decode([CleanupRecord].self, from: $0) } ?? []
    }

    /// En yeni başta; eski kayıtlar sınırı aşınca düşer.
    public static func adding(_ record: CleanupRecord, to records: [CleanupRecord]) -> [CleanupRecord] {
        Array(([record] + records).prefix(limit))
    }
}
