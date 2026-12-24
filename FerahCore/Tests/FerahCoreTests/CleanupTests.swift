import Foundation
import Testing
@testable import FerahCore

@Suite("Açık uygulama denetimi")
struct BlockerTests {
    func names(_ kind: CacheKind, _ list: [ProcessRecord], path: String = "/ev/onbellek") throws -> [String] {
        try BlockerFinder.blockers(for: kind, paths: [path], inspector: FakeInspector(list: list)).map(\.name)
    }
    func process(_ executable: String, _ arguments: [String] = [], pid: pid_t = 900, parent: pid_t = 1, holdsFiles: Bool = false) -> ProcessRecord {
        ProcessRecord(pid: pid, parent: parent, executable: executable, arguments: arguments, holdsFiles: holdsFiles)
    }

    @Test("Her türün kendi aracı tanınır")
    func recognisesTools() throws {
        #expect(try names(.xcodeBuilds, [process("/Applications/Xcode.app/Contents/MacOS/Xcode")]) == ["Xcode"])
        #expect(try names(.deviceSupport, [process("/Applications/Xcode-beta.app/Contents/Developer/usr/bin/xcodebuild")]) == ["Xcode"])
        #expect(try names(.spotify, [process("/Applications/Spotify.app/Contents/MacOS/Spotify")]) == ["Spotify"])
        #expect(try names(.npm, [process("/opt/bin/node", ["npm run dev"])]) == ["npm"])
        #expect(try names(.npm, [process("/opt/bin/node", ["node", "/opt/lib/npm/bin/npx-cli.js", "x"])]) == ["npm"])
        #expect(try names(.gradle, [process("/jdk/bin/java", ["java", "org.gradle.launcher.daemon.bootstrap.GradleDaemon"])]) == ["Gradle"])
        #expect(try names(.gradle, [process("/Applications/Android Studio.app/Contents/MacOS/studio")]) == ["Android Studio"])
        #expect(try names(.pip, [process("/opt/Python", ["python3", "/opt/bin/pip3.14", "install"])]) == ["pip"])
        #expect(try names(.pip, [process("/opt/Python", ["python3", "-m", "pip", "install"])]) == ["pip"])
        #expect(try names(.uv, [process("/Users/x/.local/bin/uvx")]) == ["uv"])
    }

    @Test("Araç, yorumlayıcının seçenekleri arasında da tanınır")
    func recognisesToolsBehindOptions() throws {
        #expect(try names(.pip, [process("/opt/Python", ["python3", "-u", "/opt/bin/pip3", "install", "paket"])]) == ["pip"])
        #expect(try names(.pip, [process("/opt/python3.14", ["python3.14", "-W", "ignore", "-Im", "pip", "install"])]) == ["pip"])
        #expect(try names(.pip, [process("/opt/Python", ["python3", "-mpip", "install"])]) == ["pip"])
        #expect(try names(.pip, [process("/opt/pypy3", ["pypy3", "-m", "pip", "install"])]) == ["pip"])
        #expect(try names(.pip, [process("/opt/Python", ["python3", "-Impip", "install"])]) == ["pip"])
        #expect(try names(.pip, [process("/opt/Python", ["python3", "-m"]), process("/opt/Python", ["python3", "-m", "pipx"])]).isEmpty)
        #expect(try names(.npm, [process("/opt/bin/node", ["node", "--no-warnings", "-r", "x", "/opt/lib/npm-cli.js"])]) == ["npm"])
    }

    @Test("Başka kullanıcının okunamayan aracı engel sayılır")
    func blocksOpaqueInterpreters() throws {
        func hidden(_ executable: String) -> ProcessRecord {
            ProcessRecord(pid: 900, executable: executable, hidesArguments: true)
        }
        #expect(try names(.npm, [hidden("/opt/bin/node")]) == ["npm"])
        #expect(try names(.gradle, [hidden("/jdk/bin/java")]) == ["Gradle"])
        #expect(try names(.pip, [hidden("/opt/Python")]) == ["pip"])
        #expect(try names(.uv, [hidden("/usr/sbin/cupsd")]).isEmpty)
    }

