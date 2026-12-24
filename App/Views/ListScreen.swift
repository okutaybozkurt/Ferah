import AppKit
import FerahCore
import SwiftUI

struct ListScreen: View {
    let model: AppModel
    @Environment(\.isDashboard) private var isDashboard

    var body: some View {
        ScrollViewReader { proxy in
            page.task(id: model.spotlight) {
                guard let spotlight = model.spotlight else { return }
                // Önce satır açılsın ki kayacağı yer belli olsun.
                try? await Task.sleep(for: .milliseconds(60))
                guard !Task.isCancelled else { return }
                withAnimation(.smooth(duration: 0.45)) { proxy.scrollTo(spotlight.place, anchor: .top) }
                try? await Task.sleep(for: .seconds(1.3))
                if !Task.isCancelled { model.endSpotlight() }
            }
        }
    }

    private var page: some View {
        Page {
            if isDashboard { DashboardListHeader(model: model) } else { DiskHeader(model: model) }
        } content: {
            VStack(alignment: .leading, spacing: 16) {
                if model.hasScanned, model.visibleRows.isEmpty {
                    ContentUnavailableView(
                        "Nothing to Clean", systemImage: "checkmark.circle",
                        description: Text("All known caches are empty.")
                    )
                }
                if model.hasScanned { SuggestionCard(model: model) }
                ForEach(model.visibleRows, id: \.self) { kind in
                    CacheRowView(model: model, kind: kind)
                        .place(.cache(kind), spotlight: model.spotlight)
                }
                if !model.emptyKinds.isEmpty, !model.visibleRows.isEmpty {
                    Text("Already empty: \(model.emptyKinds.map(\.definition.name).formatted())")
                        .font(.caption).foregroundStyle(.secondary)
                }
                InfoSection(model: model)
                    .place(.infos, spotlight: model.spotlight)
            }
        } footer: {
            ListFooter(model: model)
        }
    }
}

private extension View {
    /// Soldan seçilince kaydırılan yer; nerede olduğu bir an renkle gösterilir.
    func place(_ place: AppModel.ListPlace, spotlight: AppModel.Spotlight?) -> some View {
        let isOn = spotlight?.place == place
        return padding(8)
            .background(.tint.opacity(isOn ? 0.13 : 0), in: .rect(cornerRadius: 10))
            .animation(isOn ? .smooth(duration: 0.25) : .easeOut(duration: 0.7), value: isOn)
            // Kaydırınca satır üst kenara yapışmasın.
            .padding(.vertical, 6).id(place).padding(.vertical, -6)
            .padding(-8)
    }
}

private extension AppModel {
    var cleanableTitle: LocalizedStringKey {
        guard hasScanned else { return "Measuring what can be cleaned" }
        let text = SizeText.string(cleanable)
        guard !unreadableKinds.isEmpty else { return "\(text) can be cleaned" }
        return cleanable > 0 ? "At least \(text) can be cleaned" : "Some caches couldn't be read"
    }
}

private struct DashboardListHeader: View {
    let model: AppModel

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text(model.cleanableTitle)
                    .font(.title2.weight(.semibold)).monospacedDigit()
                Text("Nothing is deleted until you select it and confirm.").foregroundStyle(.secondary)
            }
            Spacer()
            if model.isMeasuringCaches { ProgressView().controlSize(.small) }
        }
    }
}

private struct DiskHeader: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let disk = model.disk {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(SizeText.string(disk.free)) free")
                        .font(.system(.title, design: .rounded, weight: .semibold))
                        .foregroundStyle(model.isLow ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
                    Spacer()
                    Text("\(SizeText.string(disk.total)) total").foregroundStyle(.secondary)
                }
                .monospacedDigit()
                DiskBar(disk: disk, cleanable: model.cleanable)
            } else {
                Text("Couldn't read disk information").font(.headline)
            }
            HStack(spacing: 6) {
                Circle().fill(.tint).frame(width: 8, height: 8).accessibilityHidden(true)
                Text(model.cleanableTitle)
                    .fontWeight(.medium).monospacedDigit()
                Spacer()
                if model.isMeasuringCaches { ProgressView().controlSize(.small) }
            }
        }
    }
}

/// Dolu alanın içinde temizlenebilir pay ayrı renkte görünür.
private struct DiskBar: View {
    let disk: DiskSpace
    let cleanable: Int64

    var body: some View {
        GeometryReader { geometry in
            let used = geometry.size.width * disk.usedFraction
            let share = disk.total > 0 ? Double(cleanable) / Double(disk.total) : 0
            let tinted = min(used, geometry.size.width * share)
            HStack(spacing: 0) {
                Rectangle().fill(.secondary).frame(width: used - tinted)
                Rectangle().fill(.tint).frame(width: tinted)
                Rectangle().fill(.quaternary)
            }
            .clipShape(.capsule)
        }
        .frame(height: 10)
        .accessibilityElement()
        .accessibilityLabel("Disk \(Int(disk.usedFraction * 100)) percent full")
    }
}

