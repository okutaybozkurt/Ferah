import Darwin
import Foundation

public struct FolderSize: Sendable, Hashable {
    /// Diskte gerçekten kaplanan alan (`du` ile aynı hesap), dosyaların görünen boyutu değil.
    public var bytes: Int64 = 0
    public var newestChange: Date?
    public var files = 0
    /// Okunamayan alt klasör sayısı. Sıfırdan büyükse gerçek boyut `bytes`tan fazladır.
    public var unreadable = 0

    public init(bytes: Int64 = 0, newestChange: Date? = nil, files: Int = 0, unreadable: Int = 0) {
        self.bytes = bytes
        self.newestChange = newestChange
        self.files = files
        self.unreadable = unreadable
    }

    public var text: String {
        guard unreadable > 0 else { return SizeText.string(bytes) }
        return bytes > 0 ? String(localized: "At least \(SizeText.string(bytes))") : String(localized: "No access")
    }

    public static func + (a: FolderSize, b: FolderSize) -> FolderSize {
        FolderSize(
            bytes: a.bytes + b.bytes,
            newestChange: [a.newestChange, b.newestChange].compactMap(\.self).max(),
            files: a.files + b.files, unreadable: a.unreadable + b.unreadable
        )
    }
}

/// Ölçülen klasörün o andaki yeri ve izni. İkisinden biri sonradan değiştiyse klasör onaylanan klasör değildir.
struct FolderStamp: Sendable, Hashable {
    let parent: ino_t
    let name: String
    let mode: mode_t
}

/// Bir klasörün ölçümü ve ölçüme nelerin girdiği.
struct Measurement: Sendable, Hashable {
    var size = FolderSize()
    /// Ölçülen her dosya ve son değişiklik anı. Silme yalnızca bire bir aynı duran dosyayı kabul eder: sonradan gelen,
    /// değişen veya taşınan dosya burada yoktur ya da tarihi tutmaz. Bilgisayarın saatine bakılmaz, saat geri alınabilir.
    var files: [ino_t: Int64] = [:]
    /// İçi eksiksiz okunan klasörler. Silme başka klasöre girmez.
    var folders: [ino_t: FolderStamp] = [:]
    /// Klasörün içinde duran ama aracın açmadığı şeyler; ölçüme ve silmeye girmez.
    var unrecognized: [String] = []
    /// `size`ın `CacheDefinition.contents` bölümlerine dağılımı; yalnızca kullanıcıya göstermek içindir.
    var contents: [Int: FolderSize] = [:]
}

/// Taramada görülen klasör. Silme yalnızca tam olarak bu klasörü kabul eder.
public struct ScannedFolder: Sendable, Hashable {
    public let target: DeletionTarget
    public let identity: FolderIdentity
    let measurement: Measurement
    /// Adının yanında içi de aracın kendi klasörüne benziyor mu?
    var isRecognized = true

    public var size: FolderSize { measurement.size }
    var isReadable: Bool { size.bytes > 0 || size.unreadable == 0 }
}

enum DirectoryMeter {
    static func scan(_ target: DeletionTarget, in home: HomeDirectory) throws(PathGuardError) -> ScannedFolder {
        let handle = try PathGuard.open(target.components, in: home)
        guard let info = handle.status() else { throw .other(errno) }
        return ScannedFolder(
            target: target, identity: FolderIdentity(info),
            measurement: try measure(
                target.components, in: home, covers: target.covers, contentIndex: target.contentIndex
            ),
            isRecognized: try target.isRecognized(handle)
        )
    }

    /// Açılamayan klasör; yalnızca listede "erişim yok" göstermek içindir, seçilip silinemez.
    static func unreadable(_ target: DeletionTarget, in home: HomeDirectory) -> ScannedFolder {
        var info = stat()
        fstatat(AT_FDCWD, home.path(appending: target.components), &info, AT_SYMLINK_NOFOLLOW_ANY)
        return ScannedFolder(
            target: target, identity: FolderIdentity(info), measurement: Measurement(size: FolderSize(unreadable: 1))
        )
    }