    @Test("Kendi sürecimiz tam okunamadıysa 'engel yok' denmez")
    func incompleteReadingIsNotTrusted() {
        let full = ProcessReading(pid: 5, executable: "/jdk/java", command: ("/jdk/java", ["java"]), holdsFiles: false)
        #expect(full.record?.arguments == ["java"])
        var noArguments = full, noFiles = full, noPath = full, foreign = full
        noArguments.command = nil
        noFiles.holdsFiles = nil
        noPath.executable = nil
        #expect(noArguments.record == nil)
        #expect(noFiles.record == nil)
        #expect(noPath.record?.executable == "/jdk/java")
        foreign.isOwn = false
        foreign.command = nil
        foreign.holdsFiles = nil
        #expect(foreign.record?.hidesArguments == true)
        // Yolu gizlenen süreç kısa adından tanınır; adı da yoksa ne olduğu bilinmiyor demektir.
        foreign.executable = nil
        #expect(foreign.record == nil)
        foreign.shortName = "node"
        #expect(foreign.record?.name == "node")
    }

    @Test("Açık dosyanın yolu beklenmedik nedenle okunamazsa güvenli sayılmaz")
    func unreadableOpenFileIsNotTrusted() {
        #expect([EBADF, EPERM].allSatisfy(SystemProcessInspector.isHarmless))
        #expect(![0, EINVAL, ENOENT, ENOMEM, EIO, ESRCH, EACCES].contains(where: SystemProcessInspector.isHarmless))
    }

    @Test("Klasörü silinmiş bir süreç denetimi kilitlemez")
    func survivesProcessWithDeletedFolder() throws {
        let fake = FakeHome()
        fake.folder("gecici")
        let sleeper = Process()
        sleeper.executableURL = URL(filePath: "/bin/sleep")
        sleeper.arguments = ["30"]
        sleeper.currentDirectoryURL = URL(filePath: fake.path("gecici"))
        try sleeper.run()
        defer { sleeper.terminate() }
        rmdir(fake.path("gecici"))
        let seen = try SystemProcessInspector().processes(checking: ["/yok"]).first { $0.pid == sleeper.processIdentifier }
        #expect(seen?.arguments == ["/bin/sleep", "30"])
    }

    @Test("İlgisiz araçlar engel sayılmaz")
    func ignoresUnrelated() throws {
        let others = [
            process("/Applications/Spotify.app/Contents/MacOS/Spotify"),
            process("/opt/bin/node", ["node", "server.js"], pid: 901),
            process("/opt/Python", ["python3", "manage.py", "pipeline"], pid: 902),
        ]
        for kind in [CacheKind.xcodeBuilds, .npm, .gradle, .pip, .uv] { #expect(try names(kind, others).isEmpty) }
    }

    @Test("Klasördeki dosyayı kullanan bilinmeyen uygulama da engeldir")
    func catchesUnknownUsers() throws {
        let editor = process("/Applications/Antigravity.app/Contents/MacOS/Electron", holdsFiles: true)
        #expect(try names(.uv, [editor]) == ["Antigravity"])
        #expect(try names(.uv, [process("/ev/onbellek/archive/bin/python")]) == ["python"])
        #expect(try names(.uv, [process("/jdk/java", ["java", "-cp", "/a.jar:/ev/onbellek/b.jar"])]) == ["Java"])
        #expect(try names(.uv, [process("/bin/x", ["x", "/ev/onbellek2/b"])]).isEmpty)
        // Tek istisna Spotlight; Apple'ın diğer uygulamaları engel sayılır.
        let coreServices = "/System/Library/Frameworks/CoreServices.framework/Frameworks/Metadata.framework"
        #expect(try names(.uv, [process(coreServices + "/Versions/A/Support/mdworker_shared", holdsFiles: true)]).isEmpty)
        #expect(try names(.uv, [process("/System/Applications/TextEdit.app/Contents/MacOS/TextEdit", holdsFiles: true)]) == ["TextEdit"])
        #expect(try names(.uv, [process("/tmp/mdworker", holdsFiles: true)]) == ["mdworker"])
        #expect(try names(.uv, [process("", holdsFiles: true)]) == ["An unknown app"])
    }

    @Test("Aracı açan uygulama söylenir")
    func namesOwner() throws {
        let list = [
            process("/Applications/Claude.app/Contents/MacOS/Claude", pid: 10),
            process("/bin/zsh", pid: 11, parent: 10),
            process("/opt/bin/node", ["npm exec sunucu"], pid: 12, parent: 11),
        ]
        let found = try BlockerFinder.blockers(for: .npm, paths: ["/ev/x"], inspector: FakeInspector(list: list))
        #expect(found.map(\.openedBy) == ["Claude"])
    }

    @Test("Gerçek süreç listesi: dosyayı açık tutan süreç yakalanır")
    func realInspector() throws {
        let fake = FakeHome()
        let file = fake.file("Library/Caches/pip/http/acik")
        let path = fake.path("Library/Caches/pip")
        let inspector = SystemProcessInspector()
        #expect(try BlockerFinder.blockers(for: .spotify, paths: [path], inspector: inspector).allSatisfy { $0.name == "Spotify" })

        let reader = Process()
        reader.executableURL = URL(filePath: "/bin/cat")
        reader.standardInput = Pipe()
        reader.arguments = ["-"]
        reader.currentDirectoryURL = URL(filePath: path)
        try reader.run()
        defer { reader.terminate() }
        let seen = try inspector.processes(checking: [path]).first { $0.pid == reader.processIdentifier }
        #expect(seen?.holdsFiles == true)
        #expect(seen?.arguments == ["/bin/cat", "-"])

        let holder = try FileHandle(forReadingFrom: URL(filePath: file))
        #expect(try inspector.processes(checking: [path]).first { $0.pid == getpid() }?.holdsFiles == true)
        #expect(try inspector.processes(checking: [path + "-baska"]).allSatisfy { !$0.holdsFiles })
        try holder.close()
    }
}

@Suite("Temizlik akışı")
struct CleanupTests {
    let fake = FakeHome()

