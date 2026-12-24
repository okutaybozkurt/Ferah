import Foundation
import Testing
@testable import FerahCore

@Suite("Tarama")
struct ScannerTests {
    let fake = FakeHome()
    let derived = "Library/Developer/Xcode/DerivedData"

    func project(_ folder: String, workspace: String?, lastUse: Date = .now, bytes: Int = 8192) {
        fake.file("\(derived)/\(folder)/Build/urun", bytes: bytes)
        guard let workspace else { return }
        let info: NSDictionary = ["WorkspacePath": workspace, "LastAccessedDate": lastUse]
        info.write(toFile: fake.path("\(derived)/\(folder)/info.plist"), atomically: true)
    }

    @Test("Boyut du ile aynı: seyrek dosya, çift bağlantı ve kısayol dahil")
    func matchesDu() throws {
        let base = "Library/Caches/pip/http"
        for index in 0..<40 { fake.file("\(base)/k\(index % 5)/f\(index)", bytes: index * 3_000) }
        link(fake.path("\(base)/k0/f5"), fake.path("\(base)/k1/ayni-dosya"))
        fake.link("\(base)/kisayol", to: "/usr")
        // Docker.raw gibi: görünen boyutu 5 GB, diskte neredeyse hiç yer kaplamaz.
        let sparse = open(fake.file("\(base)/seyrek"), O_WRONLY)
        ftruncate(sparse, 5 << 30)
        close(sparse)

        let row = fake.scan(.pip)
        #expect(row.state == .measured)
        #expect(row.size.bytes == du(fake.path(base)))
        #expect(row.size.bytes < 10 << 20)
    }

    @Test("Okunamayan klasör 0 GB değil, erişim yok")
    func reportsNoAccess() {
        fake.file("Library/Caches/pip/http/a")
        fake.chmod("Library/Caches/pip", 0o000)
        #expect(fake.scan(.pip).state == .noAccess)
        fake.file(".android/avd/a")
        fake.chmod(".android/avd", 0o000)
        #expect(Scanner(home: fake.home).scan(InfoKind.androidEmulator).state == .noAccess)
    }

    @Test("Docker'ın görünen değil, diskte kapladığı boyut gösterilir")
    func measuresDockerDisk() {
        let scanner = Scanner(home: fake.home)
        #expect(scanner.scan(InfoKind.docker).state == .empty)
        let disk = open(fake.file(InfoKind.docker.definition.path.joined(separator: "/"), bytes: 1 << 20), O_WRONLY)
        ftruncate(disk, 400 << 30)
        close(disk)
        let row = scanner.scan(InfoKind.docker)
        #expect(row.state == .measured)
        #expect(row.size.bytes >= 1 << 20 && row.size.bytes < 10 << 20)
    }

    @Test("Bir kısmı okunamayan klasör bunu belirtir")
    func reportsPartialAccess() {
        fake.file("Library/Caches/pip/http/acik/a")
        fake.file("Library/Caches/pip/http/kapali/a")
        fake.chmod("Library/Caches/pip/http/kapali", 0o000)
        let row = fake.scan(.pip)
        #expect(row.state == .measured)
        #expect(row.size.unreadable == 1)
    }

    @Test("Okunamayan proje '0 MB' görünmez ve seçilemez")
    func unreadableProjectIsNotSelectable() {
        fake.file("\(derived)/Kapali-aaaaaaaaaaaaaaaaaaaaaaaaaaaa/Build/x")
        fake.chmod("\(derived)/Kapali-aaaaaaaaaaaaaaaaaaaaaaaaaaaa", 0o000)
        let part = fake.scan(.xcodeBuilds).parts.first
        #expect(part?.size.text == "No access")
        #expect(part?.isSelectable == false)
    }

    @Test("Okunamayan ortak klasör gruba karışıp seçilebilir olmaz")
    func unreadableMemberStaysOutOfGroup() {
        fake.file("\(derived)/ModuleCache.noindex/x")
        fake.file("\(derived)/SDKStatCaches.noindex/x")
        fake.chmod("\(derived)/SDKStatCaches.noindex", 0o000)
        let parts = fake.scan(.xcodeBuilds).parts
        #expect(parts.filter(\.isSelectable).flatMap(\.folderNames) == ["ModuleCache.noindex"])
        #expect(parts.first { !$0.isSelectable }?.title == "SDKStatCaches.noindex")
    }

