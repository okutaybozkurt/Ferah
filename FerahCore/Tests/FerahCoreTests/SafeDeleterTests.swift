import Foundation
import Testing
@testable import FerahCore

@Suite("Güvenli silme")
struct SafeDeleterTests {
    let fake = FakeHome()
    let pip = DeletionTarget(kind: .pip)!
    let project = DeletionTarget(kind: .xcodeBuilds, folder: "App-aaaaaaaaaaaaaaaaaaaaaaaaaaaa")!
    let derived = "Library/Developer/Xcode/DerivedData"

    func delete(_ target: DeletionTarget) throws(DeletionError) -> DeletionReport {
        try SafeDeleter(home: fake.home).delete(scanned(target))
    }

    /// Klasörü taranmış sayar; ölçülemeyen durumlarda da silme kodunun kendi denetimi sınanabilsin.
    func scanned(_ target: DeletionTarget) -> ScannedFolder {
        (try? DirectoryMeter.scan(target, in: fake.home)) ?? DirectoryMeter.unreadable(target, in: fake.home)
    }

    @Test("Onaydan sonra aynı adla konan başka klasör silinmez")
    func refusesReplacedFolder() throws {
        fake.file("\(derived)/App-aaaaaaaaaaaaaaaaaaaaaaaaaaaa/Build/x")
        let approved = scanned(project)
        rename(fake.path("\(derived)/App-aaaaaaaaaaaaaaaaaaaaaaaaaaaa"), fake.path("\(derived)/App-aaaaaaaaaaaaaaaaaaaaaaaaaaaa-eski"))
        fake.file("\(derived)/App-aaaaaaaaaaaaaaaaaaaaaaaaaaaa/kaynak.swift")
        #expect(throws: DeletionError.changed) { try SafeDeleter(home: fake.home).delete(approved) }
        #expect(fake.exists("\(derived)/App-aaaaaaaaaaaaaaaaaaaaaaaaaaaa/kaynak.swift"))
    }

    @Test("Adı uysa da içi iPhone dosyası olmayan klasörü silme kodu da reddeder")
    func refusesUnrecognizedFolder() throws {
        let support = try #require(DeletionTarget(kind: .deviceSupport, folder: "17.2 (21C62)"))
        fake.file("Library/Developer/Xcode/iOS DeviceSupport/17.2 (21C62)/kaynak.swift")
        #expect(throws: DeletionError.notAllowed) { try delete(support) }
        // Aynı adda dosya veya bağlantı, klasörün yerini tutmaz.
        let symbols = "Library/Developer/Xcode/iOS DeviceSupport/17.2 (21C62)/Symbols"
        fake.file(symbols)
        #expect(throws: DeletionError.notAllowed) { try delete(support) }
        try FileManager.default.removeItem(atPath: fake.path(symbols))
        fake.link(symbols, to: "/usr/lib")
        #expect(throws: DeletionError.notAllowed) { try delete(support) }
        try FileManager.default.removeItem(atPath: fake.path(symbols))

        fake.file("\(symbols)/dyld")
        let approved = scanned(support)
        // Onaydan sonra içi değiştirilirse de silinmez.
        rename(fake.path(symbols), fake.path("Symbols"))
        #expect(throws: DeletionError.notAllowed) { try SafeDeleter(home: fake.home).delete(approved) }
        rename(fake.path("Symbols"), fake.path(symbols))
        #expect(try delete(support).failures == 0)
        #expect(!fake.exists("Library/Developer/Xcode/iOS DeviceSupport/17.2 (21C62)"))
    }

