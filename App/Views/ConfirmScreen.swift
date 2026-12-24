import FerahCore
import SwiftUI

struct ConfirmScreen: View {
    let model: AppModel

    var body: some View {
        let items = model.confirmItems
        let ready = items?.filter(\.canClean) ?? []
        let waiting = items?.filter { !$0.canClean } ?? []
        let size = FolderSize(
            bytes: ready.reduce(0) { $0 + $1.part.size.bytes }, unreadable: ready.reduce(0) { $0 + $1.part.size.unreadable }
        )
        let files = ready.reduce(0) { $0 + $1.part.size.files }

        Page {
            VStack(alignment: .leading, spacing: 4) {
                Text(title(items, hasReady: !ready.isEmpty, size: size)).font(.title2.weight(.semibold))
                if !ready.isEmpty {
                    Text("\(SizeText.files(files)) will be permanently deleted. This skips the Trash and can't be undone.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        } content: {
            if items == nil {
                HStack { ProgressView().controlSize(.small); Text("Checking sizes and open apps").foregroundStyle(.secondary) }
            } else {
                VStack(alignment: .leading, spacing: 18) {
                    if !ready.isEmpty { LossSummary(parts: ready.map(\.part)) }
                    if !waiting.isEmpty { WaitingSection(items: waiting) { Task { await model.recheckConfirmation() } } }
                    ForEach(groups(ready), id: \.kind) { group in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(group.kind.definition.name).fontWeight(.semibold)
                                Spacer()
                                Text(SizeText.string(group.items.reduce(0) { $0 + $1.part.size.bytes })).fontWeight(.semibold)
                            }
                            let hasContents = group.kind.definition.contents.count > 1
                            ForEach(group.items) { item in
                                ConfirmedPart(
                                    model: model, part: item.part, showsName: group.kind.definition.layout == .perFolder, showsContents: hasContents
                                )
                            }
                            // Önbelleğin içinde duran bir proje varsa "kaynak kodun kalır" denemez.
                            if !group.items.contains(where: { $0.part.isProjectInCache || !$0.part.containedProjects.isEmpty }) {
                                FactList(definition: group.kind.definition, showsOnlyKept: hasContents).padding(.top, 2)
                            }
                            FolderLink(model: model, kind: group.kind)
                        }
                    }
                }
                .monospacedDigit()
            }
        } footer: {
            HStack {
                Button("Cancel", role: .cancel) { model.showList() }.keyboardShortcut(.cancelAction)
                Spacer()
                HoldButton(title: "Hold to Clean") { Task { await model.cleanConfirmed(items ?? []) } }
                    .disabled(ready.isEmpty)
            }
            .controlSize(.large)
        }
    }

    private func title(_ items: [ReviewedPart]?, hasReady: Bool, size: FolderSize) -> LocalizedStringKey {
        guard let items else { return "One moment" }
        if items.isEmpty { return "Nothing left to delete" }
        guard hasReady else { return "Can't be deleted right now" }
        let text = SizeText.string(size.bytes)
        return size.unreadable > 0 ? "Delete at least \(text)?" : "Delete \(text)?"
    }

    private func groups(_ items: [ReviewedPart]) -> [(kind: CacheKind, items: [ReviewedPart])] {
        Dictionary(grouping: items) { $0.part.targets.first?.kind }
            .compactMap { kind, items in kind.map { (kind: $0, items: items) } }
            .sorted { a, b in
                a.items.reduce(0) { $0 + $1.part.size.bytes } > b.items.reduce(0) { $0 + $1.part.size.bytes }
            }
    }
}

/// "Çok şey kaybeder miyim?" sorusunun yanıtı: seçilenlerin ne kadarı geri gelir, ne kadarı gelmez.
private struct LossSummary: View {
    let parts: [CachePart]

    var body: some View {
        let contents = Dictionary(grouping: parts.flatMap(\.contents), by: \.fate)
        VStack(alignment: .leading, spacing: 10) {
            ForEach(PartContent.Fate.allCases, id: \.self) { fate in
                if let contents = contents[fate] { row(fate, contents) }
            }
            // Koşulsuz: hangi tür seçilirse seçilsin doğrudur.
            Text("Files you added or changed inside the tools' own folders are deleted too, and don't come back.")
                .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
    }

    private func row(_ fate: PartContent.Fate, _ contents: [PartContent]) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            FateIcon(fate: fate)
            VStack(alignment: .leading, spacing: 1) {
                Group {
                    switch fate {
                    case .returns: Text("Can be made or downloaded again")
                    case .unneeded: Text("You probably don't need it any more")
                    case .lost: Text("Doesn't come back")
                    }
                }
                .fontWeight(.medium)
                Group {
                    switch fate {
                    case .returns: Text("Except packages that were taken offline.")
                    case .unneeded: Text("It comes back only if the old project folder or iOS version does.")
                    case .lost: Text(Set(contents.map(\.content.name)).sorted().formatted())
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Text(contents.reduce(FolderSize()) { $0 + $1.size }.text).fontWeight(.semibold)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ConfirmedPart: View {
    let model: AppModel
    let part: CachePart
    let showsName: Bool
    let showsContents: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if showsName {
                HStack {
                    Text(part.title).fontWeight(showsContents ? .medium : .regular).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(part.size.text).foregroundStyle(.secondary)
                }
                .font(.callout)
                HStack(alignment: .firstTextBaseline) {
                    if part.folderNames != [part.title] {
                        // Görünen ad ne olursa olsun, silinecek klasörün gerçek adı da yazılır.
                        Text(part.folderNames.joined(separator: "\n"))
                            .font(.caption).foregroundStyle(.secondary)
                            .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                    } else if let advice = part.advice() {
                        AdviceText(advice: advice).font(.caption)
                    }
                    Spacer()
                    FinderButton(urls: model.folderURLs(part))
                }
                if let project = part.projectPath, !part.isOrphan {
                    Group {
                        if part.isProjectInCache {
                            Text("Careful: this project itself is inside a cache folder, \(project). If you delete that folder, the project goes too.")
                                .foregroundStyle(.orange)
                        } else {
                            Text("Your project folder isn't touched: \(project)").foregroundStyle(.secondary)
                        }
                    }
                    .font(.caption).fixedSize(horizontal: false, vertical: true)
                }
            }
            ContainedProjects(part: part)
            if !showsName || part.folderNames != [part.title], let advice = part.advice() {
                AdviceText(advice: advice).font(.caption)
            }
            if showsContents { ContentList(part: part).padding(.top, 4) }
        }
        .padding(.bottom, showsContents ? 8 : 0)
    }
}

private struct WaitingSection: View {
    let items: [ReviewedPart]
    let recheck: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("These won't be deleted right now").font(.headline)
            ForEach(items) { item in
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: "\(item.part.title), \(item.part.size.text)").fontWeight(.medium)
                    if !item.part.isSelectable || item.isUnavailable {
                        Text("This folder can't be read, or its contents have changed.").foregroundStyle(.secondary)
                    }
                    if item.checkFailed {
                        Text("Couldn't check for open apps.").foregroundStyle(.secondary)
                    }
                    ForEach(item.blockers, id: \.self) { blocker in
                        Text(blocker.openedBy.map { "\(blocker.name) is running (started by \($0))." } ?? "\(blocker.name) is running.")
                            .foregroundStyle(.orange)
                        Text(blocker.hint).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                }
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            }
            Button("Check Again", action: recheck)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
    }
}