    func engine(_ inspector: FakeInspector = FakeInspector()) -> CleanupEngine {
        CleanupEngine(home: fake.home, inspector: inspector)
    }

    @Test("Onaylanan silinir ve gerçek fark ölçülür", .timeLimit(.minutes(1)))
    func cleansAndMeasures() async throws {
        fake.file("Library/Caches/pip/http/buyuk", bytes: 200 << 20)
        fake.file(".cache/uv/simple-v28/kalan")
        let result = await engine().clean(fake.scan(.pip).parts)
        #expect(result.items.map(\.outcome) == [.cleaned])
        #expect(result.hasRemoved && result.isComplete)
        #expect(result.expectedGain >= 200 << 20)
        #expect(result.measuredGain != nil)
        #expect(!fake.exists("Library/Caches/pip/http/buyuk"))
        #expect(fake.exists(".cache/uv/simple-v28/kalan"))
    }

    @Test("Geçmişe yalnızca gerçekten silinenler yazılır")
    func recordsOnlyRealCleanups() async throws {
        fake.file("Library/Caches/pip/http/a", bytes: 3 << 20)
        let parts = fake.scan(.pip).parts
        let record = try #require(CleanupRecord(await engine().clean(parts)))
        #expect(record.names == ["pip"])
        #expect(record.bytes >= 3 << 20)
        #expect(CleanupRecord(await engine(FakeInspector(isUnavailable: true)).clean(parts)) == nil)

        let full = (0..<CleanupHistory.limit).reduce([CleanupRecord]()) { list, _ in CleanupHistory.adding(record, to: list) }
        #expect(CleanupHistory.adding(record, to: full).count == CleanupHistory.limit)
        #expect(CleanupHistory.decode(try JSONEncoder().encode([record])) == [record])
        #expect(CleanupHistory.decode(Data("bozuk".utf8)).isEmpty)
        // Hangi klasörün silindiği de yazılır.
        let item = try #require(record.items?.first)
        #expect(record.items?.count == 1 && item.name == "pip" && item.bytes == record.bytes && !item.isPartial)
        #expect(item.paths == ["~/Library/Caches/pip"])
        // 1.0'ın kayıtları kaybolmaz.
        let old = #"[{"id":"6B1C1F0E-0000-4000-8000-000000000000","date":788918400,"names":["npm"],"bytes":5}]"#
        let decoded = CleanupHistory.decode(Data(old.utf8))
        #expect(decoded.map(\.names) == [["npm"]] && decoded.first?.items == nil)
    }

    @Test("İçi başka araçça boşaltılmış klasör bizim kazancımız sayılmaz")
    func doesNotClaimWhatOthersDeleted() async throws {
        fake.file("Library/Caches/pip/http/a", bytes: 5 << 20)
        let parts = fake.scan(.pip).parts
        try FileManager.default.removeItem(atPath: fake.path("Library/Caches/pip/http"))
        let result = await engine().clean(parts)
        #expect(result.items.map(\.outcome) == [.alreadyGone])
        #expect(result.expectedGain == 0)
        #expect(CleanupRecord(result) == nil)
    }

