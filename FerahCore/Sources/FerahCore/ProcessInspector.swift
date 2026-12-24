import Darwin
import Foundation

public struct ProcessRecord: Sendable, Equatable {
    public let pid: pid_t
    public let parent: pid_t
    public let executable: String
    public let arguments: [String]
    /// Sorulan klasörlerin içinde açık dosyası var veya orada çalışıyor.
    public let holdsFiles: Bool
    /// Başka bir kullanıcının (örneğin `sudo` ile açılmış) süreci: ne çalıştırdığını macOS söylemez.
    public let hidesArguments: Bool

    public init(
        pid: pid_t, parent: pid_t = 1, executable: String, arguments: [String] = [], holdsFiles: Bool = false,
        hidesArguments: Bool = false
    ) {
        self.pid = pid
        self.parent = parent
        self.executable = executable
        self.arguments = arguments
        self.holdsFiles = holdsFiles
        self.hidesArguments = hidesArguments
    }

    var name: String { (executable as NSString).lastPathComponent }
}

public struct ProcessListUnavailable: Error {}

public protocol ProcessInspecting: Sendable {
    /// Tek seferde alınan süreç listesi; alınamazsa hata verir ve silme yapılmaz.
    func processes(checking paths: [String]) throws -> [ProcessRecord]
}

/// Bir aracın çalışıp çalışmadığını süreç listesinden anlar.
public struct ToolMatcher: Sendable {
    public let name: String
    public let hint: String
    let matches: @Sendable (ProcessRecord) -> Bool

    static let xcode = ToolMatcher(name: "Xcode", hint: String(localized: "Quit Xcode. If a build is running, let it finish.")) {
        ["Xcode", "xcodebuild", "XCBBuildService", "SWBBuildService"].contains($0.name)
    }
    static let spotify = ToolMatcher(name: "Spotify", hint: String(localized: "Quit Spotify.")) {
        $0.name == "Spotify"
    }
    static let androidStudio = ToolMatcher(name: "Android Studio", hint: String(localized: "Quit Android Studio.")) {
        $0.name == "studio" && $0.executable.contains(".app/Contents/MacOS/")
    }
    static let npm = ToolMatcher(name: "npm", hint: String(localized: "Stop whatever you started with npm.")) { process in
        // npm kendi başlığını "npm run dev" gibi tek parça metne çevirir.
        let title = process.arguments.first ?? ""
        if title == "npm" || title.hasPrefix("npm ") { return true }
        return process.runsScript(named: ["npm", "npx", "npm-cli.js", "npx-cli.js"])
            || process.hidesArguments && process.name == "node"
    }
    static let gradle = ToolMatcher(
        name: "Gradle",
        hint: String(localized: "It stays open in the background for a while after a build. To close it now, run ./gradlew --stop in your project folder.")
    ) { process in
        process.name == "java" && (process.hidesArguments || process.arguments.contains {
            $0.contains("org.gradle.") || $0.contains("gradle-wrapper.jar")
                || $0.contains("gradle-launcher") || $0.contains("org.jetbrains.kotlin.daemon")
        })
    }
    static let pip = ToolMatcher(name: "pip", hint: String(localized: "Wait for the current Python install to finish.")) { process in
        if process.runsScript(named: ["pip", "pip3"]) || process.name.hasPrefix("pip") { return true }
        guard process.isPython else { return false }
        return process.hidesArguments || process.pythonModules.contains { $0 == "pip" || $0.hasPrefix("pip.") }
    }
    static let uv = ToolMatcher(name: "uv", hint: String(localized: "Stop whatever you started with uv.")) {
        $0.name == "uv" || $0.name == "uvx"
    }
}

private extension ProcessRecord {
    var isPython: Bool {
        let name = name.lowercased()
        return ["python", "pypy", "graalpy"].contains { name.hasPrefix($0) }
    }

    /// "-m pip", "-mpip" ve "-Im pip" yazımlarındaki modül adları.
    var pythonModules: [String] {
        arguments.indices.compactMap { index in
            let flag = arguments[index]
            guard flag.hasPrefix("-"), !flag.hasPrefix("--"), let m = flag.firstIndex(of: "m") else { return nil }
            let attached = String(flag[flag.index(after: m)...])
            return attached.isEmpty ? arguments.dropFirst(index + 1).first : attached
        }
    }

    /// `node /…/npm-cli.js` veya `python3 -u /…/pip3.14` gibi çağrılar. Yorumlayıcının seçenekleri betikten önce
    /// gelebildiği için onlarda her argümana bakılır: yanılırsa fazladan engeller, eksik değil.
    func runsScript(named names: Set<String>) -> Bool {
        let candidates = isPython || name == "node" ? arguments[...] : arguments.prefix(2)
        return candidates.contains { argument in
            let base = (argument as NSString).lastPathComponent
            return names.contains(base) || (names.contains("pip3") && base.hasPrefix("pip3."))
        }
    }
}