    @Test("Xcode'un açmadığı klasör seçenek olarak sunulmaz, adı söylenir")
    func unknownFolderIsNotOffered() {
        fake.file("\(derived)/Projem.noindex/kaynak.swift")
        #expect(fake.scan(.xcodeBuilds).state == .measured)
        fake.file("\(derived)/ModuleCache.noindex/x")
        let row = fake.scan(.xcodeBuilds)
        #expect(row.parts.map(\.title) == ["Shared build files"])
        #expect(row.unrecognized == ["Projem.noindex"])
    }

    @Test("Adı benzese de iPhone dosyası içermeyen klasör sunulmaz")
    func deviceSupportNeedsItsContents() {
        let base = "Library/Developer/Xcode/iOS DeviceSupport"
        fake.file("\(base)/iPhone18,3 27.2.1 (24B156)/Symbols/usr/lib/dyld")
        fake.file("\(base)/17.2 (21C62)/kaynak.swift")
        fake.file("\(base)/Mobil 2 (Yedek)/Symbols/kaynak.swift")
        let row = fake.scan(.deviceSupport)
        #expect(row.parts.map(\.title) == ["iPhone18,3 27.2.1 (24B156)"])
        #expect(row.unrecognized == ["17.2 (21C62)", "Mobil 2 (Yedek)"])

        // Taramadan sonra içi değiştirilirse onay ekranında da seçilemez.
        rename(fake.path("\(base)/iPhone18,3 27.2.1 (24B156)/Symbols"), fake.path("\(base)/iPhone18,3 27.2.1 (24B156)/x"))
        #expect(CleanupEngine(home: fake.home, inspector: FakeInspector()).review(row.parts).map(\.canClean) == [false])
    }

    @Test("İçi görülemeyen iPhone klasörü '0 MB' değil, erişim yok")
    func reportsClosedDeviceSupport() {
        let folder = "Library/Developer/Xcode/iOS DeviceSupport/17.2 (21C62)"
        fake.file("\(folder)/Symbols/a")
        fake.chmod(folder, 0o444)
        let row = fake.scan(.deviceSupport)
        #expect(row.unrecognized.isEmpty)
        #expect(row.size.unreadable > 0 && row.size.text == "No access")
        #expect(row.parts.map(\.isSelectable) == [false])
    }

    @Test("Bağlantının arkasındaki proje silinmiş sayılmaz")
    func linkedProjectIsNotGone() {
        // Harici diskteki proje klasörüne kısayol; disk takılı değil.
        fake.link("Projeler", to: "/Volumes/ferah-olmayan-disk/Projeler")
        #expect(!DirectoryMeter.isMissing(fake.path("Projeler/Sayac.xcodeproj")))
        #expect(DirectoryMeter.isMissing(fake.path("Silinen/Sayac.xcodeproj")))
        #expect(!DirectoryMeter.isMissing(fake.home.path))
        #expect(DirectoryMeter.isMissing("/tmp/ferah-olmayan/Sayac.xcodeproj"))
    }

    @Test("İçi görülemeyen klasör 'boş' sayılmaz")
    func reportsUnlistableFolders() {
        // Okuma izni var, içine girme izni yok: adlar görünür, dosyalara bakılamaz.
        project("Kapali-aaaaaaaaaaaaaaaaaaaaaaaaaaaa", workspace: nil)
        fake.chmod(derived, 0o444)
        #expect(fake.scan(.xcodeBuilds).state == .noAccess)

        fake.file(".android/avd/telefon/disk")
        fake.chmod(".android/avd/telefon", 0o000)
        let row = Scanner(home: fake.home).scan(InfoKind.androidEmulator)
        #expect(row.state == .measured)
        #expect(row.size.text == "No access")
    }

