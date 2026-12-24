import Darwin
import Foundation

public enum LastActivity: Sendable, Equatable {
    /// Xcode'un kendi kaydettiği kullanım tarihi.
    case used(Date)
    /// Araç kullanım tarihi tutmuyorsa bilinebilen tek şey: en yeni dosyanın tarihi.
    case changed(Date)

    public var date: Date {
        switch self {
        case .used(let date), .changed(let date): date
        }
    }

    public var text: String {
        switch self {
        case .used(let date): String(localized: "Last used: \(AgeText.string(date))")
        case .changed(let date): String(localized: "Last changed: \(AgeText.string(date))")
        }
    }
}

/// Listede işaretlenebilen en küçük parça.
public struct CachePart: Identifiable, Sendable, Equatable {
    public let id: String
    public let title: String
    public let detail: String?
    public let folders: [ScannedFolder]
    public let lastActivity: LastActivity?
    /// Projesi artık diskte olmayan derleme: silmek için en rahat aday.
    public let isOrphan: Bool

    public var targets: [DeletionTarget] { folders.map(\.target) }
    public var size: FolderSize { folders.reduce(FolderSize()) { $0 + $1.size } }
    /// Boyutu hiç okunamayan parça seçilemez; kullanıcı görmediği bir şeyi onaylamış olmasın.
    public var isSelectable: Bool { size.bytes > 0 && folders.allSatisfy { $0.isReadable && $0.isRecognized } }
    public var folderNames: [String] { targets.compactMap(\.folder) }

    /// Aynı klasörlerin şu anki hali; hiçbiri kalmadıysa `nil`. Yeni klasör eklemez.
    func remeasured(in home: HomeDirectory) -> CachePart? {
        let current = folders.compactMap { folder in
            do throws(PathGuardError) {
                return try DirectoryMeter.scan(folder.target, in: home)
            } catch {
                return error == .missing ? nil : DirectoryMeter.unreadable(folder.target, in: home)
            }
        }
        guard !current.isEmpty else { return nil }
        return CachePart(
            id: id, title: title, detail: detail, folders: current, lastActivity: lastActivity, isOrphan: isOrphan
        )
    }
}

public enum FolderState: Sendable, Equatable {
    case measured
    case empty
    /// Klasör başka yere yönlendirilmiş (sembolik bağlantı); dokunulmaz.
    case redirected
    case noAccess
    case failed
}

public struct CacheRow: Identifiable, Sendable, Equatable {
    public let kind: CacheKind
    public let state: FolderState
    public let parts: [CachePart]
    /// Aracın açtığı klasörlere benzemeyenler. Silinemezler, yalnızca adları gösterilir.
    public var unrecognized: [String] = []

    public var id: CacheKind { kind }
    public var size: FolderSize { parts.reduce(FolderSize()) { $0 + $1.size } }
    public var orphanedBytes: Int64 { parts.filter(\.isOrphan).reduce(0) { $0 + $1.size.bytes } }
    public var lastActivity: LastActivity? {
        parts.compactMap(\.lastActivity).max { $0.date < $1.date }
    }
}

public struct InfoRow: Identifiable, Sendable, Equatable {
    public let kind: InfoKind
    public let state: FolderState
    public let size: FolderSize
    public var id: InfoKind { kind }
}

/// Yalnızca okur; hiçbir dosyayı değiştirmez.
public struct Scanner: Sendable {
    let home: HomeDirectory

    public init(home: HomeDirectory) {
        self.home = home
    }

    public func scan(_ kind: CacheKind) -> CacheRow {
        do {
            let (parts, unrecognized): ([CachePart], [String]) = switch kind.definition.layout {
            case .whole: try wholePart(kind)
            case .perFolder: try folderParts(kind)
            }
            let filled = parts.filter { $0.size.bytes > 0 || $0.size.unreadable > 0 }
                .sorted { ($0.size.bytes, $1.title) > ($1.size.bytes, $0.title) }
            let isEmpty = filled.isEmpty && unrecognized.isEmpty
            return CacheRow(kind: kind, state: isEmpty ? .empty : .measured, parts: filled, unrecognized: unrecognized)
        } catch {
            return CacheRow(kind: kind, state: Self.state(for: error), parts: [])
        }
    }

    public func scan(_ kind: InfoKind) -> InfoRow {
        do {
            let definition = kind.definition
            let size = definition.isSingleFile
                ? try DirectoryMeter.measureFile(definition.path, in: home)
                : try DirectoryMeter.measure(definition.path, in: home).size
            return InfoRow(kind: kind, state: size.bytes > 0 || size.unreadable > 0 ? .measured : .empty, size: size)
        } catch {
            return InfoRow(kind: kind, state: Self.state(for: error), size: FolderSize())
        }
    }

    private static func state(for error: PathGuardError) -> FolderState {
        switch error {
        case .missing: .empty
        case .redirected: .redirected
        case .noAccess: .noAccess
        case .other: .failed
        }
    }

