import FerahCore
import SwiftUI

struct ResultScreen: View {
    let model: AppModel
    let result: CleanupResult
    @Environment(\.isDashboard) private var isDashboard
    @State private var hasSettled = false

    var body: some View {
        Page {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.title2.weight(.semibold))
                if result.hasRemoved, let before = result.freeBefore, let after = result.freeAfter {
                    Text("Free space: \(SizeText.string(before)) before, \(SizeText.string(after)) now")
                        .foregroundStyle(.secondary)
                }
            }
            .monospacedDigit()
        } content: {
            VStack(alignment: .leading, spacing: 12) {
                // Panoda aynı kutlama soldaki büyük halkada olur.
                if !isDashboard, result.hasRemoved { dial.frame(maxWidth: .infinity).padding(.vertical, 34) }
                if let note { Notice(text: note, symbol: "info.circle", tint: .blue) }
                ForEach(result.items) { item in
                    let status = status(item.outcome)
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(item.part.title).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                if item.cleanedBytes > 0 {
                                    Text(SizeText.string(item.cleanedBytes)).foregroundStyle(.secondary).monospacedDigit()
                                }
                            }
                            Text(status.text).font(.callout).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    } icon: {
                        Image(systemName: status.symbol).foregroundStyle(status.color)
                    }
                }
            }
        } footer: {
            HStack {
                Spacer()
                Button("OK") { model.showList() }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
        }
    }

    @ViewBuilder private var dial: some View {
        if let disk = model.disk, let before = result.freeBefore, let after = result.freeAfter, disk.total > 0 {
            let free = hasSettled ? after : before
            let most = Double(max(before, after)) / Double(disk.total)
            CelebratingRing(
                gauge: RingGauge(
                    arcs: [
                        .init(id: "kalan", start: 0, length: 1 - most, isTinted: false),
                        .init(id: "silinen", start: 1 - most, length: most - Double(free) / Double(disk.total), isTinted: true),
                    ],
                    lineWidth: 18
                ),
                diameter: 140,
                opened: Breeze.range(usedFraction: disk.usedFraction, gain: after - before, total: disk.total),
                trigger: 0, celebratesOnAppear: result.hasGained
            ) {
                VStack(spacing: 0) {
                    Text(SizeText.string(free)).font(.system(.title2, design: .rounded, weight: .semibold))
                        .contentTransition(.numericText(value: Double(free)))
                    Text("free").foregroundStyle(.secondary)
                }
                .monospacedDigit()
            }
            .onAppear { withAnimation(.smooth(duration: 1)) { hasSettled = true } }
        }
    }

    private var title: LocalizedStringKey {
        guard result.hasRemoved else { return "Nothing was deleted" }
        guard let gain = result.measuredGain else {
            return result.isComplete
                ? "Deleted, but the space gained couldn't be measured"
                : "Partly deleted, but the space gained couldn't be measured"
        }
        if gain > 0 {
            let text = SizeText.string(gain)
            return result.isComplete ? "\(text) freed up" : "\(text) freed up, but not everything was deleted"
        }
        return result.isComplete ? "Deleted, but free space didn't grow" : "Partly deleted, but free space didn't grow"
    }

    /// Ölçülen fark silinen boyuttan belirgin ayrıysa nedeni söylenir, sayı güzelleştirilmez.
    private var note: LocalizedStringKey? {
        guard let gain = result.measuredGain, abs(gain - result.expectedGain) > 100 << 20 else { return nil }
        let deleted = SizeText.string(result.expectedGain)
        if Double(gain) < Double(result.expectedGain) * 0.8 {
            return """
                Ferah deleted \(deleted), but free space grew by less. A Time Machine backup may be holding on to the \
                space for a while, or another app used some of it in the meantime.
                """
        }
        if Double(gain) > Double(result.expectedGain) * 1.2 {
            return "Ferah deleted \(deleted). Other apps freed the rest in the meantime."
        }
        return nil
    }

    private func status(_ outcome: PartOutcome) -> (text: String, symbol: String, color: Color) {
        switch outcome {
        case .cleaned:
            (String(localized: "Deleted"), "checkmark.circle.fill", .green)
        case .alreadyGone:
            (String(localized: "Already gone"), "checkmark.circle", .secondary)
        case .failed(let reason):
            (String(localized: "Couldn't be deleted.") + (reason.map { " (\($0))" } ?? ""), "xmark.circle.fill", .red)
        case .partial(let reason):
            (String(localized: "Partly deleted, the rest is still there.") + (reason.map { " (\($0))" } ?? ""),
             "exclamationmark.circle.fill", .orange)
        case .blocked(let blockers):
            (String(localized: "Left alone. Still running: \(blockers.map(\.name).formatted())."), "pause.circle.fill", .orange)
        case .checkFailed:
            (String(localized: "Left alone: couldn't check for open apps."), "pause.circle.fill", .orange)
        case .refused(.developmentBuild):
            (String(localized: "Left alone: a development build only deletes inside the test folder."), "lock.circle.fill", .orange)
        case .refused(.path(.noAccess)), .refused(.notOwned):
            (String(localized: "Left alone: you don't have permission for this folder."), "lock.circle.fill", .orange)
        case .refused:
            (String(localized: "Left alone: the folder changed after the scan. You can rescan and try again."), "lock.circle.fill", .orange)
        }
    }
}