    @Test("Önbelleğe önceden konmuş proje ölçülmez, silinmez, yalnızca adı söylenir", arguments: [
        (CacheKind.pip, "wheels"), (.uv, "archive-v0"), (.npm, "content-v2"), (.gradle, "modules-2"),
    ])
    func keepsWhatTheToolDidNotMake(_ kind: CacheKind, _ own: String) throws {
        let base = kind.definition.path.joined(separator: "/")
        fake.file("\(base)/\(own)/a")
        let clean = fake.scan(kind).size
        fake.file("\(base)/projem/.git/config", bytes: 9 << 20)
        fake.file("\(base)/notlar.txt", bytes: 9 << 20)
        fake.link("\(base)/kisayol", to: fake.path("Desktop"))

        let row = fake.scan(kind)
        #expect(row.unrecognized == ["kisayol", "notlar.txt", "projem"])
        #expect(row.size.bytes == clean.bytes && row.size.files == 1)
        let report = try delete(#require(DeletionTarget(kind: kind)))
        #expect(report.failures == 0)
        #expect(!fake.exists("\(base)/\(own)"))
        #expect(["projem/.git/config", "notlar.txt", "kisayol"].allSatisfy { fake.exists("\(base)/\($0)") })
        // Geriye yalnızca kullanıcının koydukları kaldı: silinecek bir şey yok ama adları görünür.
        #expect(fake.scan(kind).state == .measured && fake.scan(kind).parts.isEmpty)
    }

    @Test("Alt klasör boşaldıktan sonra üst klasör taşınırsa durulur")
    func stopsWhenParentMovesLate() throws {
        fake.file("Library/Caches/pip/http/ust/alt/son")
        fake.folder(".claude")
        let source = fake.path("Library/Caches/pip/http/ust"), destination = fake.path(".claude/ust")
        var deleter = SafeDeleter(home: fake.home)
        deleter.didEmpty = { if $0.hasSuffix("/alt") { rename(source, destination) } }
        #expect(try deleter.delete(scanned(pip)).failures > 0)
        #expect(fake.exists(".claude/ust/alt"))
    }

    @Test("Önbelleğin içi silinir, klasörün kendisi ve komşuları kalır")
    func emptiesWholeCache() throws {
        fake.file("Library/Caches/pip/http/a/b/c")
        fake.file("Library/Caches/pip/http/.gizli")
        fake.file("Library/Caches/com.apple.Safari/veri")
        let report = try delete(pip)
        #expect(report.failures == 0)
        #expect(try FileManager.default.contentsOfDirectory(atPath: fake.path("Library/Caches/pip")).isEmpty)
        #expect(fake.exists("Library/Caches/com.apple.Safari/veri"))
    }

    @Test("Seçilen proje silinir, seçilmeyen kalır")
    func deletesOnlyChosenProject() throws {
        fake.file("\(derived)/App-aaaaaaaaaaaaaaaaaaaaaaaaaaaa/Build/x")
        fake.file("\(derived)/App-bbbbbbbbbbbbbbbbbbbbbbbbbbbb/Build/x")
        _ = try delete(project)
        #expect(!fake.exists("\(derived)/App-aaaaaaaaaaaaaaaaaaaaaaaaaaaa"))
        #expect(fake.exists("\(derived)/App-bbbbbbbbbbbbbbbbbbbbbbbbbbbb/Build/x"))
    }

    @Test("Önbellek klasörü bağlantıysa reddedilir")
    func refusesSymlinkedCache() {
        FakeHome.write(fake.outside("degerli/dosya"))
        fake.link("Library/Caches/pip", to: fake.outside("degerli"))
        #expect(throws: DeletionError.path(.redirected)) { try delete(pip) }
        #expect(FakeHome.exists(fake.outside("degerli/dosya")))
    }

    @Test("Yolun ortasındaki bağlantı reddedilir")
    func refusesSymlinkedParent() {
        FakeHome.write(fake.outside("baska/pip/dosya"))
        fake.link("Library/Caches", to: fake.outside("baska"))
        #expect(throws: DeletionError.path(.redirected)) { try delete(pip) }
        #expect(FakeHome.exists(fake.outside("baska/pip/dosya")))
    }

    @Test("Bağlantı olan proje klasörü reddedilir")
    func refusesSymlinkedProject() {
        fake.file("Desktop/proje/kaynak.swift")
        fake.link("\(derived)/App-aaaaaaaaaaaaaaaaaaaaaaaaaaaa", to: fake.path("Desktop/proje"))
        #expect(throws: DeletionError.path(.redirected)) { try delete(project) }
        #expect(fake.exists("Desktop/proje/kaynak.swift"))
    }

    @Test("İçerideki bağlantı silinir, gösterdiği yer kalır")
    func neverFollowsInnerLinks() throws {
        fake.file(".claude/ayar")
        FakeHome.write(fake.outside("tek-dosya"))
        fake.link("Library/Caches/pip/http/derin/klasor-bagi", to: fake.path(".claude"))
        fake.link("Library/Caches/pip/http/dosya-bagi", to: fake.outside("tek-dosya"))
        fake.link("Library/Caches/pip/http/kopuk", to: "/yok/boyle/yer")
        let report = try delete(pip)
        #expect(report.failures == 0)
        #expect(!fake.exists("Library/Caches/pip/http/derin"))
        #expect(fake.exists(".claude/ayar"))
        #expect(FakeHome.exists(fake.outside("tek-dosya")))
    }

    @Test("Silme sürerken klasör bağlantıyla değiştirilse de dışarısı zarar görmez")
    func survivesSwapRace() throws {
        FakeHome.write(fake.outside("degerli/dosya"))
        let http = fake.path("Library/Caches/pip/http")
        let cache = http + "/oyun", precious = fake.outside("degerli")
        fake.folder("Library/Caches/pip/http")
        let swaps = Counter()
        let swapper = Thread {
            while !swaps.isStopped {
                // Silme "http"yi de kaldırır; oyun sürsün diye geri konur.
                mkdir(http, 0o755)
                mkdir(cache, 0o755)
                FileManager.default.createFile(atPath: cache + "/dosya", contents: nil)
                rename(cache, cache + "-eski")
                if symlink(precious, cache) == 0 { swaps.add() }
                unlink(cache)
            }
        }
        swapper.start()
        defer { swaps.stop() }
        // Süreye değil sayıya bakılır: yoğun bir bilgisayarda oyun geç başlayabilir.
        let limit = Date.now.addingTimeInterval(30)
        var deletions = 0
        while deletions < 300 || swaps.count < 300, Date.now < limit {
            _ = try delete(pip)
            deletions += 1
        }
        #expect(swaps.count >= 300)
        #expect(FakeHome.exists(fake.outside("degerli/dosya")))
    }

    @Test("Salt okunur klasör silinir, okunamayan klasöre dokunulmaz")
    func handlesPermissions() throws {
        fake.file("Library/Caches/pip/http/kilitli/dosya")
        fake.file("Library/Caches/pip/http/kapali/dosya")
        fake.chmod("Library/Caches/pip/http/kilitli", 0o500)
        fake.chmod("Library/Caches/pip/http/kapali", 0o000)
        #expect(try delete(pip).failures == 1)
        #expect(!fake.exists("Library/Caches/pip/http/kilitli"))
        fake.chmod("Library/Caches/pip/http/kapali", 0o700)
        #expect(fake.exists("Library/Caches/pip/http/kapali/dosya"))
    }

    @Test("Silinirken taşınan klasörün yeni yerinde silme sürmez", arguments: ["pip", "pip/http/ic"])
    func stopsWhenFolderMoves(_ moved: String) throws {
        for index in 0..<20 { fake.file("Library/Caches/pip/http/ic/f\(index)") }
        fake.folder(".claude")
        let source = fake.path("Library/Caches/\(moved)"), destination = fake.path(".claude/tasinan")
        var deleter = SafeDeleter(home: fake.home)
        deleter.willRemove = { name in
            if name.hasPrefix("f"), !FakeHome.exists(destination) { rename(source, destination) }
        }
        let report = try deleter.delete(scanned(pip))
        #expect(report.failures > 0)
        #expect(report.removed == 0)
        let files = destination + (moved == "pip" ? "/http/ic" : "")
        #expect(try FileManager.default.contentsOfDirectory(atPath: files).count == 20)
    }

    @Test("Silinirken eklenen dosya kalırsa 'silindi' denmez")
    func noticesFilesAddedMeanwhile() throws {
        fake.file("Library/Caches/pip/http/a")
        let folder = fake.path("Library/Caches/pip/http")
        var deleter = SafeDeleter(home: fake.home)
        deleter.willRemove = { _ in FakeHome.write(folder + "/yeni-\(UUID().uuidString)", bytes: 1) }
        #expect(try deleter.delete(scanned(pip)).failures == 1)
    }

    @Test("Onaydan sonra eklenen veya değişen dosya silinmez")
    func keepsWhatWasNotApproved() throws {
        fake.file("Library/Caches/pip/http/a/eski")
        let changed = fake.file("Library/Caches/pip/http/a/degisen")
        let approved = scanned(pip)
        fake.file("Library/Caches/pip/http/a/yeni")
        let handle = try #require(FileHandle(forWritingAtPath: changed))
        try handle.write(contentsOf: Data("yeni içerik".utf8))
        try handle.close()
        // Tarihi geriye almak dosyayı eski göstermeye yetmez.
        utimes(changed, [timeval(tv_sec: 1, tv_usec: 0), timeval(tv_sec: 1, tv_usec: 0)])
        // Finder'ın kendi yazdığı görünüm dosyası engel olmaz.
        fake.file("Library/Caches/pip/.DS_Store")

        let report = try SafeDeleter(home: fake.home).delete(approved)
        #expect(report.failures == 2)
        #expect(!fake.exists("Library/Caches/pip/http/a/eski"))
        #expect(!fake.exists("Library/Caches/pip/.DS_Store"))
        #expect(fake.exists("Library/Caches/pip/http/a/yeni"))
        #expect(fake.exists("Library/Caches/pip/http/a/degisen"))
    }

    @Test("Onaydan sonra önbelleğe taşınan eski dosyalar silinmez", arguments: ["Library/Caches/pip/http", "Library/Caches/pip/http/a"])
    func keepsWhatWasMovedIn(_ place: String) throws {
        fake.file("Library/Caches/pip/http/a/eski")
        fake.file("Desktop/proje/ic/kaynak.swift")
        fake.file("Desktop/tek.swift")
        let approved = scanned(pip)
        // Taşınan klasörün içindekiler eski tarihlerini korur; yalnızca klasörün kendisi yeni görünür.
        #expect(rename(fake.path("Desktop/proje"), fake.path("\(place)/proje")) == 0)
        #expect(rename(fake.path("Desktop/tek.swift"), fake.path("\(place)/tek.swift")) == 0)

        let report = try SafeDeleter(home: fake.home).delete(approved)
        #expect(report.failures == 2)
        #expect(fake.exists("\(place)/proje/ic/kaynak.swift"))
        #expect(fake.exists("\(place)/tek.swift"))
        #expect(!fake.exists("Library/Caches/pip/http/a/eski"))
    }

    @Test("Ölçümde okunamayan klasör sonradan açılsa da silinmez", arguments: [0o000, 0o444] as [mode_t])
    func keepsWhatWasNotMeasured(_ mode: mode_t) throws {
        fake.file("Library/Caches/pip/http/acik/a")
        fake.file("Library/Caches/pip/http/kapali/alt/b")
        fake.file("Library/Caches/pip/http/kapali/c")
        fake.chmod("Library/Caches/pip/http/kapali", mode)
        let approved = scanned(pip)
        #expect(approved.size.unreadable > 0)
        fake.chmod("Library/Caches/pip/http/kapali", 0o700)

        #expect(try SafeDeleter(home: fake.home).delete(approved).failures == 1)
        #expect(!fake.exists("Library/Caches/pip/http/acik"))
        #expect(fake.exists("Library/Caches/pip/http/kapali/alt/b"))
        #expect(fake.exists("Library/Caches/pip/http/kapali/c"))
    }

    @Test("Aracın dosyasıyla aynı adı taşıyan klasör kullanıcınındır, silinmez")
    func keepsFoldersNamedLikeFiles() throws {
        fake.file("Library/Caches/pip/http/a")
        fake.file("Library/Caches/pip/CACHEDIR.TAG/proje/kaynak.swift")
        fake.link("Library/Caches/pip/wheels", to: fake.path("Desktop"))
        #expect(fake.scan(.pip).unrecognized == ["CACHEDIR.TAG", "wheels"])
        #expect(try delete(pip).failures == 0)
        #expect(!fake.exists("Library/Caches/pip/http"))
        #expect(fake.exists("Library/Caches/pip/CACHEDIR.TAG/proje/kaynak.swift") && fake.exists("Library/Caches/pip/wheels"))

        fake.file(".gradle/caches/files-2025..12/kaynak.kt")
        fake.file(".gradle/caches/files-2.1/a")
        #expect(try delete(#require(DeletionTarget(kind: .gradle))).failures == 0)
        #expect(fake.exists(".gradle/caches/files-2025..12/kaynak.kt") && !fake.exists(".gradle/caches/files-2.1"))
    }

    @Test("Bir adı silinen dosya öbür adından değiştirilirse son kopyası silinmez")
    func keepsRelinkedFileWithNewContent() throws {
        let first = fake.file("Library/Caches/pip/http/a"), second = fake.path("Library/Caches/pip/http/b")
        #expect(link(first, second) == 0)
        var deleter = SafeDeleter(home: fake.home)
        deleter.willRemove = { _ in
            // İlk ad gitmişse kalan addan yeni içerik yazılır.
            guard let left = [first, second].first(where: FakeHome.exists), !(FakeHome.exists(first) && FakeHome.exists(second)),
                  let handle = FileHandle(forWritingAtPath: left) else { return }
            try? handle.write(contentsOf: Data("yeni içerik".utf8))
            try? handle.close()
        }
        #expect(try deleter.delete(scanned(pip)).failures == 1)
        let left = [first, second].filter(FakeHome.exists)
        #expect(left.count == 1)
        #expect(left.first.flatMap { FileManager.default.contents(atPath: $0) }?.prefix(5) == Data("yeni ".utf8).prefix(5))
    }

    @Test("Onaydaki dosyanın yerine konan eski tarihli dosya silinmez, saat ne derse desin")
    func approvesExactFiles() throws {
        fake.file("Library/Caches/pip/http/a")
        fake.file("Desktop/degerli")
        var approved = scanned(pip)
        // Ölçümden sonra gelen dosya, ölçülen dosyadan daha eski görünüyor (bilgisayarın saati geri alınmış gibi).
        #expect(rename(fake.path("Desktop/degerli"), fake.path("Library/Caches/pip/http/degerli")) == 0)
        approved = ScannedFolder(
            target: approved.target, identity: approved.identity,
            measurement: Measurement(size: approved.size, files: approved.measurement.files.mapValues { $0 + 3_600_000_000_000 }, folders: approved.measurement.folders)
        )
        #expect(try SafeDeleter(home: fake.home).delete(approved).failures == 2)
        #expect(fake.exists("Library/Caches/pip/http/degerli"))
    }

    @Test("Onaydan sonra adı veya izni değişen klasör silinmez, izni de değiştirilmez")
    func keepsRenamedAndRelockedFolders() throws {
        fake.file("Library/Caches/pip/http/urun/a")
        fake.file("Library/Caches/pip/http/kilit/b")
        fake.file("Library/Caches/pip/http/kalan/c")
        fake.file("Library/Caches/pip/http/acik/d")
        let approved = scanned(pip)
        #expect(rename(fake.path("Library/Caches/pip/http/urun"), fake.path("Library/Caches/pip/http/sakla")) == 0)
        fake.chmod("Library/Caches/pip/http/kilit", 0o500)
        fake.chmod("Library/Caches/pip/http/acik", 0o700)   // hâlâ yazılabilir, ama onaylanan hali değil
        #expect(try SafeDeleter(home: fake.home).delete(approved).failures == 3)
        #expect(fake.exists("Library/Caches/pip/http/acik/d"))
        #expect(fake.exists("Library/Caches/pip/http/sakla/a"))
        #expect(fake.exists("Library/Caches/pip/http/kilit/b") && fake.mode("Library/Caches/pip/http/kilit") == 0o500)
        #expect(!fake.exists("Library/Caches/pip/http/kalan"))
    }

    @Test("Silmek için açılan klasör yerinde kalırsa eski iznine döner")
    func restoresPermissions() throws {
        fake.file("Library/Caches/pip/http/kilit/a")
        let changed = fake.file("Library/Caches/pip/http/kilit/b")
        fake.chmod("Library/Caches/pip/http/kilit", 0o550)
        let approved = scanned(pip)
        let handle = try #require(FileHandle(forWritingAtPath: changed))
        try handle.write(contentsOf: Data("yeni".utf8))
        try handle.close()
        #expect(try SafeDeleter(home: fake.home).delete(approved).failures == 1)
        #expect(!fake.exists("Library/Caches/pip/http/kilit/a") && fake.exists("Library/Caches/pip/http/kilit/b"))
        #expect(fake.mode("Library/Caches/pip/http/kilit") == 0o550)
    }

    @Test("Silme sürerken salt okunur yapılan klasör açılmaz")
    func respectsPermissionsChangedMidway() throws {
        for index in 0..<20 { fake.file("Library/Caches/pip/http/ic/f\(index)") }
        let folder = fake.path("Library/Caches/pip/http/ic")
        var deleter = SafeDeleter(home: fake.home)
        deleter.willRemove = { _ in
            if (try? FileManager.default.contentsOfDirectory(atPath: folder).count) == 15 { Darwin.chmod(folder, 0o500) }
        }
        #expect(try deleter.delete(scanned(pip)).failures > 0)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder).count == 15)
        #expect(fake.mode("Library/Caches/pip/http/ic") == 0o500)
    }

    @Test("Ferah'ın açtığı klasörün izni bu arada değiştirildiyse eskisi geri konmaz")
    func doesNotUndoNewerPermissions() throws {
        for index in 0..<20 { fake.file("Library/Caches/pip/http/ic/f\(index)") }
        let folder = fake.path("Library/Caches/pip/http/ic")
        fake.chmod("Library/Caches/pip/http/ic", 0o555)
        var deleter = SafeDeleter(home: fake.home)
        deleter.willRemove = { _ in
            if (try? FileManager.default.contentsOfDirectory(atPath: folder).count) == 15 { Darwin.chmod(folder, 0o500) }
        }
        #expect(try deleter.delete(scanned(pip)).failures > 0)
        #expect(fake.mode("Library/Caches/pip/http/ic") == 0o500)
    }

    @Test(".DS_Store ayrıcalığı aynı dosyanın öbür adına geçmez")
    func finderExemptionDoesNotSpread() throws {
        fake.file("Library/Caches/pip/http/a")
        let approved = scanned(pip)
        let view = fake.file("Library/Caches/pip/http/.DS_Store")
        for index in 0..<20 { #expect(link(view, fake.path("Library/Caches/pip/http/ad\(index)")) == 0) }
        _ = try SafeDeleter(home: fake.home).delete(approved)
        #expect((0..<20).allSatisfy { fake.exists("Library/Caches/pip/http/ad\($0)") })
    }

    @Test("Aynı dosyanın iki adı da silinir, yeri bir kez sayılır")
    func handlesHardLinks() throws {
        let first = fake.file("Library/Caches/pip/http/a", bytes: 1 << 20)
        link(first, fake.path("Library/Caches/pip/http/b"))
        let approved = scanned(pip)
        let report = try SafeDeleter(home: fake.home).delete(approved)
        #expect(report.failures == 0)
        #expect(report.removed == 3)   // iki ad ve "http" klasörü
        #expect(report.removedBytes == 1 << 20)
    }

    @Test("Klasör boşaldığı anda dosya eklenirse 'silindi' denmez", arguments: ["", "/Build"])
    func noticesFileAddedAtTheEnd(_ place: String) throws {
        fake.file("\(derived)/App-aaaaaaaaaaaaaaaaaaaaaaaaaaaa\(place)/x")
        let added = fake.path("\(derived)/App-aaaaaaaaaaaaaaaaaaaaaaaaaaaa\(place)/yeni")
        var deleter = SafeDeleter(home: fake.home)
        deleter.willRemove = { if $0 == "x" { FakeHome.write(added) } }
        let report = try deleter.delete(scanned(project))
        #expect(report.failures == 1)
        #expect(FakeHome.exists(added))
    }

    @Test("Seçilmeyen üst klasörün izinleri değişmez")
    func leavesParentPermissions() throws {
        fake.file("\(derived)/App-aaaaaaaaaaaaaaaaaaaaaaaaaaaa/x")
        fake.file("\(derived)/App-bbbbbbbbbbbbbbbbbbbbbbbbbbbb/x")
        fake.chmod(derived, 0o500)
        let report = try delete(project)
        #expect(report.failures == 1)
        #expect(fake.mode(derived) == 0o500)
        #expect(fake.exists("\(derived)/App-bbbbbbbbbbbbbbbbbbbbbbbbbbbb/x"))

        // Kendisi yerinde kalan önbellek klasörü de salt okunursa açılmaz.
        fake.file("Library/Caches/pip/selfcheck.json")
        fake.chmod("Library/Caches/pip", 0o500)
        #expect(try delete(pip).failures == 1)
        #expect(fake.mode("Library/Caches/pip") == 0o500)
        #expect(fake.exists("Library/Caches/pip/selfcheck.json"))
    }

    @Test("Kesinti istenirse kalan dosyalara dokunulmaz")
    func stopsWhenInterrupted() throws {
        for index in 0..<20 { fake.file("Library/Caches/pip/http/ic/f\(index)") }
        fake.file("Library/Caches/pip/http/z/son")
        let folder = fake.path("Library/Caches/pip/http/ic")
        var deleter = SafeDeleter(home: fake.home)
        deleter.checkInterval = .zero
        deleter.interruption = {
            let left = (try? FileManager.default.contentsOfDirectory(atPath: folder).count) ?? 0
            return left <= 15 ? "Gradle bu sırada açıldı" : nil
        }
        let report = try deleter.delete(scanned(pip))
        #expect(report.firstFailure == "Gradle bu sırada açıldı")
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder).count == 15)
    }

