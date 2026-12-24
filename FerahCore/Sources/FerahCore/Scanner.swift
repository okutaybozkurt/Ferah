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

/// Silmeye değer mi? Yalnızca bilinen bir tarihe veya kayda dayanır, tahmin edilmez.
public enum CleaningAdvice: Sendable, Hashable, CaseIterable {
    /// Projenin klasörü eski yerinde yok. Taşınmış olsa bile Xcode yeni yer için ayrı bir klasör açar.
    case leftover
    /// Aynı cihaz modelinin daha yeni bir sürümü de burada ve eskisi son günlerde kullanılmamış.
    case superseded
    /// Son günlerde kullanılmış: açılan yer kısa sürede yeniden dolar.
    case inUse
    /// Xcode'un kendi kaydına göre uzun süredir açılmamış ve içindeki hiçbir dosya da değişmemiş.
    case unused

    public var isSuitable: Bool { self != .inUse }
}

/// Silinecek parçanın bir bölümü: ne olduğu, boyutu, silinince ne olacağı.
public struct PartContent: Sendable, Equatable, Identifiable {
    public enum Fate: Sendable, Hashable, CaseIterable {
        /// Araç gerektiğinde yeniden oluşturur veya indirir.
        case returns
        /// Yalnızca eski projesi veya iOS sürümü geri gelirse yeniden oluşur.
        case unneeded
        case lost
    }

    public let content: CacheDefinition.Content
    public let size: FolderSize
    public let fate: Fate
    public var id: String { content.name }
}

/// Listede işaretlenebilen en küçük parça.
public struct CachePart: Identifiable, Sendable, Equatable {
    /// Klasörlerin adını ve diskteki kimliğini içerir: yerine başkası gelen veya üyesi değişen parça artık seçili sayılmaz.
    public let id: String
    public let title: String
    public let detail: String?
    /// Xcode derlemesinin ait olduğu projenin yeri; onayda "kodun burada kalır" demek içindir.
    public var projectPath: String?
    /// Proje, silinebilen bir klasörün içinde duruyor; o klasör silinirse proje de gider.
    public var isProjectInCache = false
    /// Bu parçanın içinde durduğu bilinen projeler (Xcode'da açılmış bir paket kopyası gibi); parçayla birlikte silinirler.
    public var containedProjects: [String] = []
    public let folders: [ScannedFolder]
    public let lastActivity: LastActivity?
    /// Projesinin klasörü eski yerinde olmayan derleme.
    public let isOrphan: Bool
    /// Aynı cihazın daha yeni iOS sürümü de kopyalanmışsa eskisi yalnızca o sürümde kalan cihaz için gerekir.
    public var isSuperseded = false

    public var targets: [DeletionTarget] { folders.map(\.target) }
    public var size: FolderSize { folders.reduce(FolderSize()) { $0 + $1.size } }
    /// Boyutu hiç okunamayan parça seçilemez; kullanıcı görmediği bir şeyi onaylamış olmasın.
    public var isSelectable: Bool { size.bytes > 0 && folders.allSatisfy { $0.isReadable && $0.isRecognized } }
    public var folderNames: [String] { targets.compactMap(\.folder) }

    /// İçinde ne olduğu, `CacheDefinition.contents` sırasıyla; boş bölümler atlanır.
    public var contents: [PartContent] {
        guard let definition = targets.first?.kind.definition else { return [] }
        // Öneriyle aynı kural: son günlerde kullanılmış bir şeye "gerekmez" denmez.
        let isUnneeded = [.leftover, .superseded].contains(advice())
        return definition.contents.enumerated().compactMap { index, content in
            let size = folders.reduce(FolderSize()) { $0 + ($1.measurement.contents[index] ?? FolderSize()) }
            guard size.files > 0 || size.unreadable > 0 else { return nil }
            let fate: PartContent.Fate = !content.comesBack ? .lost : isUnneeded ? .unneeded : .returns
            return PartContent(content: content, size: size, fate: fate)
        }
    }

    public func advice(now: Date = .now) -> CleaningAdvice? {
        // İçinde bir proje varsa silmek hiçbir zaman önerilmez.
        if !containedProjects.isEmpty { return nil }
        if isOrphan { return .leftover }
        guard let lastActivity else { return isSuperseded ? .superseded : nil }
        // Komut satırından alınan derleme Xcode'un kaydını yenilemeyebilir; dosyaların tarihi daha yeniyse o geçerlidir.
        let latest = [lastActivity.date, size.newestChange].compactMap(\.self).max()!
        let days = now.timeIntervalSince(latest) / 86_400
        if days < 7 { return .inUse }
        if isSuperseded { return .superseded }
        // Dosya tarihi eskiyse kullanılmıyor denemez: araç dosyaya yazmadan da okuyor olabilir.
        if case .used = lastActivity, days >= 30 { return .unused }
        return nil
    }