    private func wholePart(_ kind: CacheKind) throws(PathGuardError) -> ([CachePart], unrecognized: [String]) {
        guard let target = DeletionTarget(kind: kind) else { return ([], []) }
        let folder = try DirectoryMeter.scan(target, in: home)
        let part = CachePart(
            id: kind.rawValue, title: kind.definition.name, detail: nil, folders: [folder],
            lastActivity: folder.size.newestChange.map(LastActivity.changed), isOrphan: false
        )
        return ([part], folder.measurement.unrecognized)
    }

    private func folderParts(_ kind: CacheKind) throws(PathGuardError) -> ([CachePart], unrecognized: [String]) {
        let base = kind.definition.path
        var shared: [ScannedFolder] = []
        var unnamed: [ScannedFolder] = []
        var parts: [CachePart] = []
        var unrecognized: [String] = []

        for folder in try DirectoryMeter.subfolders(of: base, in: home) {
            guard let target = DeletionTarget(kind: kind, folder: folder) else {
                unrecognized.append(folder)
                continue
            }
            let scanned: ScannedFolder
            do {
                scanned = try DirectoryMeter.scan(target, in: home)
            } catch .missing {
                continue
            } catch {
                // Okunamayan klasör gruplara karışmaz, kendi adıyla ve "erişim yok" diye görünür.
                parts.append(Self.part([DirectoryMeter.unreadable(target, in: home)], title: folder))
                continue
            }
            guard scanned.isRecognized else {
                unrecognized.append(folder)
                continue
            }

            guard kind == .xcodeBuilds else {
                parts.append(Self.part([scanned], title: folder))
                continue
            }
            if kind.definition.nameRule?.shared.contains(folder) == true {
                shared.append(scanned)
                continue
            }
            let project = XcodeProject(
                folder: folder, info: DirectoryMeter.smallFile("info.plist", in: target.components, of: home)
            )
            guard let name = project.name else {
                unnamed.append(scanned)
                continue
            }
            parts.append(Self.part(
                [scanned], title: name, detail: project.location, lastUse: project.lastUse, isOrphan: project.isGone
            ))
        }
        if !shared.isEmpty {
            parts.append(Self.part(
                shared, id: "ortak", title: String(localized: "Shared build files"),
                detail: String(localized: "Used by all projects")
            ))
        }
        if !unnamed.isEmpty {
            parts.append(Self.part(
                unnamed, id: "adsiz", title: String(localized: "Builds without a name"),
                detail: String(localized: "\(unnamed.count) folders with no record of their project")
            ))
        }
        return (parts, unrecognized)
    }

    private static func part(
        _ folders: [ScannedFolder], id: String? = nil, title: String, detail: String? = nil,
        lastUse: Date? = nil, isOrphan: Bool = false
    ) -> CachePart {
        CachePart(
            id: id ?? folders[0].target.components.joined(separator: "/"), title: title, detail: detail, folders: folders,
            lastActivity: lastUse.map(LastActivity.used)
                ?? folders.compactMap(\.size.newestChange).max().map(LastActivity.changed),
            isOrphan: isOrphan
        )
    }
}

/// DerivedData klasöründen okunabilir proje adı çıkarır.
struct XcodeProject {
    let name: String?
    let location: String?
    let lastUse: Date?
    let isGone: Bool

    /// Flutter ve CocoaPods her projeye aynı adı verir; ayırt etmek için üst klasöre bakılır.
    private static let genericNames: Set<String> = ["Runner", "Pods", "App", "ios", "macos", "example", "Example"]

    init(folder: String, info data: Data?) {
        let info = data.flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) } as? [String: Any]
        lastUse = info?["LastAccessedDate"] as? Date

        guard let workspace = info?["WorkspacePath"] as? String, workspace.hasPrefix("/") else {
            // "Proje-abcdefgh…" biçimindeki adın son eki atılır.
            let name = folder.range(of: #"-[a-z]{28}$"#, options: .regularExpression)
                .map { String(folder[..<$0.lowerBound]) } ?? folder
            self.name = Self.genericNames.contains(name) ? nil : name
            location = nil
            isGone = false
            return
        }
        name = Self.name(forWorkspace: workspace)
        location = ((workspace as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath
        // Takılı olmayan harici diskteki proje silinmiş sayılmaz.
        isGone = !workspace.hasPrefix("/Volumes/") && DirectoryMeter.isMissing(workspace)
    }

    static func name(forWorkspace path: String) -> String {
        var url = URL(filePath: path).deletingPathExtension()
        let original = url.lastPathComponent
        while genericNames.contains(url.lastPathComponent), url.pathComponents.count > 2 {
            url.deleteLastPathComponent()
        }
        let name = url.lastPathComponent
        return name == "/" || name.isEmpty ? original : name
    }
}
