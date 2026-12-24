import FerahCore
import SwiftUI

/// Panonun sol yanı. Halka ile altındaki satırlar aynı şeyi gösterir ve ikisine de basılabilir:
/// basılan bölüm halkaya yayılır, içindekiler satırın altında açılır.
struct DiskSidebar: View {
    let model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var focus: DiskMap.Group?
    @State private var hover: Hover?
    @State private var isDrawn = false

    private enum Hover: Hashable {
        case group(DiskMap.Group)
        case item(DiskMap.Item)
    }

    private static let diameter: CGFloat = 210
    private static let lineWidth: CGFloat = 26

    var body: some View {
        VStack(spacing: 20) {
            if let disk = model.disk {
                let map = map(disk)
                dial(disk, map)
                forecast(disk)
                ScrollView {
                    legend(disk, map)
                }
                .scrollBounceBehavior(.basedOnSize)
                // Küçük pencerede altta kalan satırlar olduğu belli olsun.
                .scrollIndicatorsFlash(trigger: focus)
            } else {
                ContentUnavailableView("Couldn't read disk information", systemImage: "internaldrive")
                Spacer(minLength: 0)
            }
            if !model.history.isEmpty {
                Button {
                    model.showHistory()
                } label: {
                    Label("History", systemImage: "clock.arrow.circlepath")
                }
                .buttonStyle(.link)
                .disabled(model.isCleaning)
            }
        }
        .monospacedDigit()
        .padding(.top, 56)
        .padding(.horizontal, 14)
        .padding(.bottom, 24)
        .frame(maxHeight: .infinity)
        .background(.background.secondary)
        .onAppear { withAnimation(reduceMotion ? nil : .smooth(duration: 1.1)) { isDrawn = true } }
        // Silme ve kutlama diskin tamamında görünür.
        .onChange(of: model.isCleaning) { if model.isCleaning { show(nil) } }
        .onExitCommand { show(nil) }
    }

    private func map(_ disk: DiskSpace) -> DiskMap {
        DiskMap(
            disk: disk, cleanable: model.rows.mapValues(\.size.bytes), selected: model.highlighted,
            infos: model.infos.mapValues(\.size.bytes)
        )
    }

