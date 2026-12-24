import Darwin
import Foundation

/// Ev klasörü, sembolik bağlantıları çözülmüş haliyle. Testler ve deneme modu geçici klasör verir.
public struct HomeDirectory: Sendable, Hashable {
    public let path: String

    public init?(path: String) {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        let string = String(cString: resolved)
        guard string != "/" else { return nil }
        self.path = string
    }

    /// Ortam değişkenine değil kullanıcı kaydına bakar; HOME değiştirilerek kandırılamaz.
    public static let real: HomeDirectory? = {
        guard let entry = getpwuid(getuid()), let dir = entry.pointee.pw_dir else { return nil }
        return HomeDirectory(path: String(cString: dir))
    }()

    /// Sistemin geçici klasörlerinden biri mi? Geliştirme derlemesi yalnızca burada silebilir.
    var isTemporary: Bool {
        path.hasPrefix("/private/tmp/") || Self.userTemporary.map { path.hasPrefix($0 + "/") } == true
    }

    /// Ortam değişkeninden değil sistemden sorulur; yanındaki önbellek klasörlerini kapsamaz.
    private static let userTemporary: String? = {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard confstr(_CS_DARWIN_USER_TEMP_DIR, &buffer, buffer.count) > 0,
              let resolved = realpath(buffer, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }()

    public func path(appending components: [String]) -> String {
        ([path] + components).joined(separator: "/")
    }
}

/// Silinebilecek tek bir yer. Rastgele bir yoldan üretilemez: ya katalogdaki klasörün
/// tamamı ya da "proje proje" türlerde, adı aracın kendi biçimine uyan tam bir alt klasör olabilir.
public struct DeletionTarget: Sendable, Hashable {
    public let kind: CacheKind
    public let folder: String?

    public init?(kind: CacheKind, folder: String? = nil) {
        switch (kind.definition.layout, folder) {
        case (.whole, nil):
            break
        case (.perFolder, let name?) where Self.isPlainName(name) && kind.definition.nameRule?.acceptsFolder(name) == true:
            break
        default:
            return nil
        }
        self.kind = kind
        self.folder = folder
    }

    /// İzin listesi denetimi: yol, listedeki bir hedefe birebir karşılık gelmiyorsa `nil`.
    public init?(absolutePath: String, home: HomeDirectory) {
        let prefix = home.path + "/"
        guard absolutePath.hasPrefix(prefix) else { return nil }
        let components = absolutePath.dropFirst(prefix.count)
            .split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard components.allSatisfy(Self.isPlainName) else { return nil }

        for kind in CacheKind.allCases {
            let base = kind.definition.path
            guard components.starts(with: base) else { continue }
            let rest = components.dropFirst(base.count)
            guard rest.count <= 1, let target = DeletionTarget(kind: kind, folder: rest.first) else { continue }
            self = target
            return
        }
        return nil
    }

    /// Klasörün doğrudan içindeki bu ad aracın kendi açtığı bir şey mi? Değilse ölçülmez ve silinmez, yalnızca adı söylenir.
    /// .DS_Store'u Finder klasöre bakınca kendisi yazar, içinde veri yoktur.
    func covers(_ name: String, _ type: EntryType) -> Bool {
        guard folder == nil, let rule = kind.definition.nameRule else { return true }
        return switch type {
        case .folder: rule.acceptsFolder(name)
        case .file: rule.acceptsFile(name) || name == ".DS_Store"
        case .unknown: rule.acceptsFolder(name) || rule.acceptsFile(name)
        case .other: false
        }
    }

    /// Klasörün doğrudan içindeki bu ad `contents`in hangi bölümüne girer? Yalnızca göstermek içindir, silmeyi etkilemez.
    func contentIndex(_ name: String) -> Int {
        let definition = kind.definition
        // Projelerin ortak klasörünün içi bütünüyle o klasörün bölümündendir.
        let known = folder.flatMap { definition.nameRule?.shared.contains($0) == true ? $0 : nil } ?? name
        return definition.contents.firstIndex { $0.folders.contains(known) } ?? definition.contents.count - 1
    }

    /// Adının yanında içi de aracın kendi klasörüne benziyor mu? Dosya veya bağlantı, klasörün yerini tutmaz.
    func isRecognized(_ handle: DirectoryHandle) throws(PathGuardError) -> Bool {
        guard let marker = kind.definition.nameRule?.marker else { return true }
        let type = handle.type(of: marker)
        // İçi görülemeyen klasör "tanınmadı" diye gizlenmez, "erişim yok" diye gösterilir.
        if type == .unknown { throw .noAccess }
        return type == .folder
    }

    public var components: [String] {
        kind.definition.path + (folder.map { [$0] } ?? [])
    }

    private static func isPlainName(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && !name.contains("/") && !name.utf8.contains(0)
    }
}