public struct Blocker: Sendable, Hashable {
    public let name: String
    public let hint: String
    /// Aracı başka bir uygulama açtıysa onun adı ("npm'i Claude açmış" gibi).
    public let openedBy: String?
}

enum BlockerFinder {
    static func blockers(
        for kind: CacheKind, paths: [String], inspector: some ProcessInspecting
    ) throws -> [Blocker] {
        let processes = try inspector.processes(checking: paths).filter { $0.pid != getpid() }
        let byPID = Dictionary(processes.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })

        var found: [Blocker] = []
        for process in processes {
            let blocker: Blocker
            if let tool = kind.definition.blockers.first(where: { $0.matches(process) }) {
                blocker = Blocker(name: tool.name, hint: tool.hint, openedBy: owner(of: process, in: byPID, not: tool.name))
            } else if !isSpotlight(process), process.holdsFiles || process.refers(to: paths) {
                let name = displayName(process)
                blocker = Blocker(
                    name: name, hint: String(localized: "It's using this folder right now. Quit it and try again."),
                    openedBy: owner(of: process, in: byPID, not: name)
                )
            } else {
                continue
            }
            if !found.contains(where: { $0.name == blocker.name }) { found.append(blocker) }
        }
        return found
    }

    /// Spotlight arama için her dosyaya kısa süre dokunur; silmeye tek istisna odur.
    private static func isSpotlight(_ process: ProcessRecord) -> Bool {
        process.executable.hasPrefix("/System/Library/Frameworks/CoreServices.framework/")
            && ["mds", "mds_stores", "mdworker", "mdworker_shared"].contains(process.name)
    }

    private static func displayName(_ process: ProcessRecord) -> String {
        // Java, Android Studio paketinin içinden çalışsa da Android Studio açık demek değildir.
        if process.name == "java" { return "Java" }
        return appName(process) ?? (process.name.isEmpty ? String(localized: "An unknown app") : process.name)
    }

    private static func appName(_ process: ProcessRecord) -> String? {
        process.executable.split(separator: "/").first { $0.hasSuffix(".app") }.map { String($0.dropLast(4)) }
    }

    private static func owner(of process: ProcessRecord, in all: [pid_t: ProcessRecord], not name: String) -> String? {
        var current = process
        for _ in 0..<20 {
            guard current.parent > 1, let parent = all[current.parent] else { return nil }
            if let app = appName(parent), app != name, parent.name != "java" { return app }
            current = parent
        }
        return nil
    }
}

private extension ProcessRecord {
    /// Programın kendisi veya bir argümanı (Java'nın "a.jar:b.jar" listesi dahil) klasörün içinde mi?
    func refers(to paths: [String]) -> Bool {
        executable.isInside(any: paths) || arguments.contains { argument in
            argument.split(whereSeparator: { $0 == ":" || $0 == "=" }).contains { String($0).isInside(any: paths) }
        }
    }
}

extension String {
    func isInside(any folders: [String]) -> Bool {
        let dataVolume = "/System/Volumes/Data"
        let path = hasPrefix(dataVolume + "/") ? String(dropFirst(dataVolume.count)) : self
        return folders.contains { path == $0 || path.hasPrefix($0 + "/") }
    }
}

/// Bir süreçten okunabilenler; `nil` alan okunamamış demektir.
struct ProcessReading {
    var pid: pid_t
    var parent: pid_t = 1
    /// Başka kullanıcının sürecinde macOS yalnızca programın yerini söyler.
    var isOwn = true
    var executable: String?
    /// Çekirdeğin her süreç için tuttuğu, 16 harfe kısaltılmış ad.
    var shortName = ""
    var command: (path: String, arguments: [String])?
    var holdsFiles: Bool?

    /// Kendi sürecimiz tam okunamadıysa veya adı bile bilinmiyorsa `nil`: ne olduğu bilinmeden "engel yok" denemez.
    var record: ProcessRecord? {
        if isOwn, command == nil || holdsFiles == nil { return nil }
        // Çalışırken güncellenen programın dosyası silinmiş olabilir; açılıştaki yolu kullanılır.
        let program = executable ?? command?.path ?? shortName
        guard !program.isEmpty else { return nil }
        return ProcessRecord(
            pid: pid, parent: parent, executable: program, arguments: command?.arguments ?? [],
            holdsFiles: holdsFiles ?? false, hidesArguments: command == nil
        )
    }
}

public struct SystemProcessInspector: ProcessInspecting {
    public init() {}

    public func processes(checking paths: [String]) throws -> [ProcessRecord] {
        let pids = Self.allPIDs()
        guard !pids.isEmpty else { throw ProcessListUnavailable() }
        return try pids.compactMap { try Self.record(of: $0, checking: paths) }
    }

