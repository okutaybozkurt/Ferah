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
                    if !waiting.isEmpty { WaitingSection(items: waiting) { Task { await model.askForConfirmation() } } }
                    ForEach(groups(ready), id: \.kind) { group in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(group.kind.definition.name).fontWeight(.semibold)
                                Spacer()
                                Text(SizeText.string(group.items.reduce(0) { $0 + $1.part.size.bytes })).fontWeight(.semibold)
                            }
                            if group.kind.definition.layout == .perFolder {
                                ForEach(group.items) { item in
                                    HStack {
                                        Text(item.part.title).lineLimit(1).truncationMode(.middle)
                                        Spacer()
                                        Text(item.part.size.text).foregroundStyle(.secondary)
                                    }
                                    .font(.callout)
                                    if item.part.folderNames != [item.part.title] {
                                        // Görünen ad ne olursa olsun, silinecek klasörün gerçek adı da yazılır.
                                        Text(item.part.folderNames.joined(separator: "\n"))
                                            .font(.caption).foregroundStyle(.secondary)
                                            .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                                            .padding(.leading, 12)
                                    }
                                }
                            }
                            FactList(definition: group.kind.definition).padding(.top, 2)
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

private struct WaitingSection: View {
    let items: [ReviewedPart]
    let recheck: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("These won't be deleted right now").font(.headline)
            ForEach(items) { item in
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: "\(item.part.title), \(item.part.size.text)").fontWeight(.medium)
                    if !item.part.isSelectable {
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
