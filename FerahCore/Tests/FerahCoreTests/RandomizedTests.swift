import Foundation
import Testing
@testable import FerahCore

/// "A'yı sil, B'ye dokunma": rastgele evler kurar, rastgele bir seçimi siler ve seçilmeyen her şeyi
/// önce ve sonra bayt bayt karşılaştırır. Neyin silinebileceğini test kendisi bilir, sınanan kodun yanıtına güvenmez.
@Suite("Seçilmeyen hiçbir şey zarar görmez")
struct RandomizedTests {
    /// Uzun koşu için: `FERAH_ROUNDS=200 swift test --filter RandomizedTests`
    static let rounds = ProcessInfo.processInfo.environment["FERAH_ROUNDS"].flatMap(Int.init) ?? 6

    @Test("Yalnızca seçilen silinir", arguments: 0..<8)
    func onlySelectedDisappears(seed: Int) throws {
        var random = Seeded(state: UInt64(seed + 1) &* 7919)
        var kept = 0, gone = 0
        for round in 1...Self.rounds {
            let label = "tohum \(seed) tur \(round)"
            let house = RandomHouse(using: &random)
            let home = house.fake.home

            let parts = CacheKind.allCases.flatMap { house.fake.scan($0).parts }.filter { _ in Bool.random(using: &random) }
            // Bazı turlarda seçimden sonra, onay ekranından önce bir projenin yerine kullanıcının klasörü geçer.
            if round % 6 == 3, let project = parts.flatMap(\.targets).filter({ $0.folder != nil }).randomElement(using: &random) {
                try house.replace(project.components.joined(separator: "/"))
            }
            let approved = CleanupEngine(home: home, inspector: FakeInspector()).review(parts).filter(\.canClean).map(\.part)
            var selected: [String] = []
            for target in approved.flatMap(\.targets) {
                guard target.folder != nil else {
                    selected += house.cacheFolders[target.kind] ?? []
                    continue
                }
                let folder = target.components.joined(separator: "/")
                #expect(house.cacheFolders[target.kind]?.contains(folder) == true, "\(label): önbellek olmayan sunuldu \(folder)")
                selected.append(folder)
            }
            // Turların yarısında onaydan sonra araya bir olay girer.
            let disturbed = round.isMultiple(of: 2) ? selected.randomElement(using: &random) : nil
            if let disturbed { try house.disturb(disturbed, selected: &selected, using: &random) }

            let before = snapshot(home.path)
            for folder in approved.flatMap(\.folders) { _ = try? SafeDeleter(home: home).delete(folder) }
            let after = snapshot(home.path)

            let roots = selected.map(house.fake.path)
            func isSelected(_ path: String) -> Bool {
                !path.contains(RandomHouse.lateName) && roots.contains { path == $0 || path.hasPrefix($0 + "/") }
            }
            for (path, entry) in before where !isSelected(path) {
                kept += 1
                if after[path] != entry { Issue.record("\(label): ZARAR GÖRDÜ, \(after[path] == nil ? "silindi" : "değişti"): \(path)") }
            }
            guard disturbed == nil else { continue }
            gone += before.keys.filter(isSelected).count
            // Aynı dosyanın adları ayrı ayrı seçilmiş iki klasördeyse, ilkini silince ikincisi "değişmiş" görünür ve bırakılır.
            func folder(of path: String) -> String? {
                approved.flatMap(\.targets).map { house.fake.path($0.components.joined(separator: "/")) }.first { path.hasPrefix($0 + "/") }
            }
            for (path, entry) in after where isSelected(path) && entry.type == S_IFREG {
                let folders = Set(before.filter { $0.value.inode == entry.inode && isSelected($0.key) }.compactMap { folder(of: $0.key) })
                if folders.count < 2 { Issue.record("\(label): seçildiği halde kaldı: \(path)") }
            }
        }
        #expect(kept > 0 && gone > 0)
    }
}

/// Aynı tohum aynı evi kurar; hata çıkarsa tur yeniden üretilebilir.
private struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

private struct Entry: Equatable {
    let type: mode_t
    let mode: mode_t
    let inode: ino_t
    var modified = 0
    var data: Data?
    var link: String?
}