    /// Klasörü bağlantı takip etmeden ve başka diske geçmeden ölçer.
    /// `covers`: klasörün doğrudan içindeki hangi adlar ölçüme girer?
    /// `contentIndex`: o ad ve altındakiler hangi bölümde toplanır?
    static func measure(
        _ components: [String], in home: HomeDirectory, covers: (String, EntryType) -> Bool = { _, _ in true },
        contentIndex: (String) -> Int = { _ in 0 }
    ) throws(PathGuardError) -> Measurement {
        guard let opened = try PathGuard.open(components, in: home).status() else { throw .other(errno) }

        var size = FolderSize()
        var files: [ino_t: Int64] = [:]
        var folders: [ino_t: FolderStamp] = [:]
        var newest = timespec()
        var countedLinks = Set<UInt64>()
        var unrecognized: [String] = []
        var contents: [Int: FolderSize] = [:]
        var content = 0

        guard let root = strdup(home.path(appending: components)) else { throw .other(ENOMEM) }
        defer { free(root) }
        var argv: [UnsafeMutablePointer<CChar>?] = [root, nil]
        guard let stream = fts_open(&argv, FTS_PHYSICAL | FTS_XDEV | FTS_NOCHDIR, nil) else {
            throw PathGuardError(errno: errno)
        }
        defer { fts_close(stream) }

        while true {
            errno = 0
            guard let entry = fts_read(stream) else {
                let code = errno
                // Yarıda kalan ölçüm onaya eksik bir boyut götürürdü.
                guard code == 0 else { throw PathGuardError(errno: code) }
                break
            }
            let kind = Int32(entry.pointee.fts_info)
            if kind == FTS_DP { continue }
            if entry.pointee.fts_level == 1 {
                let name = (String(cString: entry.pointee.fts_path) as NSString).lastPathComponent
                let type: EntryType = switch kind {
                case FTS_D, FTS_DNR: .folder
                case FTS_F: .file
                case FTS_NS, FTS_ERR: .unknown
                default: .other
                }
                guard covers(name, type) else {
                    unrecognized.append(name)
                    fts_set(stream, entry, FTS_SKIP)
                    continue
                }
                content = contentIndex(name)
            }
            switch kind {
            case FTS_DNR where entry.pointee.fts_level == 0:
                throw PathGuardError(errno: entry.pointee.fts_errno)
            case FTS_DNR, FTS_ERR:
                size.unreadable += 1
                contents[content, default: FolderSize()].unreadable += 1
                folders[entry.pointee.fts_ino] = nil
                continue
            case FTS_NS:
                // Tarama sırasında silinen dosya sorun değil; erişim hatası ise boyutu eksik bırakır.
                if entry.pointee.fts_errno != ENOENT {
                    size.unreadable += 1
                    contents[content, default: FolderSize()].unreadable += 1
                    if let parent = entry.pointee.fts_parent { folders[parent.pointee.fts_ino] = nil }
                }
                continue
            default:
                break
            }
            guard let info = entry.pointee.fts_statp?.pointee else { continue }
            // Ölçülen, az önce bağlantı izlemeden açılan klasörün ta kendisi olmalı.
            if entry.pointee.fts_level == 0, FolderIdentity(info) != FolderIdentity(opened) { throw .redirected }
            if kind != FTS_D { files[info.st_ino] = info.changedAt }
            if kind != FTS_D, info.st_nlink > 1, !countedLinks.insert(info.st_ino).inserted { continue }
            let bytes = Int64(info.st_blocks) * 512
            let count = kind == FTS_D ? 0 : 1
            size.bytes += bytes
            size.files += count
            if entry.pointee.fts_level > 0 {
                contents[content, default: FolderSize()].bytes += bytes
                contents[content, default: FolderSize()].files += count
            }
            if kind == FTS_D {
                folders[info.st_ino] = FolderStamp(
                    parent: entry.pointee.fts_parent?.pointee.fts_ino ?? 0,
                    name: (String(cString: entry.pointee.fts_path) as NSString).lastPathComponent, mode: info.st_mode
                )
            }
            if kind == FTS_F, info.st_mtimespec.tv_sec > newest.tv_sec { newest = info.st_mtimespec }
        }
        if newest.tv_sec > 0 {
            size.newestChange = Date(timeIntervalSince1970: TimeInterval(newest.tv_sec))
        }
        return Measurement(
            size: size, files: files, folders: folders, unrecognized: unrecognized.sorted(), contents: contents
        )
    }