    @Test("Bağlantı olan proje bilgisi okunmaz")
    func ignoresLinkedProjectInfo() {
        let folder = "Sayac-aaaaaaaaaaaaaaaaaaaaaaaaaaaa"
        project(folder, workspace: nil)
        let info: NSDictionary = ["WorkspacePath": "/gizli/Yanlis.xcodeproj"]
        info.write(toFile: fake.outside("info.plist"), atomically: true)
        fake.link("\(derived)/\(folder)/info.plist", to: fake.outside("info.plist"))
        #expect(fake.scan(.xcodeBuilds).parts.map(\.title) == ["Sayac"])

        // Docker'ın yolundaki bir klasör bağlantıysa oradan ölçüm yapılmaz.
        FakeHome.write(fake.outside("docker/Data/vms/0/data/Docker.raw"))
        fake.link("Library/Containers/com.docker.docker", to: fake.outside("docker"))
        #expect(Scanner(home: fake.home).scan(InfoKind.docker).state == .redirected)
    }

    @Test("Boş, eksik ve yönlendirilmiş klasörler ayırt edilir")
    func distinguishesStates() {
        #expect(fake.scan(.pip).state == .empty)
        fake.folder(".cache/uv")
        #expect(fake.scan(.uv).state == .empty)
        fake.file("Desktop/proje/a")
        fake.link(".gradle/caches", to: fake.path("Desktop/proje"))
        #expect(fake.scan(.gradle).state == .redirected)
    }

    @Test("Flutter projeleri 'Runner' yerine kendi adıyla görünür")
    func namesProjects() {
        #expect(XcodeProject.name(forWorkspace: "/Users/x/Desktop/ornek-mobil/ios/Runner.xcworkspace") == "ornek-mobil")
        #expect(XcodeProject.name(forWorkspace: "/Users/x/Sayac/Sayac.xcodeproj") == "Sayac")
        #expect(XcodeProject.name(forWorkspace: "/Runner.xcworkspace") == "Runner")
        #expect(XcodeProject.name(forWorkspace: "/Users/x/paket") == "paket")
    }

    @Test("DerivedData proje proje, büyükten küçüğe ve tarihiyle listelenir")
    func listsProjects() throws {
        fake.file("Desktop/canli/ios/Runner.xcworkspace/contents")
        let suffix = String(repeating: "a", count: 28)
        let date = Date.now.addingTimeInterval(-10 * 86_400)
        project("Runner-\(suffix)", workspace: fake.path("Desktop/canli/ios/Runner.xcworkspace"), lastUse: date, bytes: 900_000)
        project("Eski-\(suffix)", workspace: fake.path("Desktop/silinmis/Eski.xcodeproj"), bytes: 500_000)
        project("Sayac-\(suffix)", workspace: nil, bytes: 300_000)
        project("Pods-\(suffix)", workspace: nil)
        project("Runner-\(suffix.dropLast())b", workspace: nil)
        fake.file("\(derived)/ModuleCache.noindex/x")
        fake.file("\(derived)/SDKStatCaches.noindex/x")
        fake.link("\(derived)/Baglanti-\(suffix)", to: fake.path("Desktop/canli"))

        fake.file("\(derived)/notlar.txt")
        fake.file("\(derived)/.DS_Store")

        let row = fake.scan(.xcodeBuilds)
        #expect(row.unrecognized == ["Baglanti-\(suffix)", "notlar.txt"])
        #expect(row.parts.prefix(3).map(\.title) == ["canli", "Eski", "Sayac"])
        #expect(Set(row.parts.dropFirst(3).map(\.title)) == ["Shared build files", "Builds without a name"])
        #expect(row.parts.map(\.isOrphan) == [false, true, false, false, false])
        guard case .used(let used)? = row.parts.first?.lastActivity else { Issue.record("tarih yok"); return }
        #expect(abs(used.timeIntervalSince(date)) < 2)
        #expect(row.parts.first { $0.title == "Shared build files" }?.targets.count == 2)
        #expect(row.parts.first { $0.title == "Builds without a name" }?.targets.count == 2)
        #expect(row.size.bytes == row.parts.reduce(0) { $0 + $1.size.bytes })
    }