    @Test("Silme sürerken araç açılırsa durulur ve yalnızca silinen sayılır")
    func stopsWhenToolOpensMidway() async throws {
        for index in 0..<20 { fake.file("Library/Caches/pip/http/f\(index)", bytes: 1 << 20) }
        let tool = ProcessRecord(pid: 5, executable: "/opt/pip3")
        // İlk soru silmeden önce, sonrakiler silerken sorulur.
        var engine = CleanupEngine(home: fake.home, inspector: LateTool(tool, afterQuestions: 5))
        engine.checkInterval = .zero
        let result = await engine.clean(fake.scan(.pip).parts)
        #expect(result.items.map(\.outcome) == [.partial(reason: "pip was opened in the meantime")])
        #expect(result.hasRemoved && !result.isComplete)
        let left = try FileManager.default.contentsOfDirectory(atPath: fake.path("Library/Caches/pip/http")).count
        #expect(left == 17)   // beş sorunun biri silmeden önce, biri "http" klasörüne girerken soruldu
        #expect(result.expectedGain == Int64(20 - left) << 20)
        #expect(CleanupRecord(result)?.bytes == result.expectedGain)
    }

    @Test("Onay ekranı güncel boyutu gösterir, kaybolanı düşürür, yeni klasör eklemez")
    func reviewIsFresh() throws {
        let derived = "Library/Developer/Xcode/DerivedData"
        fake.file("Library/Caches/pip/http/a", bytes: 1 << 20)
        fake.file(".cache/uv/simple-v28/a")
        fake.file("\(derived)/ModuleCache.noindex/x")
        let parts = [CacheKind.pip, .uv, .xcodeBuilds].flatMap { fake.scan($0).parts }
        fake.file("Library/Caches/pip/http/b", bytes: 3 << 20)
        try FileManager.default.removeItem(atPath: fake.path(".cache/uv"))
        fake.file("\(derived)/SDKStatCaches.noindex/x")

        let shown = engine().review(parts)
        #expect(shown.map(\.part.title) == ["pip", "Shared build files"])
        #expect(shown.first?.part.size.bytes == du(fake.path("Library/Caches/pip")))
        #expect(shown.last?.part.folderNames == ["ModuleCache.noindex"])
        #expect(shown.map(\.canClean) == [true, true])
    }

    @Test("Yer açmayan silme de geçmişe yazılır")
    func recordsCleanupsWithoutGain() async throws {
        fake.folder("Desktop")
        // Dosyanın öbür adı önbelleğin dışında: silinen yalnızca addır, yer açılmaz.
        #expect(link(fake.file("Library/Caches/pip/http/a", bytes: 1 << 20), fake.path("Desktop/a")) == 0)
        let result = await engine().clean(fake.scan(.pip).parts)
        #expect(result.items.map(\.outcome) == [.cleaned])
        #expect(result.expectedGain == 0)
        #expect(CleanupRecord(result)?.items?.map(\.paths) == [["~/Library/Caches/pip"]])
        #expect(fake.exists("Desktop/a"))
    }

    @Test("Seçtikten sonra, onaydan önce yerine başkası konan klasör onaylanamaz")
    func reviewRefusesReplacedFolder() async throws {
        let folder = "Library/Developer/Xcode/DerivedData/App-aaaaaaaaaaaaaaaaaaaaaaaaaaaa"
        fake.file("\(folder)/Build/x")
        let parts = fake.scan(.xcodeBuilds).parts
        #expect(rename(fake.path(folder), fake.path("Kenara")) == 0)
        fake.file("\(folder)/kaynak.swift")
        let shown = engine().review(parts)
        #expect(shown.map(\.canClean) == [false])
        // Kaç kez "Yeniden denetle"ye basılırsa basılsın kabul edilmez.
        var again = shown
        for _ in 0..<3 {
            again = engine().recheck(again)
            #expect(again.map(\.canClean) == [false])
        }
        again = engine().review(again.map(\.part))
        #expect(again.map(\.canClean) == [false])
        _ = await engine().clean(again.map(\.part))
        #expect(fake.exists("\(folder)/kaynak.swift") && fake.exists("Kenara/Build/x"))
        // Asıl klasör yerine dönerse yeniden seçilebilir.
        #expect(rename(fake.path(folder), fake.path("Yabanci")) == 0 && rename(fake.path("Kenara"), fake.path(folder)) == 0)
        #expect(engine().recheck(again).map(\.canClean) == [true])
    }

