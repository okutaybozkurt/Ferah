import Foundation

/// Diskin halkada ve yanındaki satırlarda gösterilen bölümleri. Yalnızca gösterim içindir.
public struct DiskMap: Sendable, Equatable {
    /// Tıklanabilen satırlar. Halkada ilk üçü bu sırayla durur, seçilenler boş alana bitişiktir.
    public enum Group: Sendable, Hashable, CaseIterable {
        case other, cleanable, selected, total
    }

    public enum Item: Sendable, Hashable {
        case cache(CacheKind)
        case info(InfoKind)
        /// Ferah'ın içine bakmadığı her şey.
        case rest
    }

    public struct Slice: Sendable, Hashable, Identifiable {
        public struct ID: Sendable, Hashable {
            public let group: Group
            public let item: Item
        }

        public let id: ID
        /// Diskin tamamına oranla, 0 ile 1 arasında.
        public let start: Double
        public let length: Double
        public var group: Group { id.group }
        public var item: Item { id.item }
    }

    public let slices: [Slice]
    /// "Diğer her şey"in ölçülen bölümlerden sonra kalanı.
    public let restBytes: Int64

    /// Boş bölümler de dilim sayılır (uzunluğu 0); böylece seçim değişince dilimler yok olmak yerine büyüyüp küçülür.
    public init(disk: DiskSpace, cleanable: [CacheKind: Int64], selected: [CacheKind: Int64], infos: [InfoKind: Int64]) {
        let total = Double(max(1, disk.total))
        let used = max(0, disk.total - disk.free)
        let other = max(0, used - cleanable.values.reduce(0, +))
        let infoTotal = infos.values.reduce(0, +)
        restBytes = max(0, other - infoTotal)
        // Kopyaları paylaşan dosyalar toplamı olduğundan büyük gösterebilir; o zaman paylar oranla küçültülür.
        let infoScale = infoTotal > other ? Double(other) / Double(infoTotal) : 1

        let sortedInfos = InfoKind.allCases.sorted { (infos[$0] ?? 0) > (infos[$1] ?? 0) }
        var parts: [(Slice.ID, Double)] = sortedInfos.map { (.init(group: .other, item: .info($0)), Double(infos[$0] ?? 0) * infoScale) }
        parts.append((.init(group: .other, item: .rest), Double(restBytes)))
        let kinds = CacheKind.allCases.sorted { (cleanable[$0] ?? 0) > (cleanable[$1] ?? 0) }
        for kind in kinds {
            let size = cleanable[kind] ?? 0
            parts.append((.init(group: .cleanable, item: .cache(kind)), Double(size - min(size, selected[kind] ?? 0))))
        }
        for kind in kinds {
            parts.append((.init(group: .selected, item: .cache(kind)), Double(min(cleanable[kind] ?? 0, selected[kind] ?? 0))))
        }

        var position = 0.0
        slices = parts.map { id, bytes in
            let slice = Slice(id: id, start: min(1, position / total), length: max(0, min(total - position, bytes)) / total)
            position += bytes
            return slice
        }
    }

    /// Satıra basılınca halkanın tamamına yayılacak bölüm. Temizlenebilir alan seçilenleri de içerir.
    public func range(of group: Group) -> ClosedRange<Double> {
        let members = slices.filter {
            switch group {
            case .other, .selected: $0.group == group
            case .cleanable: $0.group != .other
            case .total: true
            }
        }
        guard group != .total, let first = members.first, let last = members.last else { return 0...1 }
        return first.start...max(first.start, last.start + last.length)
    }

    /// Halkada çizilecek yay: bir bölümün tamamı ya da içindeki tek dilim.
    public struct Arc: Sendable, Equatable {
        public let group: Group
        /// Bölümün tamamıysa `nil`.
        public let item: Item?
        public let start: Double
        public let length: Double
        public let isVisible: Bool
    }

    /// Kapalı bölüm tek yay olarak çizilir ki içindeki dilimlerin ek yeri belli olmasın.
    /// Açılınca o yay solar, yerinde duran dilimler belirir.
    public func arcs(splitting focus: Group?) -> [Arc] {
        let wholes = [Group.other, .cleanable, .selected].compactMap { group -> Arc? in
            let members = slices.filter { $0.group == group }
            guard let first = members.first, let last = members.last else { return nil }
            return Arc(
                group: group, item: nil, start: first.start, length: last.start + last.length - first.start,
                isVisible: !isSplit(group, by: focus)
            )
        }
        return wholes + slices.map {
            Arc(group: $0.group, item: $0.item, start: $0.start, length: $0.length, isVisible: isSplit($0.group, by: focus))
        }
    }

    /// Temizlenebilir alan açılınca içindeki seçilenler de ayrılır.
    public func isSplit(_ group: Group, by focus: Group?) -> Bool {
        focus == group || (focus == .cleanable && group == .selected)
    }

    /// Halkada bu noktada ne var? Boş alanda `nil`.
    public func slice(at position: Double) -> Slice? {
        slices.first { $0.length > 0 && position >= $0.start && position < $0.start + $0.length }
    }
}

/// Halkanın bir bölümüne yakınlaşma. Yakınlaşma logaritmik tutulur ki hareketin hızı baştan sona eşit görünsün.
/// Yer de yakınlaşmayla çarpılı tutulur: iki değer birlikte canlandırılınca bölüm yolda yerinden kaymaz.
public struct RingLens: Sendable, Equatable {
    /// 0: diskin tamamı.
    public let zoom: Double
    public let pull: Double

    public init(zoom: Double = 0, pull: Double = 0) {
        self.zoom = zoom
        self.pull = pull
    }

    /// Bölüm yoksa ya da zaten diskin tamamıysa yakınlaşmaz.
    public init(on range: ClosedRange<Double>) {
        let width = range.upperBound - range.lowerBound
        guard width > 0, width < 1 else { self.init(); return }
        let zoom = -log(width)
        self.init(zoom: zoom, pull: zoom * range.lowerBound / (1 - width))
    }

    /// Görünen bölümün genişliği ve başlangıcı, diske oranla.
    private var width: Double { exp(-zoom) }
    private var start: Double { abs(zoom) < 1e-9 ? 0 : pull / zoom * (1 - width) }

    /// Diskteki yerin halkadaki yeri; görünmeyen bölümler 0 veya 1'de toplanır.
    public func place(_ position: Double) -> Double { min(1, max(0, (position - start) / width)) }

    /// Halkadaki noktanın diskteki yeri.
    public func position(at place: Double) -> Double { start + place * width }
}
