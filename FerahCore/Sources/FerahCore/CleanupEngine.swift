import Foundation

public enum PartOutcome: Sendable, Equatable {
    case cleaned
    /// Taramadan sonra başka bir araç silmiş; bizim açtığımız yer sayılmaz.
    case alreadyGone
    /// Denendi ama hiçbir dosya silinemedi.
    case failed(reason: String?)
    /// Bir kısmı silindi, bir kısmı duruyor.
    case partial(reason: String?)
    case blocked([Blocker])
    case refused(DeletionError)
    case checkFailed
}

public struct CleanupResult: Sendable, Equatable {
    public struct Item: Sendable, Equatable, Identifiable {
        public let part: CachePart
        public let outcome: PartOutcome
        /// Bizim sildiğimiz dosyaların kapladığı alan; taramadaki boyut değil.
        public let cleanedBytes: Int64
        /// İçinden en az bir şey silinen klasörler; atlananlar burada yoktur.
        public let cleaned: [DeletionTarget]
        public var id: String { part.id }
    }

    public let items: [Item]
    public let freeBefore: Int64?
    public let freeAfter: Int64?

    /// Tahmin değil, ölçülen boş alan farkı. Başka uygulamalar o sırada yazdıysa eksi olabilir.
    public var measuredGain: Int64? {
        freeBefore.flatMap { before in freeAfter.map { $0 - before } }
    }

    /// Başlıkta sayı ve kutlama yalnızca ekranda görünecek kadar yer açıldıysa çıkar.
    public var hasGained: Bool { (measuredGain ?? 0) >= 1 << 20 }

    public var expectedGain: Int64 {
        items.reduce(0) { $0 + $1.cleanedBytes }
    }

    public var hasRemoved: Bool {
        items.contains {
            switch $0.outcome {
            case .cleaned, .partial: true
            default: false
            }
        }
    }

    /// Onaylanan her şey gitti mi? Değilse sonuç ekranı düz "Silindi" demez.
    public var isComplete: Bool { items.allSatisfy { [.cleaned, .alreadyGone].contains($0.outcome) } }
}

/// Onay ekranında gösterilen parça. Silme, ekranda görünen bu değerle başlar.
public struct ReviewedPart: Identifiable, Equatable, Sendable {
    public let part: CachePart
    public let blockers: [Blocker]
    /// Açık uygulamalar öğrenilemediyse güvenli taraf: silinmez.
    public let checkFailed: Bool
    /// "Yeniden denetle"de klasör okunamadı veya yerinde başkası vardı; onaydaki ölçüm yine de unutulmaz.
    public var isUnavailable = false
    public var id: String { part.id }
    public var canClean: Bool { blockers.isEmpty && !checkFailed && !isUnavailable && part.isSelectable }
}

public struct CleanupEngine: Sendable {
    let home: HomeDirectory
    let inspector: any ProcessInspecting
    var checkInterval = SafeDeleter.defaultCheckInterval
    private static let queue = DispatchQueue(label: "ferah.temizlik", qos: .userInitiated)

    public init(home: HomeDirectory, inspector: any ProcessInspecting = SystemProcessInspector()) {
        self.home = home
        self.inspector = inspector
    }

    public func blockers(for kind: CacheKind, targets: [DeletionTarget]) throws -> [Blocker] {
        try BlockerFinder.blockers(
            for: kind, paths: targets.map { home.path(appending: $0.components) }, inspector: inspector
        )
    }

    /// Onaydan hemen önce boyutları yeniden ölçer ve açık uygulamaları denetler.
    /// Bu arada tamamen kaybolan parça listeden düşer.
    public func review(_ parts: [CachePart]) -> [ReviewedPart] {
        let rows = freshRows(for: parts)
        return parts.compactMap { part in Self.row(of: part, in: rows).flatMap { part.refreshed(from: $0, in: home) } }.map(checked)
    }

    /// "Yeniden denetle": yalnızca çalışan bir aracı bekleyenler (araç hâlâ yazıyordu) ve okunamayanlar yeniden ölçülür.
    /// Ötekilerin ölçümü ekrandaki gibi kalır, yoksa bu arada içlerine giren bir dosya da onaylanmış sayılırdı.
    public func recheck(_ items: [ReviewedPart]) -> [ReviewedPart] {
        let rows = freshRows(for: items.map(\.part))
        return items.compactMap { item in
            // Tamamen kaybolan parça burada da listeden düşer.
            guard let fresh = Self.row(of: item.part, in: rows).flatMap({ item.part.refreshed(from: $0, in: home) }) else { return nil }
            guard item.blockers.isEmpty, item.part.isSelectable else { return checked(fresh) }
            var result = checked(fresh.isSelectable ? fresh.keepingMeasurement(of: item.part) : item.part)
            result.isUnavailable = !fresh.isSelectable
            return result
        }
    }