    @Test("Onayda 'projesi yok' ve 'daha yenisi var' bilgileri tazelenir")
    func reviewRefreshesAdvice() throws {
        let project = "Library/Developer/Xcode/DerivedData/App-aaaaaaaaaaaaaaaaaaaaaaaaaaaa"
        let support = "Library/Developer/Xcode/iOS DeviceSupport"
        fake.file("\(project)/Build/x")
        let info: NSDictionary = ["WorkspacePath": fake.path("Desktop/app/app.xcodeproj"), "LastAccessedDate": Date.now]
        info.write(toFile: fake.path("\(project)/info.plist"), atomically: true)
        fake.file("\(support)/iPhone18,3 26.0 (23A1)/Symbols/a")
        fake.file("\(support)/iPhone18,3 27.0 (24A1)/Symbols/a")
        let parts = fake.scan(.xcodeBuilds).parts + fake.scan(.deviceSupport).parts.filter(\.isSuperseded)
        #expect(parts.map(\.isOrphan) == [true, false] && parts.map(\.isSuperseded) == [false, true])

        fake.folder("Desktop/app")
        try FileManager.default.removeItem(atPath: fake.path("\(support)/iPhone18,3 27.0 (24A1)"))
        let shown = engine().review(parts).map(\.part)
        #expect(shown.count == 2 && shown.allSatisfy { !$0.isOrphan && !$0.isSuperseded })
    }

    @Test("'Yeniden denetle' hazır olanı baştan ölçmez: arada giren dosya onaylanmış sayılmaz")
    func recheckKeepsTheConfirmedMeasurement() async throws {
        fake.file("Library/Caches/pip/http/a")
        fake.file("Library/Caches/com.spotify.client/Data/a")
        let parts = fake.scan(.pip).parts + fake.scan(.spotify).parts
        let spotify = ProcessRecord(pid: 5, executable: "/Applications/Spotify.app/Contents/MacOS/Spotify")
        let shown = engine(FakeInspector(list: [spotify])).review(parts)
        #expect(shown.map(\.canClean) == [true, false])

        fake.file("Library/Caches/pip/http/degerli")
        fake.file("Library/Caches/com.spotify.client/Data/b")
        let again = engine().recheck(shown)
        #expect(again.map(\.canClean) == [true, true])
        #expect(again.first?.part == shown.first?.part)
        #expect(again.last?.part.size.files == 2)
        let result = await engine().clean(again.map(\.part))
        #expect(!result.isComplete)
        #expect(fake.exists("Library/Caches/pip/http/degerli") && !fake.exists("Library/Caches/pip/http/a"))
        #expect(!fake.exists("Library/Caches/com.spotify.client/Data"))
    }

    @Test("Açık uygulamalar bir an öğrenilemezse onaydaki ölçüm yine korunur")
    func failedCheckKeepsTheConfirmedMeasurement() async throws {
        fake.file("Library/Caches/pip/http/a")
        let shown = engine().review(fake.scan(.pip).parts)
        fake.file("Library/Caches/pip/http/degerli")
        let failed = engine(FakeInspector(isUnavailable: true)).recheck(shown)
        #expect(failed.map(\.canClean) == [false])
        let recovered = engine().recheck(failed)
        #expect(recovered.map(\.canClean) == [true] && recovered.first?.part == shown.first?.part)
        _ = await engine().clean(recovered.map(\.part))
        #expect(fake.exists("Library/Caches/pip/http/degerli") && !fake.exists("Library/Caches/pip/http/a"))
    }

    @Test("'Yeniden denetle' kaybolanı düşürür, okunamayanı bekletir, onaydaki ölçümü unutmaz")
    func recheckNoticesWhatHappenedMeanwhile() async throws {
        let derived = "Library/Developer/Xcode/DerivedData"
        fake.file("Library/Caches/pip/http/a")
        fake.file(".npm/_cacache/content-v2/a")
        fake.file("\(derived)/ModuleCache.noindex/x")
        fake.file("\(derived)/SDKStatCaches.noindex/x")
        let shown = engine().review([CacheKind.pip, .npm, .xcodeBuilds].flatMap { fake.scan($0).parts })
        #expect(shown.map(\.canClean) == [true, true, true])

        try FileManager.default.removeItem(atPath: fake.path(".npm/_cacache"))
        try FileManager.default.removeItem(atPath: fake.path("\(derived)/SDKStatCaches.noindex"))
        fake.file("Library/Caches/pip/http/degerli")
        fake.chmod("Library/Caches/pip", 0)
        let closed = engine().recheck(shown)
        #expect(closed.map(\.part.title) == ["pip", "Shared build files"])
        #expect(closed.map(\.canClean) == [false, true])
        #expect(closed.last?.part.folderNames == ["ModuleCache.noindex"])

        fake.chmod("Library/Caches/pip", 0o755)
        let opened = engine().recheck(closed)
        #expect(opened.map(\.canClean) == [true, true])
        _ = await engine().clean(opened.map(\.part))
        #expect(fake.exists("Library/Caches/pip/http/degerli") && !fake.exists("Library/Caches/pip/http/a"))
    }