    @Test("Uygulamadaki denetim aralığıyla da iş bitmeden durulur")
    func stopsInTimeWithRealInterval() throws {
        for index in 0..<100 { fake.file("Library/Caches/pip/http/f\(index)") }
        var deleter = SafeDeleter(home: fake.home)
        #expect(deleter.checkInterval <= .milliseconds(250))
        deleter.willRemove = { _ in usleep(10_000) }
        deleter.interruption = { "pip bu sırada açıldı" }
        let report = try deleter.delete(scanned(pip))
        #expect(report.firstFailure == "pip bu sırada açıldı")
        #expect((1..<50).contains(report.removed))
    }

    @Test("Silinemeyen dosya gizlenmez, bildirilir")
    func reportsWhatRemains() throws {
        fake.file("Library/Caches/pip/http/a/sabit")
        fake.file("Library/Caches/pip/http/b/normal")
        let locked = fake.path("Library/Caches/pip/http/a/sabit")
        chflags(locked, UInt32(UF_IMMUTABLE))
        defer { chflags(locked, 0) }
        let report = try delete(pip)
        #expect(report.failures == 1)
        #expect(report.firstFailure?.hasPrefix("sabit") == true)
        #expect(!fake.exists("Library/Caches/pip/http/b"))
    }

    @Test("Olmayan klasör hata olarak döner")
    func reportsMissing() {
        #expect(throws: DeletionError.path(.missing)) { try delete(pip) }
    }