private func snapshot(_ root: String) -> [String: Entry] {
    var entries: [String: Entry] = [:]
    func walk(_ path: String) {
        var info = stat()
        guard lstat(path, &info) == 0 else { return }
        var entry = Entry(type: info.st_mode & S_IFMT, mode: info.st_mode & 0o7777, inode: info.st_ino)
        switch entry.type {
        case S_IFREG:
            entry.data = FileManager.default.contents(atPath: path)
            entry.modified = info.st_mtimespec.tv_sec
        case S_IFLNK:
            entry.link = try? FileManager.default.destinationOfSymbolicLink(atPath: path)
        case S_IFDIR:
            for name in (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? [] { walk(path + "/" + name) }
        default:
            break
        }
        entries[path] = entry
    }
    walk(root)
    return entries
}

/// Önbelleklerin yanında, içinde ve arkasında kullanıcının kendi dosyaları olan sahte ev.
private struct RandomHouse {
    /// Onaydan sonra seçilen klasörün içine giren şeyin adı.
    static let lateName = "SONRADAN"
    static let names = [
        "a b", "-rf", "..x", "ğüşıöç", "satır\nsonu", "*", "$HOME", "~", "Application Support", "node_modules", ".gizli", "é",
    ]
    static let personal = [
        ".claude", ".gemini", ".ssh", "Documents/proje", "Desktop/App-abcdefghijklmnopqrstuvwxyzab",
        "Library/Application Support/Spotify", "Library/Caches/com.spotify.client2", "Library/Caches/com.spotify",
        "Library/Caches/pipx", "Library/Caches/baska", "Library/Developer/Xcode/Archives", "Library/Developer/Xcode/UserData",
        "Library/Developer/Xcode/DerivedData2", "Library/Developer/CoreSimulator/Devices", ".npm/_logs", ".npm/_npx",
        ".gradle/wrapper", ".gradle/caches2", ".gradle/init.d", ".cache/uv2", ".cache/baska", ".android/avd",
    ]
    /// Kullanıcının önbelleğin içine koyduğu, adı aracınkine benzeyen klasörler.
    static let lookalikes: [CacheKind: [String]] = [
        .xcodeBuilds: ["BenimProjem", "Yedek-abc", "Buyuk-ABCDEFGHIJKLMNOPQRSTUVWXYZAB", "Uzun-abcdefghijklmnopqrstuvwxyzabc"],
        .deviceSupport: ["fotograflar", "17.2", "iPhone yedek (1)"],
        .npm: ["notlar", "content-v2-yedek", "_lastverified"], .gradle: ["projem", "8", "files-2025..12", "gc.properties"],
        .pip: ["wheels2", "http.txt", "CACHEDIR.TAG"], .uv: ["archive", "projem", "wheels-v5-yedek", ".lock"],
    ]
    static let caches: [CacheKind: [String]] = [
        .xcodeBuilds: ["App-abcdefghijklmnopqrstuvwxyzab", "Bir App-abcdefghijklmnopqrstuvwxyzaa", "ModuleCache.noindex", "SDKStatCaches.noindex"],
        .deviceSupport: ["iPhone18,3 27.2.1 (24B156)", "17.2 (21C62) arm64e"],
        .spotify: ["Data", "Browser", "Storage"], .npm: ["content-v2", "index-v5", "tmp"],
        .gradle: ["modules-2", "8.14", "jars-9", "build-cache-1"], .pip: ["http-v2", "wheels"],
        .uv: ["archive-v0", "wheels-v5", "simple-v18"],
    ]

    let fake = FakeHome()
    private(set) var cacheFolders: [CacheKind: [String]] = [:]
    private var personalFiles: [String] = []

    init(using random: inout Seeded) {
        for folder in Self.personal + ["Documents/tasinan", "Documents/tek"] { fill(folder, isCache: false, using: &random) }
        for kind in CacheKind.allCases where Int.random(in: 0..<5, using: &random) > 0 {
            let base = kind.definition.path.joined(separator: "/") + "/"
            for name in Self.lookalikes[kind] ?? [] where Bool.random(using: &random) {
                fill(base + name, isCache: false, using: &random)
            }
            for name in Self.caches[kind]! where Int.random(in: 0..<4, using: &random) > 0 {
                fill(base + name, isCache: true, using: &random)
                if kind == .deviceSupport { fill(base + name + "/Symbols", isCache: true, using: &random) }
                cacheFolders[kind, default: []].append(base + name)
            }
        }
    }

    private mutating func fill(_ root: String, isCache: Bool, using random: inout Seeded) {
        fake.folder(root)
        var folders = [root]
        func path(_ suffix: String) -> String {
            folders.randomElement(using: &random)! + "/" + Self.names.randomElement(using: &random)! + suffix
        }
        for number in 0..<Int.random(in: 1...3, using: &random) {
            let folder = path("\(number)")
            fake.folder(folder)
            folders.append(folder)
        }
        for number in 0..<Int.random(in: 1...5, using: &random) {
            let file = path("f\(number)")
            // Önbellek kişisel dosyalara bağlantı da verebilir; bağlantı silinir, gösterdiği yer kalır.
            switch isCache ? Int.random(in: 0..<6, using: &random) : 5 {
            case 0: fake.link(file, to: fake.path(personalFiles.randomElement(using: &random)!))
            case 1: fake.link(file, to: fake.path(Self.personal.randomElement(using: &random)!))
            case 2: precondition(link(fake.path(personalFiles.randomElement(using: &random)!), fake.path(file)) == 0)
            default:
                let data = Data((0..<Int.random(in: 1...900, using: &random)).map { _ in UInt8.random(in: 0...255, using: &random) })
                try! data.write(to: URL(filePath: fake.path(file)))
                if !isCache { personalFiles.append(file) }
            }
        }
        if isCache, Int.random(in: 0..<4, using: &random) == 0 { fake.chmod(folders.last!, 0o500) }
    }

    /// Onaydan sonra, silmeden önce araya giren bir olay.
    func disturb(_ folder: String, selected: inout [String], using random: inout Seeded) throws {
        let files = FileManager.default
        let late = fake.path(folder + "/" + Self.lateName)
        switch Int.random(in: 0..<5, using: &random) {
        case 0:
            try files.moveItem(atPath: fake.path("Documents/tasinan"), toPath: late)
        case 1:
            try files.moveItem(atPath: fake.path(personalFiles.last { $0.hasPrefix("Documents/tek/") }!), toPath: late)
        case 2:
            try Data("yeni".utf8).write(to: URL(filePath: late))
        case 3:
            try files.moveItem(atPath: fake.path(folder), toPath: fake.path("Kenara"))
            fake.link(folder, to: fake.path("Documents"))
            selected.removeAll { $0 == folder }
        default:
            try replace(folder)
            selected.removeAll { $0 == folder }
        }
    }

    /// Aynı ada kullanıcının klasörü geçer: artık seçilen şey değildir.
    func replace(_ folder: String) throws {
        try FileManager.default.moveItem(atPath: fake.path(folder), toPath: fake.path("Kenara"))
        try FileManager.default.moveItem(atPath: fake.path("Documents/tasinan"), toPath: fake.path(folder))
    }
}
