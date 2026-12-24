import Foundation

/// Temizlenebilir önbellekler. Uygulamanın silebildiği HER ŞEY bu dosyada yazılıdır;
/// ayar, dosya veya ağ üzerinden yeni yol eklenemez.
///
/// Yeni tür eklemek: bir `case` ekle, derleyicinin istediği tanımı `definition` içinde doldur.
public enum CacheKind: String, CaseIterable, Sendable, Hashable {
    case xcodeBuilds
    case deviceSupport
    case spotify
    case npm
    case gradle
    case pip
    case uv

    public var definition: CacheDefinition { Self.definitions[self]! }

    /// Silme sırasında sürekli sorulduğu için bir kez kurulur; her tür `allCases` içindedir.
    private static let definitions = Dictionary(uniqueKeysWithValues: allCases.map { ($0, $0.makeDefinition()) })

    private func makeDefinition() -> CacheDefinition {
        switch self {
        case .xcodeBuilds:
            CacheDefinition(
                name: String(localized: "Xcode builds"),
                path: ["Library", "Developer", "Xcode", "DerivedData"],
                layout: .perFolder,
                // Xcode her projeye "Ad-" ve 28 küçük harften oluşan bir klasör açar.
                nameRule: .init(pattern: "[^/]+-[a-z]{28}", shared: [
                    "ModuleCache.noindex", "SDKStatCaches.noindex", "CompilationCache.noindex", "SymbolCache.noindex",
                ]),
                symbol: "hammer",
                explanation: String(localized: "Intermediate files Xcode keeps to open your projects faster."),
                removes: String(localized: "Build intermediates, downloaded Swift packages, the search index, old build logs and test reports."),
                keeps: String(localized: "Your source code, project settings and the archives you sent to the App Store."),
                afterwards: String(localized: "Comes back when you build again. The first build is slow and downloads Swift packages again. Old logs and test reports don't come back."),
                blockers: [.xcode]
            )
        case .deviceSupport:
            CacheDefinition(
                name: String(localized: "iPhone support files"),
                path: ["Library", "Developer", "Xcode", "iOS DeviceSupport"],
                layout: .perFolder,
                // "iPhone18,3 27.2.1 (24B156)" veya "17.2 (21C62) arm64e"
                nameRule: .init(
                    pattern: #"([A-Za-z]+[0-9]+,[0-9]+ )?[0-9]+(\.[0-9]+)* \([0-9]+[A-Z][0-9]+[a-z]?\)( arm64[a-z]*)?"#,
                    marker: "Symbols"
                ),
                symbol: "iphone",
                explanation: String(localized: "Files copied when you connect your iPhone to Xcode."),
                removes: String(localized: "System files copied from your iPhone to Xcode."),
                keeps: String(localized: "The iPhone itself, everything on it and your projects."),
                afterwards: String(localized: "Copied again when you connect the iPhone, which takes a few minutes. Files for a version the iPhone no longer runs don't come back."),
                blockers: [.xcode]
            )
        case .spotify:
            CacheDefinition(
                name: "Spotify",
                path: ["Library", "Caches", "com.spotify.client"],
                layout: .whole,
                symbol: "music.note",
                explanation: String(localized: "Temporary copies of the songs you play."),
                removes: String(localized: "Temporary files that pile up while you listen."),
                keeps: String(localized: "Your account, playlists and liked songs."),
                afterwards: String(localized: "Comes back when you open Spotify. Songs you downloaded may download again."),
                blockers: [.spotify]
            )
        case .npm:
            CacheDefinition(
                name: "npm",
                path: [".npm", "_cacache"],
                layout: .whole,
                nameRule: .init(pattern: "(content|index)-v[0-9]+|tmp|_lastverified"),
                symbol: "shippingbox",
                explanation: String(localized: "Copies of downloaded JavaScript packages."),
                removes: String(localized: "Copies of the packages npm downloaded."),
                keeps: String(localized: "The node_modules folders in your projects and the tools you installed."),
                afterwards: String(localized: "Downloads again when needed. You'll need internet, and a package that was taken offline won't come back."),
                blockers: [.npm]
            )
        case .gradle:
            CacheDefinition(
                name: "Gradle",
                path: [".gradle", "caches"],
                layout: .whole,
                // Ortak klasörlerin yanında her Gradle sürümünün kendi klasörü vardır: "8.14", "9.0.0-rc-1".
                nameRule: .init(pattern: #"""
                    (modules|jars|journal|transforms|build-cache|files)-[0-9.]+|[0-9]+(\.[0-9]+){1,2}(-(rc|milestone)-[0-9]+)?|\#
                    keyrings|CACHEDIR\.TAG|gc\.properties|user-id\.txt(\.lock)?
                    """#),
                symbol: "shippingbox",
                explanation: String(localized: "Packages downloaded for Android builds."),
                removes: String(localized: "Downloaded Android packages and build intermediates."),
                keeps: String(localized: "Your projects, the Android SDK and your Gradle settings."),
                afterwards: String(localized: "Downloads again on your first Android build, which is slow and needs internet. A package that was taken offline won't come back."),
                blockers: [.gradle, .androidStudio]
            )
        case .pip:
            CacheDefinition(
                name: "pip",
                path: ["Library", "Caches", "pip"],
                layout: .whole,
                nameRule: .init(pattern: #"http(-v[0-9]+)?|wheels|selfcheck(\.json)?|CACHEDIR\.TAG"#),
                symbol: "shippingbox",
                explanation: String(localized: "Copies of downloaded Python packages."),
                removes: String(localized: "Copies of the packages pip downloaded."),
                keeps: String(localized: "Your installed Python packages and virtual environments."),
                afterwards: String(localized: "Downloads again when needed. You'll need internet, and a package that was taken offline won't come back."),
                blockers: [.pip]
            )
        case .uv:
            CacheDefinition(
                name: "uv",
                path: [".cache", "uv"],
                layout: .whole,
                nameRule: .init(pattern: #"""
                    (archive|archive-metadata|binaries|builds|built-wheels|environments|files|flat-index|git|interpreter|\#
                    osv|python|sdists|simple|wheel-metadata|wheels)-v[0-9]+|CACHEDIR\.TAG|\.gitignore|\.lock|\.tmp[0-9A-Za-z]+
                    """#),
                symbol: "shippingbox",
                explanation: String(localized: "Copies of Python packages downloaded with uv."),
                removes: String(localized: "Copies of the packages uv downloaded and uvx's temporary tools."),
                keeps: String(localized: "The virtual environments in your projects and the tools you installed with uv."),
                afterwards: String(localized: "Downloads again when needed. You'll need internet, and a package that was taken offline won't come back. If you set uv to link packages (symlink), reinstall your virtual environments."),
                blockers: [.uv]
            )
        }
    }
}

public struct CacheDefinition: Sendable {
    public enum Layout: Sendable {
        /// Klasörün içi tek seferde boşaltılır, klasörün kendisi kalır. `nameRule` varsa yalnızca adı uyanlar silinir.
        case whole
        /// Adı `nameRule`a uyan her alt klasör ayrı ayrı seçilip silinir.
        case perFolder
    }

    /// Aracın kendi açtıklarını adından tanır. Uymayanı kullanıcı koymuş olabilir, dokunulmaz.
    public struct NameRule: Sendable {
        let pattern: String
        /// Tek bir projeye ait olmayan, aracın ortak klasörleri.
        var shared: Set<String> = []
        /// Ad kullanıcının da verebileceği kadar kısaysa, içinde bulunması gereken klasör.
        var marker: String?

        func accepts(_ name: String) -> Bool {
            shared.contains(name) || name.range(of: "\\A(?:\(pattern))\\z", options: .regularExpression) != nil
        }
    }

    public let name: String
    /// Ev klasörüne göre yol, parça parça. "/" veya ".." içeremez.
    public let path: [String]
    public let layout: Layout
    /// `.perFolder` için zorunlu; yoksa hiçbir alt klasör silinemez.
    /// `.whole` için adları aracın kaynağından doğrulanabiliyorsa yazılır.
    public var nameRule: NameRule?
    public let symbol: String
    public let explanation: String
    /// Onaydan önce gösterilen üç yanıt: ne gider, ne kalır, sonra ne olur.
    /// Geri gelmeyecek bir şey varsa `afterwards` bunu açıkça söylemelidir.
    public let removes: String
    public let keeps: String
    public let afterwards: String
    public let blockers: [ToolMatcher]
}

/// Yalnızca boyutu gösterilenler. Silme kodu bu türü tanımaz.
public enum InfoKind: String, CaseIterable, Sendable, Hashable {
    case simulators
    case docker
    case androidEmulator

    public var definition: InfoDefinition {
        switch self {
        case .simulators:
            InfoDefinition(
                name: String(localized: "iOS simulators"),
                path: ["Library", "Developer", "CoreSimulator"],
                symbol: "iphone.gen3",
                warning: String(localized: "May hold data from apps you've tested."),
                whereToManage: String(localized: "Xcode, under Window > Devices and Simulators")
            )
        case .docker:
            InfoDefinition(
                name: "Docker",
                // Docker her şeyi bu tek dosyada tutar. Klasörü gezmek macOS'un "başka uygulamanın
                // verisine erişim" iznini tetiklerdi; dosyanın boyutuna bakmak yeterli.
                path: ["Library", "Containers", "com.docker.docker", "Data", "vms", "0", "data", "Docker.raw"],
                isSingleFile: true,
                symbol: "cube.box",
                warning: String(localized: "May hold your databases and project data."),
                whereToManage: "Docker Desktop"
            )
        case .androidEmulator:
            InfoDefinition(
                name: String(localized: "Android emulator"),
                path: [".android", "avd"],
                symbol: "smartphone",
                warning: String(localized: "May hold data from apps you've tested."),
                whereToManage: String(localized: "Android Studio's Device Manager")
            )
        }
    }
}

public struct InfoDefinition: Sendable {
    public let name: String
    public let path: [String]
    public var isSingleFile = false
    public let symbol: String
    public let warning: String
    public let whereToManage: String
}