    /// Süreç kapandıysa `nil`. Yaşıyor ama okunamıyorsa birkaç kez denenir (tam açılıyor olabilir), sonra hata verilir.
    private static func record(of pid: pid_t, checking paths: [String]) throws -> ProcessRecord? {
        for attempt in 0..<4 {
            if attempt > 0 { usleep(25_000) }
            var info = proc_bsdshortinfo()
            let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
            errno = 0
            guard proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &info, size) == size else {
                if errno == ESRCH { return nil }
                continue
            }
            if info.pbsi_status == UInt32(SZOMB) { return nil }
            var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
            let reading = ProcessReading(
                pid: pid, parent: pid_t(info.pbsi_ppid),
                isOwn: info.pbsi_uid == getuid() && info.pbsi_ruid == getuid(),
                executable: proc_pidpath(pid, &path, UInt32(path.count)) > 0 ? string(path) : nil,
                shortName: string(info.pbsi_comm),
                command: command(of: pid), holdsFiles: holdsFiles(pid, in: paths)
            )
            if let record = reading.record { return record }
        }
        throw ProcessListUnavailable()
    }

    private static func allPIDs() -> [pid_t] {
        var room = Int(proc_listallpids(nil, 0)) + 256
        guard room > 256 else { return [] }
        // Liste tam dolduysa arada yeni programlar açılmış ve dışarıda kalmış olabilir.
        while true {
            var pids = [pid_t](repeating: 0, count: room)
            let filled = Int(proc_listallpids(&pids, Int32(room * MemoryLayout<pid_t>.stride)))
            if filled < room { return pids.prefix(max(0, filled)).filter { $0 > 0 } }
            room *= 2
        }
    }

    /// `nil`: sürecin açık dosyaları okunamadı.
    private static func holdsFiles(_ pid: pid_t, in paths: [String]) -> Bool? {
        var directories = proc_vnodepathinfo()
        let directoriesSize = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &directories, directoriesSize) == directoriesSize else {
            return nil
        }
        if string(directories.pvi_cdir.vip_path).isInside(any: paths) { return true }

        // Çekirdek gereken yerden biraz fazlasını söyler; liste tam dolarsa arada yeni dosyalar açılmış olabilir.
        let stride = MemoryLayout<proc_fdinfo>.stride
        var room = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard room > 0 else { return nil }
        var descriptors: [proc_fdinfo] = []
        var filled = room
        while filled >= room {
            room *= 2
            descriptors = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(room) / stride)
            errno = 0
            filled = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &descriptors, room)
        }
        // Sıfır hem "açık dosyası yok" hem "okunamadı" demek olabilir.
        guard filled > 0 || errno == 0 else { return nil }
        for descriptor in descriptors.prefix(Int(filled) / stride) where descriptor.proc_fdtype == UInt32(PROX_FDTYPE_VNODE) {
            var file = vnode_fdinfowithpath()
            let size = Int32(MemoryLayout<vnode_fdinfowithpath>.size)
            errno = 0
            if proc_pidfdinfo(pid, descriptor.proc_fd, PROC_PIDFDVNODEPATHINFO, &file, size) == size {
                if string(file.pvip.vip_path).isInside(any: paths) { return true }
            } else if !isHarmless(errno) {
                return nil
            }
        }
        return false
    }

    /// Açık dosyanın yolu okunamadığında önbellekte olmadığı yine de bilinebilir mi?
    /// EBADF: bu arada kapanmış. EPERM: macOS'un Ferah'tan gizlediği korumalı bir yerde (Ekran Süresi verisi gibi);
    /// hata sürece değil dosyaya bağlıdır ve önbelleği az önce okuyabildik, yani dosya orada değil.
    static func isHarmless(_ code: Int32) -> Bool { code == EBADF || code == EPERM }

    /// Programın açılıştaki yolu ve argümanları; ardından gelen ortam değişkenlerine bakmaz. Okunamazsa `nil`.
    private static func command(of pid: pid_t) -> (path: String, arguments: [String])? {
        var query = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&query, 3, nil, &size, nil, 0) == 0, size > 4 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&query, 3, &buffer, &size, nil, 0) == 0, size > 4 else { return nil }

        let count = buffer.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
        let bytes = buffer[4..<size]
        guard let pathEnd = bytes.firstIndex(of: 0) else { return nil }
        let path = String(decoding: bytes[..<pathEnd], as: UTF8.self)
        guard var index = bytes[pathEnd...].firstIndex(where: { $0 != 0 }) else { return (path, []) }
        var result: [String] = []
        while result.count < Int(count), index < bytes.endIndex {
            let end = bytes[index...].firstIndex(of: 0) ?? bytes.endIndex
            result.append(String(decoding: bytes[index..<end], as: UTF8.self))
            index = end + 1
        }
        return (path, result)
    }

    private static func string<T>(_ tuple: T) -> String {
        withUnsafeBytes(of: tuple) { string($0) }
    }

    private static func string(_ buffer: [CChar]) -> String {
        buffer.withUnsafeBytes { string($0) }
    }

    private static func string(_ raw: UnsafeRawBufferPointer) -> String {
        String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
    }
}
