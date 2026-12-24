import AppKit
import FerahCore
import SwiftUI

/// Silmeden önce bilinmesi gereken üç şey: ne gider, ne kalır, sonra ne olur.
struct FactList: View {
    let definition: CacheDefinition
    /// Ne gideceği yanında zaten boyutuyla yazılıysa aynı şey cümleyle tekrarlanmaz.
    var showsOnlyKept = false
    /// Önbelleğin içinde bir proje duruyorsa "kaynak kodun kalır" denemez.
    var showsKept = true

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !showsOnlyKept { fact("Removed", definition.removes, "trash", .red) }
            if showsKept { fact("Kept", definition.keeps, "checkmark.shield", .green) }
            if !showsOnlyKept { fact("Afterwards", definition.afterwards, "arrow.clockwise", .blue) }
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

/// Seçilen parçanın içinde ne var, hangisi geri gelir?
struct ContentList: View {
    let part: CachePart

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(part.contents) { item in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    FateIcon(fate: item.fate)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.content.name)
                        // Projesi yoksa "sonraki derlemede" diye bir şey de yoktur.
                        if !part.isOrphan || item.fate == .lost {
                            Text(item.content.afterwards).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Text(item.size.text).foregroundStyle(.secondary).monospacedDigit()
                }
                .accessibilityElement(children: .combine)
            }
        }
        .font(.callout)
    }
}

struct FateIcon: View {
    let fate: PartContent.Fate

    var body: some View {
        let (symbol, color): (String, Color) = switch fate {
        case .returns: ("arrow.clockwise", .blue)
        case .unneeded: ("checkmark", .green)
        case .lost: ("xmark", .red)
        }
        Image(systemName: symbol).foregroundStyle(color).frame(width: 16).accessibilityHidden(true)
    }
}

/// Seçilen klasörün içinde bir proje duruyorsa bu her şeyden önce söylenir.
struct ContainedProjects: View {
    let part: CachePart

    var body: some View {
        if !part.containedProjects.isEmpty {
            Text("Careful: there is a project inside this folder, and it is deleted too: \(part.containedProjects.formatted())")
                .font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Silmeye değer mi?
struct AdviceText: View {
    let advice: CleaningAdvice

    var body: some View {
        Group {
            switch advice {
            case .leftover: Text("Its project folder is no longer where it was").foregroundStyle(.green)
            case .superseded: 
                Text("A newer iOS version of the same model is here. You need this one only if you still use a device on it.")
                    .foregroundStyle(.green)
            case .unused: Text("Not opened for a while, a good one to clean").foregroundStyle(.green)
            case .inUse:
                Text("Used recently, so this space will fill up again").foregroundStyle(.orange)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct FinderButton: View {
    let urls: [URL]

    var body: some View {
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(urls) }
            .buttonStyle(.plain).font(.caption).foregroundStyle(.tint)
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
            // Tek tek seçilenlerin düğmesi kendi yanındadır.
            if kind.definition.layout == .whole, let url = model.folderURL(kind) { FinderButton(urls: [url]) }
        }
        .font(.caption).foregroundStyle(.secondary)
    }
}
