import Foundation

/// Silmeye en uygun parçalar: kimsenin yeniden oluşturmayacağı, bu yüzden açtığı yer kalıcı olanlar.
/// Hiçbir zaman kendiliğinden seçilmez; kullanıcı isterse tek dokunuşla işaretler, sonra yine onaylar.
public struct Suggestion: Sendable, Equatable {
    public struct Group: Sendable, Equatable, Identifiable {
        public let advice: CleaningAdvice
        public let bytes: Int64
        public var id: CleaningAdvice { advice }
    }

    public let parts: [CachePart]
    public let groups: [Group]
    public var bytes: Int64 { groups.reduce(0) { $0 + $1.bytes } }

    public init(rows: some Sequence<CacheRow>, now: Date = .now) {
        let suitable = rows.flatMap(\.parts).filter { $0.isSelectable && $0.advice(now: now)?.isSuitable == true }
        parts = suitable
        groups = CleaningAdvice.allCases.compactMap { advice in
            let bytes = suitable.filter { $0.advice(now: now) == advice }.reduce(0) { $0 + $1.size.bytes }
            return bytes > 0 ? Group(advice: advice, bytes: bytes) : nil
        }
    }
}

/// "iPhone18,3 27.2.1 (24B156)" adındaki cihaz modeli ve iOS sürümü. Modeli yazmayan eski adlar tanınmaz.
struct DeviceVersion {
    let model: String
    let version: [Int]

    init?(folder: String) {
        guard let match = folder.wholeMatch(of: /([A-Za-z]+[0-9]+,[0-9]+) ([0-9]+(?:\.[0-9]+)*) \([0-9A-Za-z]+\)(.*)/) else { return nil }
        model = String(match.1 + match.3)
        var numbers = match.2.split(separator: ".").compactMap { Int($0) }
        // 27.2 ile 27.2.0 aynı sürümdür.
        while numbers.count > 1, numbers.last == 0 { numbers.removeLast() }
        version = numbers
    }

    /// Aynı sürümün beta ve son hali (yalnızca derleme numarası farklı) birbirinden eski sayılmaz.
    func isOlder(than other: DeviceVersion) -> Bool {
        model == other.model && version.lexicographicallyPrecedes(other.version)
    }
}
