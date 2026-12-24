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