    /// Klasörleri açmadan tek dosyanın kapladığı alana bakar.
    static func measureFile(_ components: [String], in home: HomeDirectory) throws(PathGuardError) -> FolderSize {
        var info = stat()
        guard fstatat(AT_FDCWD, home.path(appending: components), &info, AT_SYMLINK_NOFOLLOW_ANY) == 0 else {
            throw PathGuardError(errno: errno)
        }
        guard info.st_mode & S_IFMT == S_IFREG else { throw .redirected }
        return FolderSize(bytes: Int64(info.st_blocks) * 512)
    }

    /// Yol kesinlikle yok mu? Arada bağlantı varsa bilinemez: gösterdiği disk takılı olmayabilir.
    static func isMissing(_ path: String) -> Bool {
        var info = stat()
        // Bu ikisi macOS'un kendi bağlantılarıdır.
        let real = path.hasPrefix("/tmp/") || path.hasPrefix("/var/") ? "/private" + path : path
        return fstatat(AT_FDCWD, real, &info, AT_SYMLINK_NOFOLLOW_ANY) != 0 && errno == ENOENT
    }

    /// `others`: aracın buraya koymadığı dosya ve bağlantılar; dokunulmaz, yalnızca adları söylenir.
    static func subfolders(
        of components: [String], in home: HomeDirectory
    ) throws(PathGuardError) -> (folders: [String], others: [String]) {
        let handle = try PathGuard.open(components, in: home)
        var folders: [String] = [], others: [String] = []
        for name in try DirectoryListing.entries(of: handle.fd) {
            var info = stat()
            guard fstatat(handle.fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else {
                // Bu arada silinen klasör sorun değil; erişim hatası ise "boş" diye gizlenmez.
                if errno == ENOENT { continue }
                throw PathGuardError(errno: errno)
            }
            if info.type == .folder { folders.append(name) } else if name != ".DS_Store" { others.append(name) }
        }
        return (folders.sorted(), others)
    }

    /// Küçük bir dosyayı bağlantı takip etmeden okur; bağlantıysa, okunamıyorsa veya büyükse `nil`.
    static func smallFile(_ name: String, in components: [String], of home: HomeDirectory) -> Data? {
        guard let folder = try? PathGuard.open(components, in: home) else { return nil }
        let fd = openat(folder.fd, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size <= 1 << 20 else { return nil }
        return try? file.readToEnd()
    }
}

enum DirectoryListing {
    static func entries(of fd: Int32) throws(PathGuardError) -> [String] {
        // "." yeniden açılır ki okuma konumu her listelemede baştan başlasın.
        let copy = openat(fd, ".", PathGuard.openFlags)
        guard copy >= 0 else { throw PathGuardError(errno: errno) }
        guard let stream = fdopendir(copy) else {
            let code = errno
            close(copy)
            throw PathGuardError(errno: code)
        }
        defer { closedir(stream) }

        var names: [String] = []
        while true {
            errno = 0
            guard let entry = readdir(stream) else {
                if errno != 0 { throw PathGuardError(errno: errno) }
                return names
            }
            let name = withUnsafePointer(to: &entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
            }
            if name != ".", name != ".." { names.append(name) }
        }
    }
}
