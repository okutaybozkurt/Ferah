import FerahCore
import SwiftUI

struct HistoryScreen: View {
    let model: AppModel

    var body: some View {
        Page {
            VStack(alignment: .leading, spacing: 4) {
                Text("History").font(.title2.weight(.semibold))
                Text("You've cleaned \(SizeText.string(model.history.reduce(0) { $0 + $1.bytes })) with Ferah so far.")
                    .foregroundStyle(.secondary)
            }
        } content: {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(model.history) { record in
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
}