    /// Yalnızca seçilen klasör değil bütün tür taranır: "daha yenisi var" ve "projesi yok" bilgileri de tazelenmeli.
    private func freshRows(for parts: [CachePart]) -> [CacheKind: CacheRow] {
        let scanner = Scanner(home: home)
        return Dictionary(uniqueKeysWithValues: Set(parts.flatMap(\.targets).map(\.kind)).map { ($0, scanner.scan($0)) })
    }

    private static func row(of part: CachePart, in rows: [CacheKind: CacheRow]) -> CacheRow? {
        part.targets.first.flatMap { rows[$0.kind] }
    }

    private func checked(_ part: CachePart) -> ReviewedPart {
        let blockers = part.targets.first.flatMap { try? self.blockers(for: $0.kind, targets: part.targets) }
        return ReviewedPart(part: part, blockers: blockers ?? [], checkFailed: blockers == nil)
    }

    /// Yalnızca kullanıcının onay ekranında gördüğü parçalarla çağrılır.
    /// `onProgress` sıradaki parçanın numarasını, son ölçüme geçilirken de parça sayısını alır.
    public func clean(
        _ parts: [CachePart], onProgress: @escaping @Sendable (Int) async -> Void = { _ in }
    ) async -> CleanupResult {
        let before = DiskSpace.current(at: home.path)
        var items: [CleanupResult.Item] = []
        for (index, part) in parts.enumerated() {
            await onProgress(index)
            items.append(await withCheckedContinuation { continuation in
                Self.queue.async {
                    continuation.resume(returning: clean(part))
                }
            })
        }
        let untouched = CleanupResult(items: items, freeBefore: before?.free, freeAfter: before?.free)
        guard untouched.hasRemoved else { return untouched }
        await onProgress(parts.count)
        let after = await DiskSpace.settled(at: home.path)
        return CleanupResult(items: items, freeBefore: before?.free, freeAfter: after?.free)
    }

    private func clean(_ part: CachePart) -> CleanupResult.Item {
        var bytes: Int64 = 0
        var cleaned: [DeletionTarget] = []
        var hasFailed = false
        var reason: String?
        func item(_ outcome: PartOutcome) -> CleanupResult.Item {
            .init(part: part, outcome: outcome, cleanedBytes: bytes, cleaned: cleaned)
        }
        /// Yarıda kalınca: daha önce bir şey silindiyse sonuç "bir kısmı silindi"dir.
        func stopped(_ outcome: PartOutcome, _ reason: String) -> CleanupResult.Item {
            item(cleaned.isEmpty ? outcome : .partial(reason: reason))
        }

        guard part.isSelectable else { return item(.refused(.path(.noAccess))) }
        for folder in part.folders {
            // Araç, onaydan sonra veya bir önceki klasör silinirken açılmış olabilir.
            guard let blockers = try? self.blockers(for: folder.target.kind, targets: [folder.target]) else {
                return stopped(.checkFailed, Self.checkFailedReason)
            }
            if let first = blockers.first { return stopped(.blocked(blockers), Self.openedReason(first)) }
            do {
                var deleter = SafeDeleter(home: home)
                deleter.checkInterval = checkInterval
                // Büyük klasörün silinmesi dakikalar sürebilir; araç bu sırada açılırsa durulur.
                deleter.interruption = {
                    guard let now = try? self.blockers(for: folder.target.kind, targets: [folder.target]) else {
                        return Self.checkFailedReason
                    }
                    return now.first.map(Self.openedReason)
                }
                let report = try deleter.delete(folder)
                bytes += report.removedBytes
                if report.removed > 0 { cleaned.append(folder.target) }
                hasFailed = hasFailed || report.failures > 0
                reason = reason ?? report.firstFailure
            } catch .path(.missing) {
                continue
            } catch {
                return stopped(.refused(error), String(localized: "the folder changed, so it was left alone"))
            }
        }
        if hasFailed { return item(cleaned.isEmpty ? .failed(reason: reason) : .partial(reason: reason)) }
        return item(cleaned.isEmpty ? .alreadyGone : .cleaned)
    }

    private static var checkFailedReason: String { String(localized: "couldn't check for open apps") }
    private static func openedReason(_ blocker: Blocker) -> String { String(localized: "\(blocker.name) was opened in the meantime") }
}
