import AppKit
import FerahCore
import SwiftUI

/// Silmeden önce bilinmesi gereken üç şey: ne gider, ne kalır, sonra ne olur.
struct FactList: View {
    let definition: CacheDefinition

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            fact("Removed", definition.removes, "trash", .red)
            fact("Kept", definition.keeps, "checkmark.shield", .green)
            fact("Afterwards", definition.afterwards, "arrow.clockwise", .blue)
        }
        .font(.callout)
    }

    private func fact(_ title: LocalizedStringKey, _ text: String, _ symbol: String, _ color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).foregroundStyle(color).frame(width: 16).accessibilityHidden(true)
            Text("\(Text(title).fontWeight(.semibold)): \(text)").fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Klasörün yeri ve içine kendi gözünle bakma yolu.
struct FolderLink: View {
    let model: AppModel
    let kind: CacheKind

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("~/" + kind.definition.path.joined(separator: "/"))
                .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
            Spacer()
            Button("Show in Finder") {
                if let url = model.folderURL(kind) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            }
            .buttonStyle(.plain).foregroundStyle(.tint)
        }
        .font(.caption).foregroundStyle(.secondary)
    }
}
