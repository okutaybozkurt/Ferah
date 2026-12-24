import Foundation

/// Neyin ne zaman silindiğinin kaydı. Silme geri alınamadığı için kullanıcı sonradan bakabilmelidir.
public struct CleanupRecord: Codable, Sendable, Equatable, Identifiable {
    public struct Item: Codable, Sendable, Equatable {
        public let name: String
        /// "~/Library/…" biçiminde, gerçekten silinen klasörlerin yeri.
        public let paths: [String]
        public let bytes: Int64
        public let isPartial: Bool
    }

    public let id: UUID
    public let date: Date
    public let names: [String]
    public let bytes: Int64
    /// 1.0'ın yazdığı kayıtlarda yoktur.
    public let items: [Item]?

    /// Gerçekten dosya silinmediyse kayıt oluşmaz.
    public init?(_ result: CleanupResult, date: Date = .now) {
        let cleaned = result.items.filter { !$0.cleaned.isEmpty }
        guard !cleaned.isEmpty else { return nil }
        id = UUID()
        self.date = date
        names = cleaned.map(\.part.title)
        bytes = result.expectedGain
        items = cleaned.map { item in
            Item(
                name: item.part.title, paths: item.cleaned.map { "~/" + $0.components.joined(separator: "/") },
                bytes: item.cleanedBytes, isPartial: item.outcome != .cleaned
            )
        }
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
