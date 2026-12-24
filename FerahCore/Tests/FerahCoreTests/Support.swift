import Foundation
@testable import FerahCore

/// Geçici klasörde kurulan sahte ev. Testler gerçek ev klasöründe hiçbir şey yazmaz veya silmez.
final class FakeHome {
    let home: HomeDirectory
    private let root: URL

    init() {
        root = FileManager.default.temporaryDirectory.appending(path: "ferah-test-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: root.appending(path: "ev"), withIntermediateDirectories: true)
        home = HomeDirectory(path: root.appending(path: "ev").path)!
        precondition(home != HomeDirectory.real)
    }

    deinit {
        // Testlerin kapattığı izinleri geri açar ki geçici klasör temizlenebilsin.
        let restore = Process()
        restore.executableURL = URL(filePath: "/bin/chmod")
        restore.arguments = ["-R", "u+rwx", root.path]
        restore.standardError = FileHandle.nullDevice
        try? restore.run()
        restore.waitUntilExit()
        try? FileManager.default.removeItem(at: root)
    }

    /// Evin dışında ama aynı geçici klasörde bir yol.
    func outside(_ path: String) -> String { URL(filePath: home.path).deletingLastPathComponent().appending(path: path).path }
    func path(_ relative: String) -> String { home.path + "/" + relative }
    func exists(_ relative: String) -> Bool { Self.exists(path(relative)) }

    static func exists(_ path: String) -> Bool {
        var info = stat()
        return lstat(path, &info) == 0
    }

    @discardableResult
    func file(_ relative: String, bytes: Int = 4096) -> String {
        Self.write(path(relative), bytes: bytes)
        return path(relative)
    }

    static func write(_ path: String, bytes: Int = 4096) {
        let url = URL(filePath: path)
        try! FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try! Data(repeating: 7, count: bytes).write(to: url)
    }

    func folder(_ relative: String) {
        try! FileManager.default.createDirectory(atPath: path(relative), withIntermediateDirectories: true)
    }

    func link(_ relative: String, to destination: String) {
        let parent = URL(filePath: path(relative)).deletingLastPathComponent()
        try! FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        try! FileManager.default.createSymbolicLink(atPath: path(relative), withDestinationPath: destination)
    }

    func chmod(_ relative: String, _ mode: mode_t) { _ = Darwin.chmod(path(relative), mode) }

    func mode(_ relative: String) -> mode_t {
        var info = stat()
        return lstat(path(relative), &info) == 0 ? info.st_mode & 0o777 : 0
    }

    func scan(_ kind: CacheKind) -> CacheRow { Scanner(home: home).scan(kind) }
}

struct FakeInspector: ProcessInspecting {
    var list: [ProcessRecord] = []
    var isUnavailable = false

    func processes(checking paths: [String]) throws -> [ProcessRecord] {
        if isUnavailable { throw ProcessListUnavailable() }
        return list
    }
}

/// Verilen sayıda sorudan sonra açılmış görünen araç.
final class LateTool: ProcessInspecting, @unchecked Sendable {
    private let lock = NSLock()
    private var questionsLeft: Int
    private let tool: ProcessRecord

    init(_ tool: ProcessRecord, afterQuestions count: Int) {
        self.tool = tool
        questionsLeft = count
    }

    func processes(checking paths: [String]) throws -> [ProcessRecord] {
        lock.withLock {
            questionsLeft -= 1
            return questionsLeft < 0 ? [tool] : []
        }
    }
}

func du(_ path: String) -> Int64 {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(filePath: "/usr/bin/du")
    process.arguments = ["-skx", path]
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    try! process.run()
    let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    process.waitUntilExit()
    return Int64(output.split(separator: "\t").first.map(String.init) ?? "")! * 1024
}
