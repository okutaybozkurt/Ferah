import Darwin

/// Klasörün diskteki değişmez kimliği. Aynı adla yerine konan başka bir klasörün kimliği farklıdır.
public struct FolderIdentity: Sendable, Hashable {
    let device: dev_t
    let inode: ino_t

    init(_ info: stat) {
        device = info.st_dev
        inode = info.st_ino
    }
}

enum EntryType {
    case folder, file
    /// Sembolik bağlantı, soket gibi şeyler; araçlar önbelleğin en üstüne bunları koymaz.
    case other
    /// Adı görülüyor ama bakılamıyor.
    case unknown
}

extension stat {
    var type: EntryType {
        switch st_mode & S_IFMT {
        case S_IFDIR: .folder
        case S_IFREG: .file
        default: .other
        }
    }

    /// İçeriğin, adın veya izinlerin son değiştiği an. Araçlar `mtime` gibi geriye alamaz.
    var changedAt: Int64 { Int64(st_ctimespec.tv_sec) * 1_000_000_000 + Int64(st_ctimespec.tv_nsec) }
}

/// Açık bir klasör (ya da tek dosya) tanıtıcısı; kapsam bitince kendiliğinden kapanır.
final class DirectoryHandle {
    let fd: Int32
    init(_ fd: Int32) { self.fd = fd }
    deinit { if fd >= 0 { close(fd) } }

    func status() -> stat? {
        var info = stat()
        return fstat(fd, &info) == 0 ? info : nil
    }

    func type(of name: String) -> EntryType {
        var info = stat()
        return fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0 ? info.type : .unknown
    }

    /// Bu klasörün içinde, verilen adda şu an duran şeyin kimliği.
    func identity(of name: String) -> FolderIdentity? {
        var info = stat()
        return fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0 ? FolderIdentity(info) : nil
    }

    /// Bu adda gerçek bir klasör var mı? Dosya veya sembolik bağlantı sayılmaz.
    func hasFolder(_ name: String) -> Bool {
        var info = stat()
        return fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0 && info.st_mode & S_IFMT == S_IFDIR
    }

    /// Çekirdeğin bu klasör için bildirdiği gerçek yol.
    func realPath() -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard fcntl(fd, F_GETPATH, &buffer) == 0 else { return nil }
        return buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
    }
}

public enum PathGuardError: Error, Equatable, Sendable {
    case missing
    /// Yolun bir parçası sembolik bağlantı ya da klasör değil.
    case redirected
    case noAccess
    case other(Int32)

    init(errno code: Int32) {
        self = switch code {
        case ENOENT: .missing
        case ELOOP, ENOTDIR: .redirected
        case EACCES, EPERM: .noAccess
        default: .other(code)
        }
    }
}

enum PathGuard {
    static let openFlags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC

    /// Ev klasöründen başlayıp her parçayı tek tek, bağlantı takip etmeden açar.
    /// Sonraki işlemler yol metniyle değil bu tanıtıcıyla yapılır; arada yolun
    /// bir bağlantıyla değiştirilmesi bu yüzden başka bir yeri etkileyemez.
    static func open(_ components: [String], in home: HomeDirectory) throws(PathGuardError) -> DirectoryHandle {
        // O_NOFOLLOW_ANY yolun hiçbir parçasında bağlantı kabul etmez; O_NOFOLLOW ile birlikte verilemez.
        let rootFD = Darwin.open(home.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
        guard rootFD >= 0 else { throw PathGuardError(errno: errno) }
        return try open(components, from: DirectoryHandle(rootFD))
    }

    static func open(_ components: [String], from folder: DirectoryHandle) throws(PathGuardError) -> DirectoryHandle {
        var current = folder
        for component in components {
            let next = openat(current.fd, component, openFlags)
            guard next >= 0 else { throw PathGuardError(errno: errno) }
            current = DirectoryHandle(next)
        }
        return current
    }
}