    /// Aynı klasörlerin taze taramadaki hali; hiçbiri kalmadıysa `nil`. Yeni klasör eklemez.
    /// Yerine aynı adla başkası gelen klasör ölçülmez ve silinemez: kullanıcı onu seçmedi.
    func refreshed(from row: CacheRow, in home: HomeDirectory) -> CachePart? {
        if let same = row.parts.first(where: { $0.id == id }) { return same }
        let fresh = Dictionary(row.parts.flatMap(\.folders).map { ($0.target, $0) }, uniquingKeysWith: { first, _ in first })
        let current = folders.compactMap { old -> ScannedFolder? in
            if let new = fresh[old.target], new.identity == old.identity { return new }
            if case .failure(.missing) = Result(catching: { () throws(PathGuardError) in try PathGuard.open(old.target.components, in: home) }) {
                return nil
            }
            // Seçilen klasörün kimliği korunur; şimdi orada duranınki yazılsaydı bir sonraki bakışta yabancı klasör kabul edilirdi.
            return ScannedFolder(target: old.target, identity: old.identity, measurement: Measurement(size: FolderSize(unreadable: 1)))
        }
        guard !current.isEmpty else { return nil }
        // "Projesi yok" gibi bilgiler artık doğrulanamadığı için taşınmaz.
        return CachePart(id: id, title: title, detail: detail, folders: current, lastActivity: lastActivity, isOrphan: false)
    }

    /// Ölçüm onaydaki gibi kalır; onun dışındaki her bilgi taze taramadaki halinden gelir.
    func keepingMeasurement(of old: CachePart) -> CachePart {
        let left = Set(targets)
        var latest = lastActivity
        if let change = size.newestChange, latest.map({ $0.date < change }) ?? true { latest = .changed(change) }
        return CachePart(
            id: id, title: title, detail: detail, projectPath: projectPath, isProjectInCache: isProjectInCache,
            containedProjects: containedProjects, folders: old.folders.filter { left.contains($0.target) },
            lastActivity: latest, isOrphan: isOrphan, isSuperseded: isSuperseded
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
            id: Self.id(of: [folder]), title: kind.definition.name, detail: nil, folders: [folder],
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

        var projectsInCaches: [(location: String, path: String)] = []
        let entries = try DirectoryMeter.subfolders(of: base, in: home)
        unrecognized = entries.others
        for folder in entries.folders {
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
            let pathInCache = project.pathInCache(of: home)
            if let pathInCache, let location = project.location { projectsInCaches.append((location, pathInCache)) }
            guard let name = project.name else {
                unnamed.append(scanned)
                continue
            }
            parts.append(Self.part(
                [scanned], title: name, detail: project.location, projectPath: project.location, isProjectInCache: pathInCache != nil, lastUse: project.lastUse, isOrphan: project.isGone
            ))
        }
        if !shared.isEmpty {
            parts.append(Self.part(
                shared, title: String(localized: "Shared build files"),
                detail: String(localized: "Used by all projects")
            ))
        }
        if !unnamed.isEmpty {
            parts.append(Self.part(
                unnamed, title: String(localized: "Builds without a name"),
                detail: String(localized: "\(unnamed.count) folders with no record of their project")
            ))
        }
        if kind == .deviceSupport { Self.markSuperseded(&parts) }
        for (location, path) in projectsInCaches {
            for index in parts.indices where parts[index].targets.contains(where: { path.hasPrefix(home.path(appending: $0.components) + "/") }) {
                parts[index].containedProjects.append(location)
            }
        }
        return (parts, unrecognized.sorted())
    }

    private static func id(of folders: [ScannedFolder]) -> String {
        folders.map { "\($0.target.components.joined(separator: "/"))#\($0.identity.inode)" }.joined(separator: "\n")
    }

    private static func markSuperseded(_ parts: inout [CachePart]) {
        let usable = parts.filter(\.isSelectable).compactMap { DeviceVersion(folder: $0.title) }
        for index in parts.indices {
            guard let own = DeviceVersion(folder: parts[index].title) else { continue }
            parts[index].isSuperseded = usable.contains(where: own.isOlder)
        }
    }

    private static func part(
        _ folders: [ScannedFolder], title: String, detail: String? = nil, projectPath: String? = nil, isProjectInCache: Bool = false,
        lastUse: Date? = nil, isOrphan: Bool = false
    ) -> CachePart {
        CachePart(
            id: id(of: folders), title: title, detail: detail,
            projectPath: projectPath, isProjectInCache: isProjectInCache, folders: folders,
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
    private var folder: String?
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
        // Swift paketinde yazılı yol proje dosyası değil, klasörün kendisidir.
        let isProjectFile = ["xcodeproj", "xcworkspace", "playground"].contains((workspace as NSString).pathExtension)
        let folder = isProjectFile ? (workspace as NSString).deletingLastPathComponent : workspace
        location = (folder as NSString).abbreviatingWithTildeInPath
        // Proje dosyası yeniden üretiliyor veya başka bir dalda olabilir; ancak klasörü de yoksa proje gitmiştir.
        // Takılı olmayan harici diskteki proje silinmiş sayılmaz.
        isGone = !workspace.hasPrefix("/Volumes/") && DirectoryMeter.isMissing(folder)
        self.folder = folder
    }

    /// Proje silinebilen bir önbelleğin içinde duruyorsa gerçek yolu, "/" ile biter.
    func pathInCache(of home: HomeDirectory) -> String? {
        guard let folder, let real = realpath(folder, nil) else { return nil }
        defer { free(real) }
        let path = String(cString: real) + "/"
        return CacheKind.allCases.contains { path.hasPrefix(home.path(appending: $0.definition.path) + "/") } ? path : nil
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
