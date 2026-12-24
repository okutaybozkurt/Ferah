import Foundation
import Testing
@testable import FerahCore

@Suite("İzin listesi")
struct AllowListTests {
    let fake = FakeHome()

    @Test("Listede olmayan yollar reddedilir", arguments: [
        "", "/", ".claude", ".claude/projects", ".gemini", "Library", "Library/Application Support",
        "Library/Application Support/Code", "Library/Caches", "Library/Caches/com.apple.Safari",
        "Library/Caches/com.spotify.client.yedek", "Library/Caches/com.spotify.client/Data",
        "Library/Developer/Xcode", "Library/Developer/Xcode/Archives", "Library/Developer/Xcode/DerivedData",
        "Library/Developer/Xcode/DerivedData/App-aaaaaaaaaaaaaaaaaaaaaaaaaaaa/Build", "Library/Developer/Xcode/DerivedDataEski/App-aaaaaaaaaaaaaaaaaaaaaaaaaaaa",
        "Library/Developer/Xcode/iOS DeviceSupport", "Library/Developer/CoreSimulator",
        "Library/Containers/com.docker.docker", ".android/avd", ".npm", ".npm/_npx", ".gradle", ".gradle/wrapper",
        ".cache", ".cache/huggingface", "Desktop", "Desktop/proje", "Documents",
        "Library/Developer/Xcode/DerivedData/..", "Library/Developer/Xcode/DerivedData/.",
        "Library/Developer/Xcode/DerivedData/", "Library/Developer/Xcode/DerivedData//App-aaaaaaaaaaaaaaaaaaaaaaaaaaaa",
        "Library/Caches/pip/", "Library/Caches/pip/../com.apple.Safari", ".cache/uv/../../.claude",
        "library/caches/pip",
    ])
    func rejectsUnlisted(_ relative: String) {
        #expect(DeletionTarget(absolutePath: fake.path(relative), home: fake.home) == nil)
    }

    @Test("Ev klasörü dışındaki yollar reddedilir")
    func rejectsOutsideHome() {
        for path in ["/", "/etc", "Library/Caches/pip", fake.home.path, fake.home.path + "2/Library/Caches/pip",
                     "/Users/baskasi/Library/Caches/pip"] {
            #expect(DeletionTarget(absolutePath: path, home: fake.home) == nil, "\(path)")
        }
    }

    @Test("Listedeki her tür kendi yoluyla birebir eşleşir")
    func acceptsListed() {
        for kind in CacheKind.allCases {
            let names: [CacheKind: String] = [
                .xcodeBuilds: "Öğrenci App-aaaaaaaaaaaaaaaaaaaaaaaaaaaa", .deviceSupport: "iPhone18,3 27.2.1 (24B156)",
            ]
            let folder = names[kind]
            #expect((folder != nil) == (kind.definition.layout == .perFolder))
            let target = DeletionTarget(kind: kind, folder: folder)
            #expect(target != nil)
            #expect(DeletionTarget(absolutePath: fake.home.path(appending: target!.components), home: fake.home) == target)
        }
    }

    @Test("Alt klasör adıyla yukarı çıkılamaz", arguments: ["", ".", "..", "../..", "a/b", "/etc", "a\0b"])
    func rejectsTrickyFolderNames(_ name: String) {
        #expect(DeletionTarget(kind: .xcodeBuilds, folder: name) == nil)
    }

