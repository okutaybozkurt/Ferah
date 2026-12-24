/// Listede işaretlenenler. Başta boştur; yeniden taramada hiçbir şey kendiliğinden eklenmez.
public struct Selection: Sendable, Equatable {
    public private(set) var ids: Set<String> = []
    /// Tek tek değil, öneri kartından işaretlenenler. Öneri geçerliliğini yitirirse işaretleri de kalkar.
    private var suggested: Set<String> = []

    public init() {}

    public var isEmpty: Bool { ids.isEmpty }
    public func contains(_ part: CachePart) -> Bool { ids.contains(part.id) }

    public mutating func set(_ part: CachePart, _ isOn: Bool) {
        if isOn, part.isSelectable { ids.insert(part.id) } else { ids.remove(part.id) }
        suggested.remove(part.id)
    }

    public mutating func add(_ suggestion: Suggestion) {
        let new = Set(suggestion.parts.map(\.id)).subtracting(ids)
        ids.formUnion(new)
        suggested.formUnion(new)
    }

    /// Onay ekranından önce: öneriden işaretlenip artık önerilmeyen parça onaya çıkmaz.
    public mutating func reconcile(_ items: [ReviewedPart]) -> [ReviewedPart] {
        items.filter { item in
            guard suggested.contains(item.id), item.part.advice()?.isSuitable != true else { return true }
            set(item.part, false)
            return false
        }
    }

    /// Taramadan sonra: kaybolan, yerine başkası gelen veya üyesi değişen parça seçimden düşer.
    public mutating func refresh(_ rows: some Sequence<CacheRow>) {
        let rows = Array(rows)
        ids.formIntersection(rows.flatMap(\.parts).filter(\.isSelectable).map(\.id))
        ids.subtract(suggested.subtracting(Suggestion(rows: rows).parts.map(\.id)))
        suggested.formIntersection(ids)
    }
}
