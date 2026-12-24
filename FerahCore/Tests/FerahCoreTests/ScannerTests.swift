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

        let row = fake.scan(.xcodeBuilds)
        #expect(row.parts.prefix(3).map(\.title) == ["canli", "Eski", "Sayac"])
        #expect(Set(row.parts.dropFirst(3).map(\.title)) == ["Shared build files", "Builds without a name"])
        #expect(row.parts.map(\.isOrphan) == [false, true, false, false, false])
        guard case .used(let used)? = row.parts.first?.lastActivity else { Issue.record("tarih yok"); return }
        #expect(abs(used.timeIntervalSince(date)) < 2)
        #expect(row.parts.first { $0.id == "ortak" }?.targets.count == 2)
        #expect(row.parts.first { $0.id == "adsiz" }?.targets.count == 2)
        #expect(row.size.bytes == row.parts.reduce(0) { $0 + $1.size.bytes })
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