    /// Aynı satıra yeniden basmak kapatır. Hareket yarıdayken basılırsa o anki yerinden devam eder.
    private func show(_ group: DiskMap.Group?) {
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.55)) {
            focus = group == focus ? nil : group
        }
    }

    private func lens(_ map: DiskMap) -> RingLens {
        guard let focus, !reduceMotion else { return RingLens() }
        return RingLens(on: map.range(of: focus))
    }

    // MARK: Halka

    private func dial(_ disk: DiskSpace, _ map: DiskMap) -> some View {
        let lens = lens(map)
        let gauge = RingGauge(
            arcs: map.arcs(splitting: focus).map { arc in
                let tone = map.tone(of: arc.item, in: arc.group, focus: focus)
                let isFaded = isFaded(arc)
                return .init(
                    id: [AnyHashable(arc.group), AnyHashable(arc.item)],
                    start: isDrawn ? arc.start : 0, length: isDrawn ? arc.length : 0,
                    isTinted: tone.isTinted, opacity: arc.isVisible ? tone.opacity * (isFaded ? 0.3 : 1) : 0,
                    isRaised: hover != nil && !isFaded, pulses: arc.group == .selected
                )
            },
            lens: lens, lineWidth: Self.lineWidth, isBusy: model.isCleaning
        )
        return CelebratingRing(
            gauge: gauge, diameter: Self.diameter, opened: openedRange(disk), trigger: model.celebrations
        ) {
            center(disk, map)
        }
        .contentShape(.circle)
        .onContinuousHover { phase in
            guard case .active(let point) = phase, let slice = slice(at: point, map, lens) else { return setHover(nil) }
            setHover(map.isSplit(slice.group, by: focus) ? .item(slice.item) : .group(slice.group))
        }
        .gesture(SpatialTapGesture().onEnded { tap in
            guard !model.isCleaning else { return }
            guard let slice = slice(at: tap.location, map, lens) else { return show(nil) }
            if map.isSplit(slice.group, by: focus) { reveal(slice.item) } else { show(slice.group) }
        })
        .animation(.smooth(duration: 0.9), value: disk)
        .animation(.smooth(duration: 0.4), value: model.highlighted)
        .animation(.smooth(duration: 0.9), value: model.cleanable)
        .animation(.smooth(duration: 0.25), value: hover)
    }

    private func isFaded(_ arc: DiskMap.Arc) -> Bool {
        switch hover {
        case nil, .group(.total): false
        case .group(.cleanable): arc.group == .other
        case .group(let group): arc.group != group
        case .item(let item): arc.item != item
        }
    }

    private func slice(at point: CGPoint, _ map: DiskMap, _ lens: RingLens) -> DiskMap.Slice? {
        let radius = Self.diameter / 2
        let x = point.x - radius, y = point.y - radius
        guard (radius - Self.lineWidth - 6...radius + 6).contains(hypot(x, y)) else { return nil }
        let turn = atan2(x, -y) / (2 * .pi)
        return map.slice(at: lens.position(at: turn < 0 ? turn + 1 : turn))
    }

    private func setHover(_ new: Hover?) { if hover != new { hover = new } }

    /// Fare yan satıra geçince yeni satırın "geldi" haberi eskisinin "gitti" haberinden önce gelebilir.
    private func rowHover(_ row: Hover, _ isInside: Bool) {
        if isInside { setHover(row) } else if hover == row { hover = nil }
    }

    private func openedRange(_ disk: DiskSpace) -> ClosedRange<Double> {
        guard case .result(let result) = model.screen, let gain = result.measuredGain else { return 0...1 }
        return Breeze.range(usedFraction: disk.usedFraction, gain: gain, total: disk.total)
    }

    /// Ortadaki sayı, üzerine gelinen ya da açılan bölümü söyler; ikisi de yoksa boş alanı.
    private func center(_ disk: DiskSpace, _ map: DiskMap) -> some View {
        let (bytes, text, title): (Int64, String, String) = switch hover ?? focus.map(Hover.group) {
        case .item(let item): (size(of: item, map), SizeText.string(size(of: item, map)), item.title)
        case .group(let group): (size(of: group, disk) ?? 0, sizeText(of: group, disk), group.title.lowercased(with: .current))
        case nil: (disk.free, SizeText.string(disk.free), String(localized: "free"))
        }
        let isFree = hover == nil && focus == nil
        return VStack(spacing: 0) {
            Text(text)
                .font(.system(size: 34, weight: .semibold, design: .rounded))
                .foregroundStyle(isFree && model.isLow ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
                .contentTransition(.numericText(value: Double(bytes)))
                .lineLimit(1).minimumScaleFactor(0.5)
            Text(title)
                .font(isFree ? .title3 : .callout).foregroundStyle(.secondary)
                .multilineTextAlignment(.center).lineLimit(2)
                .contentTransition(.opacity)
        }
        .frame(width: 138)
        .accessibilityElement(children: .combine)
    }

    // MARK: Satırlar

    /// Seçim yapılınca ne kazanılacağı silmeden önce görünür.
    private func forecast(_ disk: DiskSpace) -> some View {
        Text(message(disk))
            .font(.callout)
            .foregroundStyle(model.highlightedBytes > 0 ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            .multilineTextAlignment(.center)
            .frame(height: 36, alignment: .top)
    }

    private func message(_ disk: DiskSpace) -> String {
        if case .result(let result) = model.screen {
            guard result.hasGained, let gain = result.measuredGain else { return "" }
            return String(localized: "Your Mac has \(SizeText.string(gain)) more room to breathe")
        }
        if model.highlightedBytes > 0 {
            return String(localized: "About \(SizeText.string(disk.free + model.highlightedBytes)) free after cleaning")
        }
        return model.screen == .list ? String(localized: "Pick something on the right to make room") : ""
    }

    private func legend(_ disk: DiskSpace, _ map: DiskMap) -> some View {
        VStack(spacing: 2) {
            ForEach(DiskMap.Group.allCases, id: \.self) { group in
                let isOpen = focus == group
                Button { show(group) } label: {
                    HStack(spacing: 8) {
                        Circle().fill(group.dot).frame(width: 9, height: 9).accessibilityHidden(true)
                        Text(group.title)
                        Spacer()
                        Text(sizeText(of: group, disk)).foregroundStyle(.secondary)
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
                            .rotationEffect(.degrees(isOpen ? 90 : 0))
                            .accessibilityHidden(true)
                    }
                }
                .buttonStyle(RowButtonStyle(isOpen: isOpen))
                .onHover { rowHover(.group(group), $0) }
                .accessibilityElement(children: .combine)
                .accessibilityHint(isOpen ? "Hides the contents" : "Shows the contents")
                // Kırpma, açılan satırların alttakilerin üstüne binmesini önler.
                VStack(spacing: 0) {
                    if isOpen { contents(of: group, disk, map).padding(.bottom, 6) }
                }
                .frame(maxWidth: .infinity)
                .clipped()
            }
        }
        .font(.callout)
        .disabled(model.isCleaning)
    }

    private func contents(of group: DiskMap.Group, _ disk: DiskSpace, _ map: DiskMap) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            let items = items(of: group, map)
            ForEach(Array(items.enumerated()), id: \.element) { index, item in
                Button { reveal(item) } label: {
                    HStack(spacing: 8) {
                        dot(for: item, in: group, map).frame(width: 7, height: 7).accessibilityHidden(true)
                        Text(item.title).lineLimit(1)
                        Spacer()
                        Text(SizeText.string(size(of: item, map, in: group))).foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(RowButtonStyle())
                .disabled(item == .rest)
                .onHover { rowHover(.item(item), $0) }
                .help(item == .rest ? "" : "Show in list")
                .accessibilityElement(children: .combine)
                .transition(entrance(index))
            }
            if let note = note(group, disk, isEmpty: items.isEmpty) {
                Text(note)
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .transition(entrance(items.count))
            }
        }
        .font(.caption)
        .padding(.leading, 12)
    }

    /// Satırlar sırayla, açıldıkları yerden iner; kapanırken beklemeden kaybolur.
    private func entrance(_ index: Int) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(y: -10))
                .animation(.smooth(duration: 0.35).delay(0.05 + 0.03 * Double(index))),
            removal: .opacity.animation(.easeOut(duration: 0.12))
        )
    }

    private func items(of group: DiskMap.Group, _ map: DiskMap) -> [DiskMap.Item] {
        switch group {
        case .cleanable: model.order.filter { (model.rows[$0]?.size.bytes ?? 0) > 0 }.map { .cache($0) }
        case .selected: model.order.filter { (model.highlighted[$0] ?? 0) > 0 }.map { .cache($0) }
        case .other: map.slices.filter { $0.group == .other && ($0.length > 0 || $0.item == .rest) }.map(\.item)
        case .total: []
        }
    }

    private func note(_ group: DiskMap.Group, _ disk: DiskSpace, isEmpty: Bool) -> String? {
        switch group {
        case .cleanable:
            if !model.unreadableKinds.isEmpty {
                String(localized: "Couldn't be read, so not counted in full: \(model.unreadableKinds.map(\.definition.name).formatted()).")
            } else {
                model.hasScanned && model.visibleRows.isEmpty ? String(localized: "All known caches are empty.") : nil
            }
        case .selected: isEmpty ? String(localized: "Check a cache on the right and it shows up here.") : nil
        case .other: String(localized: "Ferah doesn't delete these.")
        case .total: String(localized: "\(SizeText.string(disk.total - disk.free)) used, \(SizeText.string(disk.free)) free.")
        }
    }

    private func dot(for item: DiskMap.Item, in group: DiskMap.Group, _ map: DiskMap) -> some View {
        // Bir kısmı seçilmiş önbellek, halkada olduğu gibi seçili rengiyle görünür.
        let slice = map.slices.last { $0.item == item && $0.length > 0 && map.isSplit($0.group, by: group) }
        let tone = slice.map { map.tone(of: $0.item, in: $0.group, focus: group) } ?? .init(isTinted: false, opacity: 0.3)
        return Circle().fill(tone.color).opacity(tone.opacity)
    }

    private func reveal(_ item: DiskMap.Item) {
        withAnimation(.smooth(duration: 0.3)) {
            switch item {
            case .cache(let kind): model.reveal(.cache(kind))
            case .info: model.reveal(.infos)
            case .rest: break
            }
        }
    }

    // MARK: Boyutlar

    private func size(of group: DiskMap.Group, _ disk: DiskSpace) -> Int64? {
        switch group {
        case .other: max(0, disk.total - disk.free - model.cleanable)
        case .cleanable: model.hasScanned ? model.cleanable : nil
        case .selected: model.highlightedBytes
        case .total: disk.total
        }
    }

    private func sizeText(of group: DiskMap.Group, _ disk: DiskSpace) -> String {
        guard let bytes = size(of: group, disk) else { return String(localized: "Measuring") }
        return group == .cleanable ? model.cleanableSize.text : SizeText.string(bytes)
    }

    private func size(of item: DiskMap.Item, _ map: DiskMap, in group: DiskMap.Group? = nil) -> Int64 {
        switch item {
        case .cache(let kind):
            (group ?? focus) == .selected ? model.highlighted[kind] ?? 0 : model.rows[kind]?.size.bytes ?? 0
        case .info(let kind): model.infos[kind]?.size.bytes ?? 0
        case .rest: map.restBytes
        }
    }
}