/// "Hangisini silmeliyim?" sorusunun yanıtı. Yalnızca işaretler; silmek için yine onay gerekir.
private struct SuggestionCard: View {
    let model: AppModel

    var body: some View {
        let suggestion = model.suggestion
        // Birkaç megabaytlık öneri dikkat dağıtır.
        if suggestion.bytes >= 100 << 20 {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("You probably don't need \(SizeText.string(suggestion.bytes)) of this").fontWeight(.semibold)
                    Spacer()
                    if model.isSuggestionSelected {
                        Label("All selected", systemImage: "checkmark").foregroundStyle(.secondary)
                    } else {
                        Button("Select") { withAnimation(.smooth(duration: 0.3)) { model.selectSuggestion() } }
                    }
                }
                ForEach(suggestion.groups) { group in
                    HStack(alignment: .firstTextBaseline) {
                        Text(title(group.advice))
                        Spacer()
                        Text(SizeText.string(group.bytes))
                    }
                    .font(.callout).foregroundStyle(.secondary)
                }
            }
            .monospacedDigit()
            .padding(12)
            .background(.tint.opacity(0.1), in: .rect(cornerRadius: 10))
        }
    }

    private func title(_ advice: CleaningAdvice) -> LocalizedStringKey {
        switch advice {
        case .leftover: "Project folders that are no longer there"
        case .superseded: "Older iOS versions of the same model"
        case .unused: "Projects not opened for over a month"
        case .inUse: ""
        }
    }
}

private struct CacheRowView: View {
    let model: AppModel
    let kind: CacheKind

    var body: some View {
        let row = model.rows[kind]
        let parts = row?.parts ?? []
        let isExpanded = model.expanded.contains(kind)
        VStack(alignment: .leading, spacing: 8) {
            if !parts.contains(where: \.isSelectable) {
                // Seçilecek bir şey yoksa kutu da gösterilmez.
                label(row).padding(.leading, 21)
            } else {
                Toggle(sources: parts.filter(\.isSelectable).map(binding), isOn: \.self) { label(row) }.toggleStyle(.checkbox)
            }
            if row?.state == .measured, !parts.isEmpty {
                Button {
                    withAnimation(.smooth(duration: 0.3)) { model.expanded.formSymmetricDifference([kind]) }
                } label: {
                    Label {
                        Text(isExpanded ? "Hide" : parts.count > 1 ? "\(parts.count) items and details" : "Details")
                    } icon: {
                        Image(systemName: "chevron.right").rotationEffect(.degrees(isExpanded ? 90 : 0))
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain).font(.callout).foregroundStyle(.tint)
                .padding(.leading, 57)
                if isExpanded {
                    VStack(alignment: .leading, spacing: 10) {
                        if kind.definition.layout == .perFolder { ForEach(parts) { PartRow(model: model, part: $0, isOn: binding($0)) } }
                        FactList(
                            definition: kind.definition,
                            showsKept: !parts.contains { $0.isProjectInCache || !$0.containedProjects.isEmpty }
                        )
                        FolderLink(model: model, kind: kind)
                    }
                    .padding(.leading, 57)
                    .transition(.opacity)
                }
            }
        }
    }

    private func label(_ row: CacheRow?) -> some View {
        RowLabel(
            symbol: kind.definition.symbol, name: kind.definition.name, size: sizeText(row), explanation: explanation(row)
        ) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    if let activity = row?.lastActivity { Text(activity.text) }
                    if let tools = model.openTools[kind], !tools.isEmpty {
                        Text("Running: \(tools.map(\.name).formatted())").foregroundStyle(.orange)
                    }
                }
                if let orphaned = row?.orphanedBytes, orphaned > 0 {
                    Text("\(SizeText.string(orphaned)) from project folders that are no longer there").foregroundStyle(.green)
                }
                if let unknown = row?.unrecognized, !unknown.isEmpty {
                    Text("Not recognized, so it stays: \(unknown.formatted())")
                        .fixedSize(horizontal: false, vertical: true)
                }
                if row?.state == .noAccess { AccessButton() }
            }
            .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func binding(_ part: CachePart) -> Binding<Bool> {
        Binding { model.isSelected(part) } set: { model.setSelected(part, $0) }
    }

    private func sizeText(_ row: CacheRow?) -> String {
        guard let row else { return String(localized: "Measuring") }
        return switch row.state {
        case .measured: row.size.text
        case .noAccess: String(localized: "No access")
        case .redirected: String(localized: "Left alone")
        case .failed: String(localized: "Couldn't read")
        case .empty: String(localized: "Empty")
        }
    }