    @Test("Onay beklerken yeniden derlenen proje artık önerilmez")
    func recheckSeesNewActivity() throws {
        let folder = "Library/Developer/Xcode/DerivedData/App-aaaaaaaaaaaaaaaaaaaaaaaaaaaa"
        let longAgo = Date.now.addingTimeInterval(-40 * 86_400)
        fake.folder("Desktop/app")
        fake.file("\(folder)/Build/x")
        let info: NSDictionary = ["WorkspacePath": fake.path("Desktop/app/app.xcodeproj"), "LastAccessedDate": longAgo]
        info.write(toFile: fake.path("\(folder)/info.plist"), atomically: true)
        for file in ["Build/x", "info.plist"] {
            try FileManager.default.setAttributes([.modificationDate: longAgo], ofItemAtPath: fake.path("\(folder)/\(file)"))
        }
        var selection = Selection()
        selection.add(Suggestion(rows: [fake.scan(.xcodeBuilds)]))
        let shown = selection.reconcile(engine().review(fake.scan(.xcodeBuilds).parts))
        #expect(shown.first?.part.advice() == .unused)
        fake.file("\(folder)/Build/yeni")
        let again = engine().recheck(shown)
        #expect(again.first?.part.advice() == .inUse && again.first?.part.folders == shown.first?.part.folders)
        #expect(selection.reconcile(again).isEmpty && selection.isEmpty)
    }