    @Test("Aracın açmadığı alt klasör hedef olamaz")
    func acceptsOnlyToolFolders() {
        let suffix = String(repeating: "k", count: 28)
        func accepts(_ kind: CacheKind, _ name: String) -> Bool { DeletionTarget(kind: kind, folder: name) != nil }
        for name in ["Runner-\(suffix)", "Benim-Uygulamam-\(suffix)", "ModuleCache.noindex", "CompilationCache.noindex"] {
            #expect(accepts(.xcodeBuilds, name), "\(name)")
        }
        for name in [
            "Projem", "Projem.noindex", "kaynak-kodum", "-\(suffix)", "App-\(suffix)k", "App-\(suffix.dropLast())",
            "App-\(suffix.uppercased())", "App-\(suffix)\n", "App-\(suffix) kopyası", "27.2 (24B156)",
        ] { #expect(!accepts(.xcodeBuilds, name), "\(name)") }
        for name in ["17.2 (21C62)", "17.2 (21C62) arm64e", "iPad14,1 18.0 (22A5282m)", "iPhone18,3 27.2.1 (24B156)"] {
            #expect(accepts(.deviceSupport, name), "\(name)")
        }
        for name in [
            "Yedeklerim", "iPhone18,3", "17.2", "notlar (eski)", "ModuleCache.noindex", "Mobil 2 (Yedek)", "2 (3)",
            "Proje 17.2 (21C62)", "17.2 (21C62) kopyası", "17.2 (21C62)/x",
        ] {
            #expect(!accepts(.deviceSupport, name), "\(name)")
        }
    }

    @Test("DerivedData bütün olarak, tekil önbellekler parça parça hedef olamaz")
    func layoutIsEnforced() {
        #expect(DeletionTarget(kind: .xcodeBuilds) == nil)
        #expect(DeletionTarget(kind: .pip, folder: "http") == nil)
    }

    @Test("Bütün olarak boşaltılan önbellekte yalnızca aracın kendi adları silinebilir")
    func wholeCachesKnowTheirOwnNames() throws {
        let own: [CacheKind: [String]] = [
            .pip: ["http", "http-v2", "wheels", "selfcheck"],
            .npm: ["content-v2", "index-v5", "tmp", "_lastverified"],
            .gradle: ["8.14", "8.10.2", "9.0.0-rc-1", "modules-2", "jars-9", "journal-1", "build-cache-1", "files-2.1", "CACHEDIR.TAG", "user-id.txt.lock"],
            .uv: ["archive-v0", "simple-v28", "sdists-v11", "wheels-v8", "built-wheels-v3", "git-v2", "CACHEDIR.TAG", ".gitignore", ".lock", ".tmpAb12"],
        ]
        for (kind, names) in own {
            let target = try #require(DeletionTarget(kind: kind))
            for name in names {
                let isFile = [".TAG", ".lock", ".gitignore", "_lastverified"].contains(where: name.hasSuffix)
                #expect(target.covers(name, isFile ? .file : .folder), "\(kind): \(name)")
                // Aynı adda başka türden bir şeyi araç açmamıştır; bağlantı hiçbir zaman kabul edilmez.
                if !name.hasPrefix(".tmp") { #expect(!target.covers(name, isFile ? .folder : .file), "\(kind): \(name)") }
                #expect(!target.covers(name, .other), "\(kind): \(name)")
            }
            for name in ["projem", "proje-v2", "wheels-yedek", "kaynak.swift", "8", "8.14 kopyası", "modules-2\n", "\nkeyrings", ".git", "", "files-2025..12", "jars-9."] {
                for type in [EntryType.folder, .file, .unknown] { #expect(!target.covers(name, type), "\(kind): \(name)") }
            }
        }
        // Adları doğrulanamayan tek tür; docs/safety.md'de sınır olarak yazılıdır.
        #expect(CacheKind.allCases.filter { $0.definition.nameRule == nil } == [.spotify])
    }

    @Test("Katalogdaki yollar istenen listeyle aynı")
    func catalogIsExactlyTheAgreedList() {
        #expect(Set(CacheKind.allCases.map { $0.definition.path.joined(separator: "/") }) == [
            "Library/Developer/Xcode/DerivedData", "Library/Developer/Xcode/iOS DeviceSupport",
            "Library/Caches/com.spotify.client", ".npm/_cacache", ".gradle/caches", "Library/Caches/pip", ".cache/uv",
        ])
    }

    @Test("Her öğe ne silinir, ne kalır, sonra ne olur sorularını yanıtlar")
    func everyKindExplainsItself() {
        for definition in CacheKind.allCases.map(\.definition) {
            for text in [definition.explanation, definition.removes, definition.keeps, definition.afterwards] {
                #expect(text.count > 15 && text.hasSuffix("."), "\(definition.name): \(text)")
            }
        }
    }

    @Test("Silme çağrıları yalnızca SafeDeleter içinde")
    func deletionCodeLivesInOnePlace() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let calls = ["unlink", "rmdir", "removeItem", "trashItem", "remove(at", "replaceItem", "moveItem", "Process("]
        var checked = 0
        for folder in ["FerahCore/Sources", "App"] {
            let files = FileManager.default.enumerator(at: root.appending(path: folder), includingPropertiesForKeys: nil)
            for case let file as URL in files! where file.pathExtension == "swift" {
                checked += 1
                guard file.lastPathComponent != "SafeDeleter.swift" else { continue }
                let source = try String(contentsOf: file, encoding: .utf8)
                for call in calls { #expect(!source.contains(call), "\(file.lastPathComponent): \(call)") }
            }
        }
        #expect(checked > 8)
    }
}