    @Test("Projenin içinde ne olduğu ve neyin geri gelmeyeceği doğru gösterilir")
    func listsContents() throws {
        let folder = "\(derived)/Sayac-\(String(repeating: "a", count: 28))"
        fake.file("\(folder)/Build/Intermediates.noindex/a", bytes: 900_000)
        fake.file("\(folder)/Build/Products/Logs/b", bytes: 200_000)
        fake.file("\(folder)/Index.noindex/c", bytes: 300_000)
        fake.file("\(folder)/SourcePackages/d", bytes: 200_000)
        fake.file("\(folder)/Logs/Test/rapor.xcresult/e", bytes: 100_000)
        fake.file("\(folder)/notlarim.txt", bytes: 5000)
        fake.folder("\(folder)/Bos")
        fake.file("\(derived)/ModuleCache.noindex/Logs/x", bytes: 50_000)

        let row = fake.scan(.xcodeBuilds)
        let contents = try #require(row.parts.first { $0.title == "Sayac" }).contents
        #expect(contents.map(\.content.name) == [
            "Build files", "Search index", "Swift packages", "Old build logs and test reports", "Other files",
        ])
        // Tanınmayan bir şey için "geri gelir" denmez.
        #expect(contents.map(\.content.comesBack) == [true, true, true, false, false])
        #expect(contents.map(\.size.files) == [2, 1, 1, 1, 1])
        #expect(contents[1].size.bytes == du(fake.path("\(folder)/Index.noindex")))
        #expect(contents[3].size.bytes == du(fake.path("\(folder)/Logs")))
        #expect(contents.reduce(0) { $0 + $1.size.bytes } == row.parts.first { $0.title == "Sayac" }?.size.bytes)
        #expect(row.parts.first { $0.title == "Shared build files" }?.contents.map(\.content.name) == ["Build files"])
    }

    @Test("Her türde bölümlerin toplamı parçanın boyutudur ve açıkta dosya kalmaz")
    func contentsAddUp() {
        let samples: [CacheKind: String] = [
            .xcodeBuilds: "App-\(String(repeating: "a", count: 28))", .deviceSupport: "17.2 (21C62)", .spotify: "Data",
            .npm: "content-v2", .gradle: "modules-2", .pip: "http-v2", .uv: "archive-v0",
        ]
        for (kind, name) in samples {
            let base = kind.definition.path.joined(separator: "/") + "/" + name
            fake.file("\(base)/Symbols/a", bytes: 70_000)
            fake.file("\(base)/b", bytes: 30_000)
            let parts = fake.scan(kind).parts
            #expect(parts.count == 1)
            for part in parts {
                #expect(part.contents.reduce(0) { $0 + $1.size.files } == part.size.files, "\(kind)")
                #expect(part.contents.reduce(0) { $0 + $1.size.bytes } == part.size.bytes, "\(kind)")
            }
            // Son bölüm adsızdır: listede olmayan bir ad da bir yere düşer.
            #expect(kind.definition.contents.last?.folders.isEmpty == true)
        }
    }

    @Test("Okunamayan bölümün boyutu tammış gibi gösterilmez")
    func unreadableContentIsMarked() throws {
        let folder = "\(derived)/Sayac-\(String(repeating: "a", count: 28))"
        fake.file("\(folder)/Build/a")
        fake.file("\(folder)/Logs/Test/b")
        fake.chmod("\(folder)/Logs/Test", 0)
        let contents = try #require(fake.scan(.xcodeBuilds).parts.first).contents
        #expect(contents.map(\.size.unreadable) == [0, 1])
    }

    @Test("Öneri yalnızca bilinen tarihe dayanır")
    func advises() throws {
        func part(_ activity: LastActivity?, isOrphan: Bool = false) -> CachePart {
            CachePart(id: "x", title: "x", detail: nil, folders: [], lastActivity: activity, isOrphan: isOrphan)
        }
        let now = Date.now
        func ago(_ days: Double) -> Date { now.addingTimeInterval(-days * 86_400) }
        #expect(part(.used(ago(0))).advice(now: now) == .inUse)
        #expect(part(.changed(ago(6))).advice(now: now) == .inUse)
        #expect(part(.used(ago(8))).advice(now: now) == nil)
        #expect(part(.used(ago(31))).advice(now: now) == .unused)
        // Eski dosya tarihi "kullanılmıyor" demek değildir.
        #expect(part(.changed(ago(400))).advice(now: now) == nil)
        #expect(part(nil).advice(now: now) == nil)
        #expect(part(.used(ago(0)), isOrphan: true).advice(now: now) == .leftover)
        // Eski iOS sürümü son günlerde kullanıldıysa hâlâ gerekiyordur.
        var old = part(.changed(ago(3)))
        old.isSuperseded = true
        #expect(old.advice(now: now) == .inUse)
        old = part(.changed(ago(10)))
        old.isSuperseded = true
        #expect(old.advice(now: now) == .superseded)
    }

    @Test("Aynı cihazın eski iOS sürümü ayırt edilir, emin olunamayan işaretlenmez")
    func findsSupersededVersions() {
        let base = "Library/Developer/Xcode/iOS DeviceSupport"
        for folder in [
            "iPhone18,3 27.2.1 (24B156)", "iPhone18,3 27.2 (24B80)", "iPhone18,3 9.3 (13E233)", "iPhone18,3 27.2.1 (24B5099a)",
            "iPad16,3 26.0 (23A341)", "17.2 (21C62)", "iPhone15,2 27.0 (24A335) arm64e", "iPhone15,2 26.1 (23B85)",
        ] { fake.file("\(base)/\(folder)/Symbols/a") }
        // Yenisi okunamıyorsa eskisi "gereksiz" sayılmaz.
        fake.file("\(base)/iPhone12,1 18.0 (22A1)/Symbols/a")
        fake.file("\(base)/iPhone12,1 26.0 (23A1)/Symbols/a")
        fake.chmod("\(base)/iPhone12,1 26.0 (23A1)", 0)

        let row = fake.scan(.deviceSupport)
        #expect(row.parts.count == 10)
        #expect(Set(row.parts.filter(\.isSuperseded).map(\.title)) == ["iPhone18,3 27.2 (24B80)", "iPhone18,3 9.3 (13E233)"])
        // Son günlerde kullanılmışsa "gerekmez" denmez.
        #expect(row.parts.first(where: \.isSuperseded)?.contents.map(\.fate) == [.returns])
        // Okunamayan parça eski sürüm olsa da önerilmez.
        let closed = "\(base)/iPhone18,3 9.3 (13E233)"
        try? FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(-20 * 86_400)], ofItemAtPath: fake.path("\(base)/iPhone18,3 27.2 (24B80)/Symbols/a"))
        fake.chmod(closed, 0)
        let suggestion = Suggestion(rows: [fake.scan(.deviceSupport)])
        #expect(suggestion.parts.map(\.title) == ["iPhone18,3 27.2 (24B80)"])
        #expect(suggestion.parts.first?.contents.map(\.fate) == [.unneeded])
    }

    @Test("Klasörü duran proje silinmiş sayılmaz; önbelleğin içindeki proje için 'dokunulmaz' denmez")
    func doesNotOverstateProjects() throws {
        let suffix = String(repeating: "a", count: 28)
        // Proje dosyası yeniden üretiliyor ya da başka dalda, ama klasörü yerinde.
        fake.file("Desktop/uretilen/kaynak.swift")
        project("Uretilen-\(suffix)", workspace: fake.path("Desktop/uretilen/uretilen.xcworkspace"))
        // Xcode'da açılmış bir paket kopyası, başka bir derleme klasörünün içinde.
        fake.file("\(derived)/Uretilen-\(suffix)/SourcePackages/checkouts/paket/Package.swift")
        project("paket-\(suffix)", workspace: fake.path("\(derived)/Uretilen-\(suffix)/SourcePackages/checkouts/paket"))
        project("ic-\(suffix)", workspace: fake.path("\(derived)/Uretilen-\(suffix)/SourcePackages/checkouts/paket/ic.xcodeproj"))
        let parts = fake.scan(.xcodeBuilds).parts
        #expect(parts.count == 3 && parts.allSatisfy { !$0.isOrphan })
        #expect(parts.filter { !$0.isProjectInCache }.map(\.title) == ["uretilen"])
        // Uyarı, projeyi içinde tutan parçada da çıkar ve o parça hiçbir zaman önerilmez.
        let holder = try #require(parts.first { $0.title == "uretilen" })
        #expect(holder.containedProjects.count == 2 && holder.containedProjects.allSatisfy { $0.hasSuffix("/checkouts/paket") })
        #expect(holder.advice() == nil)
        #expect(parts.filter { $0.title != "uretilen" }.allSatisfy { $0.containedProjects.isEmpty })
        // Paketin yazılı yolu klasörün kendisidir, üst klasörü değil.
        #expect(parts.allSatisfy { $0.projectPath?.hasSuffix("/checkouts") == false })
    }

    @Test("Öneri yalnızca gerçekten boşta kalanları içerir")
    func suggests() throws {
        fake.file("Desktop/canli/canli.xcodeproj/x")
        let suffix = String(repeating: "a", count: 28)
        let live = fake.path("Desktop/canli/canli.xcodeproj")
        project("Bugun-\(suffix)", workspace: live)
        let longAgo = Date.now.addingTimeInterval(-40 * 86_400)
        project("Eskimis-\(suffix)", workspace: live, lastUse: longAgo, bytes: 200_000)
        for file in ["Build/urun", "info.plist"] {
            try FileManager.default.setAttributes([.modificationDate: longAgo], ofItemAtPath: fake.path("\(derived)/Eskimis-\(suffix)/\(file)"))
        }
        // Xcode'da açılmamış ama komut satırından derlenmiş.
        project("Terminal-\(suffix)", workspace: live, lastUse: longAgo)
        project("Silinmis-\(suffix)", workspace: fake.path("Desktop/yok/yok.xcodeproj"), bytes: 100_000)
        project("Kapali-\(suffix)", workspace: fake.path("Desktop/yok/yok2.xcodeproj"))
        fake.chmod("\(derived)/Kapali-\(suffix)/Build", 0)
        fake.file("Library/Caches/pip/http-v2/a")

        let rows = CacheKind.allCases.map(fake.scan)
        let suggestion = Suggestion(rows: rows)
        let names = Set(suggestion.parts.flatMap(\.folderNames).map { $0.prefix { $0 != "-" } })
        #expect(names.isSuperset(of: ["Eskimis", "Silinmis"]) && names.isDisjoint(with: ["Bugun", "Terminal"]))
        #expect(suggestion.parts.allSatisfy { $0.isSelectable })
        #expect(!suggestion.parts.contains { $0.targets.first?.kind == .pip })
        #expect(suggestion.groups.map(\.advice) == [.leftover, .unused])
        #expect(suggestion.bytes == suggestion.parts.reduce(0) { $0 + $1.size.bytes })
        #expect(Suggestion(rows: []).parts.isEmpty)
    }

    @Test("Boyut ve tarihler kısa ve anlaşılır, sayılar kullanıcının diline göre yazılır")
    func formats() {
        let turkish = Locale(identifier: "tr_TR"), english = Locale(identifier: "en_US")
        #expect(SizeText.string(0) == "0 MB")
        #expect(SizeText.string(500) == "< 1 MB")
        #expect(SizeText.string(700 << 20) == "700 MB")
        #expect(SizeText.string(Int64(10.39 * Double(1 << 30)), locale: turkish) == "10,4 GB")
        #expect(SizeText.string(Int64(10.39 * Double(1 << 30)), locale: english) == "10.4 GB")
        #expect(SizeText.string(460 << 30) == "460 GB")
        #expect(SizeText.whole(Int64(54.9 * Double(1 << 30))) == "54 GB")
        let now = Date.now
        #expect(AgeText.string(now, now: now) == "today")
        #expect(AgeText.string(now.addingTimeInterval(-86_400), now: now) == "yesterday")
        #expect(AgeText.string(now.addingTimeInterval(-21 * 86_400), now: now) == "3 weeks ago")
    }
}
