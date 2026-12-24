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
        case (.perFolder, let name?) where Self.isPlainName(name) && kind.definition.nameRule?.accepts(name) == true:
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
    func covers(_ name: String) -> Bool {
        guard folder == nil, let rule = kind.definition.nameRule else { return true }
        return rule.accepts(name) || name == ".DS_Store"
    }

    /// Adının yanında içi de aracın kendi klasörüne benziyor mu?
    func isRecognized(_ handle: DirectoryHandle) -> Bool {
        kind.definition.nameRule?.marker.map(handle.hasFolder) ?? true
    }

    public var components: [String] {
        kind.definition.path + (folder.map { [$0] } ?? [])
    }

    private static func isPlainName(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && !name.contains("/") && !name.utf8.contains(0)
    }
}