/// Üzerine gelince belli olan, basınca hemen tepki veren satır.
private struct RowButtonStyle: ButtonStyle {
    var isOpen = false

    func makeBody(configuration: Configuration) -> some View { Row(configuration: configuration, isOpen: isOpen) }

    private struct Row: View {
        let configuration: Configuration
        let isOpen: Bool
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(.primary.opacity(fill), in: .rect(cornerRadius: 7))
                .contentShape(.rect(cornerRadius: 7))
                .scaleEffect(configuration.isPressed ? 0.98 : 1)
                .animation(.smooth(duration: 0.15), value: isHovered)
                .animation(configuration.isPressed ? nil : .smooth(duration: 0.2), value: configuration.isPressed)
                .onHover { isHovered = $0 }
        }

        private var fill: Double {
            guard isEnabled else { return 0 }
            return configuration.isPressed ? 0.12 : isHovered ? 0.07 : isOpen ? 0.04 : 0
        }
    }
}

struct RingTone {
    let isTinted: Bool
    let opacity: Double
    var color: AnyShapeStyle { isTinted ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary) }
}

private extension DiskMap {
    /// Yakınlaşılan bölümün dilimleri büyükten küçüğe açılan tonlarla ayrılır.
    func tone(of item: Item?, in group: Group, focus: Group?) -> RingTone {
        let base: RingTone = switch group {
        case .other: RingTone(isTinted: false, opacity: 1)
        case .cleanable: RingTone(isTinted: true, opacity: 0.45)
        case .selected, .total: RingTone(isTinted: true, opacity: 1)
        }
        // Seçilenler temizlenebilir alan açıkken de tam renginde kalır, seçilmeyenlerden kolay ayrılır.
        guard focus == group, let item else { return base }
        let rank = slices.filter { $0.group == group && $0.length > 0 }.firstIndex { $0.item == item } ?? 0
        let steps = group == .selected ? [1, 0.82, 0.68, 0.57, 0.48, 0.4, 0.34] : [0.56, 0.47, 0.39, 0.32, 0.26, 0.21, 0.17]
        return RingTone(isTinted: base.isTinted, opacity: steps[min(rank, steps.count - 1)])
    }
}

private extension DiskMap.Group {
    var title: String {
        switch self {
        case .other: String(localized: "Everything else")
        case .cleanable: String(localized: "Can be cleaned")
        case .selected: String(localized: "Selected")
        case .total: String(localized: "Whole disk")
        }
    }

    var dot: AnyShapeStyle {
        switch self {
        case .other: AnyShapeStyle(.secondary)
        case .cleanable: AnyShapeStyle(.tint.opacity(0.45))
        case .selected: AnyShapeStyle(.tint)
        case .total: AnyShapeStyle(.clear)
        }
    }
}

private extension DiskMap.Item {
    var title: String {
        switch self {
        case .cache(let kind): kind.definition.name
        case .info(let kind): kind.definition.name
        case .rest: String(localized: "Apps, files, macOS")
        }
    }
}

extension Breeze {
    /// Küçük kazançlarda da esinti görülebilsin diye en az halkanın sekizde biri kadar bir bölüm.
    static func range(usedFraction: Double, gain: Int64, total: Int64) -> ClosedRange<Double> {
        let share = max(0.12, Double(max(0, gain)) / Double(max(1, total)))
        return usedFraction...(usedFraction + share)
    }
}