    @Test("'Yeniden denetle' öneriyi tazeler, ölçümü değil")
    func recheckRefreshesAdviceOnly() throws {
        let support = "Library/Developer/Xcode/iOS DeviceSupport"
        for folder in ["iPhone18,3 26.0 (23A1)", "iPhone18,3 27.0 (24A1)"] {
            let file = fake.file("\(support)/\(folder)/Symbols/a")
            try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(-20 * 86_400)], ofItemAtPath: file)
        }
        var selection = Selection()
        selection.add(Suggestion(rows: [fake.scan(.deviceSupport)]))
        let shown = selection.reconcile(engine().review(fake.scan(.deviceSupport).parts.filter(selection.contains)))
        #expect(shown.map(\.part.isSuperseded) == [true])
        try FileManager.default.removeItem(atPath: fake.path("\(support)/iPhone18,3 27.0 (24A1)"))
        let again = engine().recheck(shown)
        #expect(again.map(\.part.isSuperseded) == [false])
        #expect(again.first?.part.folders == shown.first?.part.folders)
        #expect(selection.reconcile(again).isEmpty)
    }

    @Test("Öneriden işaretlenip artık önerilmeyen parça onaya çıkmaz")
    func reconcilesStaleSuggestions() throws {
        let support = "Library/Developer/Xcode/iOS DeviceSupport"
        for folder in ["iPhone18,3 26.0 (23A1)", "iPhone18,3 27.0 (24A1)"] {
            let file = fake.file("\(support)/\(folder)/Symbols/a")
            try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(-20 * 86_400)], ofItemAtPath: file)
        }
        let row = fake.scan(.deviceSupport)
        var suggested = Selection(), byHand = Selection()
        suggested.add(Suggestion(rows: [row]))
        let old = try #require(row.parts.first(where: suggested.contains))
        byHand.set(old, true)
        #expect(suggested.reconcile(engine().review([old])).count == 1)

        try FileManager.default.removeItem(atPath: fake.path("\(support)/iPhone18,3 27.0 (24A1)"))
        let items = engine().review([old])
        #expect(suggested.reconcile(items).isEmpty && suggested.isEmpty)
        #expect(byHand.reconcile(items).map(\.id) == [old.id] && !byHand.isEmpty)
    }

    @Test("Yeniden taramada hiçbir şey kendiliğinden seçilmez")
    func selectionNeverGrows() throws {
        let derived = "Library/Developer/Xcode/DerivedData", support = "Library/Developer/Xcode/iOS DeviceSupport"
        func rows() -> [CacheRow] { CacheKind.allCases.map(fake.scan) }
        func selected(_ selection: Selection) -> [String] { rows().flatMap(\.parts).filter(selection.contains).flatMap(\.folderNames).sorted() }
        fake.file("\(derived)/ModuleCache.noindex/x")
        fake.file("\(derived)/App-aaaaaaaaaaaaaaaaaaaaaaaaaaaa/x")
        var selection = Selection()
        #expect(selection.isEmpty)
        for part in rows().flatMap(\.parts) { selection.set(part, true) }
        #expect(selected(selection) == ["App-aaaaaaaaaaaaaaaaaaaaaaaaaaaa", "ModuleCache.noindex"].sorted())

        // Gruba yeni klasör katıldı, projenin yerine de başkası geldi.
        fake.file("\(derived)/SDKStatCaches.noindex/x")
        #expect(rename(fake.path("\(derived)/App-aaaaaaaaaaaaaaaaaaaaaaaaaaaa"), fake.path("Kenara")) == 0)
        fake.file("\(derived)/App-aaaaaaaaaaaaaaaaaaaaaaaaaaaa/x")
        selection.refresh(rows())
        #expect(selection.isEmpty && selected(selection).isEmpty)

        // Öneriden gelen işaret, öneri geçersizleşince kalkar; elle konan kalır.
        for folder in ["iPhone18,3 26.0 (23A1)", "iPhone18,3 26.1 (23B1)", "iPhone18,3 27.0 (24A1)"] {
            let file = fake.file("\(support)/\(folder)/Symbols/a")
            try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(-20 * 86_400)], ofItemAtPath: file)
        }
        selection.add(Suggestion(rows: rows()))
        #expect(selected(selection) == ["iPhone18,3 26.0 (23A1)", "iPhone18,3 26.1 (23B1)"])
        let byHand = try #require(rows().flatMap(\.parts).first { $0.title == "iPhone18,3 26.0 (23A1)" })
        selection.set(byHand, false)
        selection.set(byHand, true)
        // 27.0 gidince en yeni sürüm 26.1 olur: diskte durduğu halde işareti kalkar.
        try FileManager.default.removeItem(atPath: fake.path("\(support)/iPhone18,3 27.0 (24A1)"))
        selection.refresh(rows())
        #expect(selected(selection) == ["iPhone18,3 26.0 (23A1)"])
        // Artık 26.0 da önerilmiyor, ama onu kullanıcı kendisi işaretledi.
        try FileManager.default.removeItem(atPath: fake.path("\(support)/iPhone18,3 26.1 (23B1)"))
        selection.refresh(rows())
        #expect(selected(selection) == ["iPhone18,3 26.0 (23A1)"])
        selection.set(byHand, false)
        #expect(selection.isEmpty)
    }

    @Test("Onayda engelli, denetlenemeyen veya okunamayan parça silinemez")
    func reviewBlocksUnsafeParts() {
        fake.file("Library/Caches/pip/http/a")
        let parts = fake.scan(.pip).parts
        let pip = ProcessRecord(pid: 5, executable: "/opt/pip3")
        #expect(engine(FakeInspector(list: [pip])).review(parts).map(\.canClean) == [false])
        #expect(engine(FakeInspector(isUnavailable: true)).review(parts).map(\.canClean) == [false])
        fake.chmod("Library/Caches/pip", 0o000)
        #expect(engine().review(parts).map(\.canClean) == [false])
    }

    @Test("Uygulama açıksa hiçbir şey silinmez")
    func blockedKeepsFiles() async {
        fake.file("Library/Caches/com.spotify.client/a")
        let spotify = ProcessRecord(pid: 5, executable: "/Applications/Spotify.app/Contents/MacOS/Spotify")
        let result = await engine(FakeInspector(list: [spotify])).clean(fake.scan(.spotify).parts)
        guard case .blocked(let blockers)? = result.items.first?.outcome else { Issue.record("engellenmedi"); return }
        #expect(blockers.map(\.name) == ["Spotify"])
        #expect(result.measuredGain == 0)
        #expect(!result.hasGained && !result.hasRemoved && !result.isComplete)
        #expect(fake.exists("Library/Caches/com.spotify.client/a"))
    }

    @Test("Süreç listesi alınamazsa silinmez")
    func failsClosed() async {
        fake.file("Library/Caches/pip/http/a")
        let result = await engine(FakeInspector(isUnavailable: true)).clean(fake.scan(.pip).parts)
        #expect(result.items.map(\.outcome) == [.checkFailed])
        #expect(fake.exists("Library/Caches/pip/http/a"))
    }

    @Test("Grubun kaybolan üyesinin boyutu kazanç sayılmaz")
    func countsOnlyWhatItDeleted() async throws {
        let derived = "Library/Developer/Xcode/DerivedData"
        fake.file("\(derived)/ModuleCache.noindex/x", bytes: 1 << 20)
        fake.file("\(derived)/SDKStatCaches.noindex/x", bytes: 5 << 20)
        let parts = fake.scan(.xcodeBuilds).parts
        try FileManager.default.removeItem(atPath: fake.path("\(derived)/SDKStatCaches.noindex"))
        let result = await engine().clean(parts)
        #expect(result.items.map(\.outcome) == [.cleaned])
        #expect(result.expectedGain < 2 << 20)
        // Geçmişte de yalnızca gerçekten silinen klasör yazar.
        #expect(CleanupRecord(result)?.items?.map(\.paths) == [["~/\(derived)/ModuleCache.noindex"]])
    }

    @Test("Hiçbir dosya silinemediyse 'bir kısmı silindi' denmez")
    func reportsTotalFailure() async {
        let locked = fake.file("Library/Caches/pip/http/sabit")
        chflags(locked, UInt32(UF_IMMUTABLE))
        defer { chflags(locked, 0) }
        let result = await engine().clean(fake.scan(.pip).parts)
        guard case .failed? = result.items.first?.outcome else { Issue.record("\(result.items)"); return }
        #expect(result.expectedGain == 0)
    }

    @Test("Taramadan sonra kaybolan klasör açılan yer sayılmaz")
    func doesNotClaimMissingFolder() async throws {
        fake.file("Library/Caches/pip/http/a", bytes: 1 << 20)
        let parts = fake.scan(.pip).parts
        try FileManager.default.removeItem(atPath: fake.path("Library/Caches/pip"))
        let result = await engine().clean(parts)
        #expect(result.items.map(\.outcome) == [.alreadyGone])
        #expect(result.expectedGain == 0)
    }

    @Test("Taramadan sonra bağlantıya dönüşen klasör reddedilir")
    func refusesFolderSwappedAfterScan() async throws {
        fake.file("Library/Caches/pip/http/a")
        fake.file("Desktop/proje/kaynak")
        let parts = fake.scan(.pip).parts
        try FileManager.default.removeItem(atPath: fake.path("Library/Caches/pip"))
        fake.link("Library/Caches/pip", to: fake.path("Desktop/proje"))
        let result = await engine().clean(parts)
        #expect(result.items.map(\.outcome) == [.refused(.path(.redirected))])
        #expect(fake.exists("Desktop/proje/kaynak"))
    }
}