    private func explanation(_ row: CacheRow?) -> String {
        switch row?.state {
        case .redirected: String(localized: "This folder points somewhere else. For safety, it won't be deleted.")
        case .noAccess: String(localized: "macOS doesn't let Ferah read this folder.")
        case .failed: String(localized: "Something went wrong while reading this folder. Try rescanning.")
        default: kind.definition.explanation
        }
    }
}

private struct PartRow: View {
    let model: AppModel
    let part: CachePart
    @Binding var isOn: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            toggle
            if isOn {
                VStack(alignment: .leading, spacing: 8) {
                    if part.contents.count > 1 { ContentList(part: part) }
                    FinderButton(urls: model.folderURLs(part))
                }
                .padding(.leading, 25).padding(.bottom, 8)
                .transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.25), value: isOn)
    }

    private var toggle: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(part.title).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(part.size.text).monospacedDigit()
                }
                let advice = part.advice()
                if let detail = part.detail, !part.isOrphan {
                    Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                if let activity = part.lastActivity {
                    Text(activity.text).font(.caption).foregroundStyle(.secondary)
                }
                ContainedProjects(part: part)
                // Silmeye uygun olan seçmeden önce, uygun olmayan seçilince söylenir.
                if let advice, advice != .inUse || isOn { AdviceText(advice: advice).font(.caption) }
            }
            .padding(.leading, 4)
            .contentShape(.rect)
        }
        .toggleStyle(.checkbox)
        .disabled(!part.isSelectable)
        .help(part.detail ?? part.title)
    }
}

private struct RowLabel<Extra: View>: View {
    let symbol: String
    let name: String
    let size: String
    let explanation: String
    @ViewBuilder let extra: Extra

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol)
                .font(.title3).foregroundStyle(.secondary)
                .frame(width: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(name).fontWeight(.semibold)
                    Spacer()
                    Text(size).fontWeight(.semibold).monospacedDigit()
                }
                Text(explanation)
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                extra
            }
        }
        .padding(.leading, 4)
        .contentShape(.rect)
    }
}

private struct InfoSection: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Divider()
            VStack(alignment: .leading, spacing: 2) {
                Text("For your information").font(.headline)
                Text("These may hold real data, so they can't be deleted here.").font(.callout).foregroundStyle(.secondary)
            }
            ForEach(InfoKind.allCases, id: \.self) { kind in
                let row = model.infos[kind]
                let definition = kind.definition
                if row?.state != .empty {
                    RowLabel(
                        symbol: definition.symbol, name: definition.name, size: sizeText(row),
                        explanation: row?.state == .noAccess
                            ? String(localized: "macOS doesn't let Ferah read this folder.") : definition.warning
                    ) {
                        if row?.state == .noAccess {
                            AccessButton()
                        } else {
                            Text("Manage in \(definition.whereToManage)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func sizeText(_ row: InfoRow?) -> String {
        guard let row else { return String(localized: "Measuring") }
        return switch row.state {
        case .measured: row.size.text
        case .noAccess: String(localized: "No access")
        case .redirected: String(localized: "Elsewhere")
        case .failed: String(localized: "Couldn't read")
        case .empty: String(localized: "Empty")
        }
    }
}

private struct AccessButton: View {
    var body: some View {
        Button("Allow in System Settings") {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
        }
        .controlSize(.small)
    }
}

private struct ListFooter: View {
    let model: AppModel
    @Environment(\.isDashboard) private var isDashboard

    var body: some View {
        HStack(spacing: 12) {
            if model.selection.isEmpty {
                Text(model.lastScan.map { "Last scan \($0.formatted(date: .omitted, time: .shortened))" } ?? "Scanning")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Rescan", systemImage: "arrow.clockwise") { Task { await model.scanAll() } }
                    .disabled(model.isMeasuringCaches || model.isMeasuringInfos)
                    .help("Rescan")
                if !isDashboard {
                    Button("Open Dashboard", systemImage: "macwindow") { model.openDashboard() }.help("Open Dashboard")
                }
                Button("Settings", systemImage: "gearshape") { model.showSettings() }
                    .help("Settings")
            } else {
                Text("\(SizeText.string(model.selectedBytes)) selected").fontWeight(.medium)
                Spacer()
                Button("Clean…") { Task { await model.askForConfirmation() } }
                    .buttonStyle(.borderedProminent)
                    .labelStyle(.titleOnly)
                    .disabled(model.isMeasuringCaches)
            }
        }
        .monospacedDigit()
        .labelStyle(.iconOnly)
        .controlSize(.large)
        .frame(height: 28)
    }
}