    #if DEBUG
    @Test("Geliştirme derlemesi geçici klasör dışında silmez")
    func refusesOutsideTemporaryFolder() throws {
        // Gerçek ev yerine, içinde önbellek bulunmayan ve macOS'un yazmaya kapalı tuttuğu bir klasör kullanılır.
        let system = try #require(HomeDirectory(path: "/usr/share"))
        #expect(throws: DeletionError.developmentBuild) {
            try SafeDeleter(home: system).delete(DirectoryMeter.unreadable(pip, in: system))
        }
    }
    #endif

    @Test("Gerçek ev ve sistem önbelleği geçici sayılmaz")
    func knowsTemporaryFolders() throws {
        #expect(HomeDirectory.real?.isTemporary == false)
        let beside = try #require(HomeDirectory(path: FileManager.default.temporaryDirectory.path + "/../C"))
        #expect(!beside.isTemporary)
        #expect(fake.home.isTemporary)
    }

    @Test("Çok derin klasörler çökmeden silinir")
    func handlesDeepTrees() throws {
        fake.file("Library/Caches/pip/http/" + Array(repeating: "d", count: 400).joined(separator: "/") + "/son")
        #expect(try delete(pip).failures == 0)
        #expect(!fake.exists("Library/Caches/pip/http"))
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    private var stopped = false
    var count: Int { lock.withLock { value } }
    var isStopped: Bool { lock.withLock { stopped } }
    func add() { lock.withLock { value += 1 } }
    func stop() { lock.withLock { stopped = true } }
}
