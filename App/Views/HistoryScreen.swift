import FerahCore
import SwiftUI

struct HistoryScreen: View {
    let model: AppModel

    var body: some View {
        Page {
            VStack(alignment: .leading, spacing: 4) {
                Text("History").font(.title2.weight(.semibold))
                Text("You've cleaned \(SizeText.string(model.totalCleaned)) with Ferah so far.")
                    .foregroundStyle(.secondary)
            }
        } content: {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(model.history) { record in
                    if let items = record.items {
                        DisclosureGroup { details(items) } label: { summary(record) }
                    } else {
                        summary(record)
                    }
                }
            }
            .monospacedDigit()
        } footer: {
            HStack {
                Spacer()
                Button("Done") { model.showList() }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
        }
    }

    private func summary(_ record: CleanupRecord) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(record.names.formatted()).fixedSize(horizontal: false, vertical: true)
                Text(record.date.formatted(date: .long, time: .shortened))
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Text(SizeText.string(record.bytes)).fontWeight(.medium)
        }
    }

    /// Silme geri alınamaz; en azından tam olarak nerenin silindiği sonradan bulunabilsin.
    private func details(_ items: [CleanupRecord.Item]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(item.name)
                        Spacer()
                        Text(SizeText.string(item.bytes)).foregroundStyle(.secondary)
                    }
                    if item.isPartial { Text("Partly deleted, the rest is still there.").font(.caption).foregroundStyle(.orange) }
                    Text(item.paths.joined(separator: "\n"))
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                }
            }
        }
        .font(.callout)
        .padding(.top, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