@Suite("Bildirim kuralı")
struct AlertPolicyTests {
    let gb = SizeText.gigabyte
    let now = Date.now

    func alerts(free: Int64, cleanable: Int64, daysSince: Double? = nil, settings: AlertSettings = AlertSettings()) -> Bool {
        AlertPolicy.shouldAlert(
            free: free * gb, cleanable: cleanable * gb,
            lastAlert: daysSince.map { now.addingTimeInterval(-$0 * 86_400) }, now: now, settings: settings
        )
    }

    @Test("İki koşul birlikte gerekir")
    func needsBothConditions() {
        #expect(alerts(free: 49, cleanable: 5))
        #expect(!alerts(free: 50, cleanable: 20))
        #expect(!alerts(free: 10, cleanable: 4))
    }

    @Test("Haftada birden sık gelmez")
    func respectsQuietPeriod() {
        #expect(!alerts(free: 10, cleanable: 20, daysSince: 6.9))
        #expect(alerts(free: 10, cleanable: 20, daysSince: 7))
        #expect(alerts(free: 10, cleanable: 20, daysSince: -30))
    }

    @Test("Ayarlar geçerlidir")
    func usesSettings() {
        #expect(alerts(free: 90, cleanable: 2, settings: AlertSettings(freeBelowGB: 100, cleanableAtLeastGB: 1)))
        #expect(!alerts(free: 1, cleanable: 99, settings: AlertSettings(isEnabled: false)))
    }
}
