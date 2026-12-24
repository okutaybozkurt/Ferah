import Darwin
import Foundation

public enum DeletionError: Error, Equatable, Sendable {
    /// Geliştirme derlemesi geçici klasör dışında silme yapmaz.
    case developmentBuild
    case path(PathGuardError)
    /// Açılan klasörün gerçek yolu izin listesindeki hedefle aynı değil.
    case notAllowed
    case notOwned
    /// Aynı yolda artık taramadaki klasör değil, başka bir klasör var.
    case changed
}

public struct DeletionReport: Sendable, Equatable {
    public var removed = 0
    /// Gerçekten silinen dosyaların diskte kapladığı alan.
    public var removedBytes: Int64 = 0
    public var failures = 0
    public var firstFailure: String?

    mutating func fail(_ name: String, _ reason: String) {
        failures += 1
        if firstFailure == nil { firstFailure = "\(name): \(reason)" }
    }

    mutating func fail(_ name: String, errno code: Int32) {
        let isDenied = code == EACCES || code == EPERM
        fail(name, isDenied ? String(localized: "permission denied") : String(cString: strerror(code)))
    }

    /// Yarıda kesilmenin nedeni, tek tek dosya hatalarından önemlidir.
    mutating func stop(_ reason: String) {
        failures += 1
        firstFailure = reason
    }
}

/// Uygulamadaki tek silme kodu. Yol metni değil `DeletionTarget` alır, yani izin
/// listesinde olmayan bir yer bu türe verilemez. Silme kalıcıdır.
public struct SafeDeleter: Sendable {
    let home: HomeDirectory
    /// Silme sürerken aralıklarla sorulur; neden dönerse kalan dosyalara dokunulmadan durulur.
    var interruption: (@Sendable () -> String?)?
    var checkInterval = Self.defaultCheckInterval
    /// Her denetim yaklaşık 25 ms sürer; daha sık sormak silmeyi belirgin yavaşlatır.
    static let defaultCheckInterval = Duration.milliseconds(250)
    /// Testlerin silme sırasında araya girebilmesi için; uygulamada boştur.
    var willRemove: (@Sendable (String) -> Void)?
    var didEmpty: (@Sendable (String) -> Void)?

    public init(home: HomeDirectory) {
        self.home = home
    }

    /// Tek bir silme işinin durumu.
    private struct Run {
        var report = DeletionReport()
        let device: dev_t
        let approved: Measurement
        /// Birkaç adı olan dosyanın bir adı silinince değişiklik tarihi yenilenir. Bunu biz yaptık, araç değil.
        var relinked = Set<ino_t>()
        var nextCheck: ContinuousClock.Instant
        var isStopped = false
    }

    public func delete(_ scanned: ScannedFolder) throws(DeletionError) -> DeletionReport {
        let target = scanned.target
        #if DEBUG
        guard home.isTemporary else { throw .developmentBuild }
        #endif

        _ = Self.raisedFileLimit
        let parent: DirectoryHandle
        let folder: DirectoryHandle
        do {
            parent = try PathGuard.open(target.components.dropLast(), in: home)
            // Hedef, üst klasörün tanıtıcısından açılır; ikisi ayrı yollardan gelmiş olamaz.
            folder = try PathGuard.open(target.components.suffix(1), from: parent)
        } catch {
            throw .path(error)
        }

        // Son denetim: çekirdeğe "bu gerçekte neresi?" diye sorulur ve yanıt izin listesinde aranır.
        guard scanned.isRecognized, target.isRecognized(folder), let real = folder.realPath(), DeletionTarget(absolutePath: real, home: home) == target else {
            throw .notAllowed
        }
        guard let info = folder.status(), let homeInfo = homeStatus(),
              info.st_uid == getuid(), info.st_dev == homeInfo.st_dev else {
            throw .notOwned
        }
        guard FolderIdentity(info) == scanned.identity else { throw .changed }

        let name = target.components.last ?? ""
        let removesFolder = target.folder != nil
        var run = Run(device: info.st_dev, approved: scanned.measurement, nextCheck: .now + checkInterval)
        empty(folder, at: real, unlocks: removesFolder, covers: target.covers, run: &run)
        // Klasör gerçekten boşalmadan "silindi" denmez.
        guard run.report.failures == 0 else { return run.report }
        guard removesFolder else {
            if (try? DirectoryListing.entries(of: folder.fd))?.contains(where: target.covers) != false {
                run.report.fail(name, String(localized: "new files appeared during deletion"))
            }
            return run.report
        }
        guard isInPlace(folder, at: real), parent.identity(of: name) == scanned.identity else {
            run.report.fail(name, String(localized: "the folder was moved during deletion"))
            return run.report
        }
        // Üst klasör seçilmedi; izinleri değiştirilmez.
        remove(name, from: parent, at: nil, isFolder: true, run: &run)
        return run.report
    }

    /// Her iç içe klasör bir dosya tanıtıcısı tutar; menü uygulamalarının varsayılan sınırı (256) derin ağaçlara yetmez.
    private static let raisedFileLimit: Void = {
        var limit = rlimit()
        guard getrlimit(RLIMIT_NOFILE, &limit) == 0, limit.rlim_cur < 4096 else { return }
        limit.rlim_cur = min(4096, limit.rlim_max)
        setrlimit(RLIMIT_NOFILE, &limit)
    }()

    private func homeStatus() -> stat? {
        try? PathGuard.open([], in: home).status()
    }

    /// Açık tanıtıcı, klasör taşınsa da onu izler. Klasör izin verilen yerinden ayrıldıysa silme durmalıdır.
    ///
    /// Bu soru ile silme çağrısı arasında mikrosaniyelik bir aralık kalır; macOS ikisini tek işlemde sunmuyor.
    /// Aralığa denk gelmek için taranmış klasörün tam o anda başka yere taşınması gerekir.
    private func isInPlace(_ folder: DirectoryHandle, at path: String) -> Bool {
        folder.realPath() == path
    }

    private func isInterrupted(_ run: inout Run) -> Bool {
        if run.isStopped { return true }
        guard let interruption, ContinuousClock.now >= run.nextCheck else { return false }
        if let reason = interruption() {
            run.report.stop(reason)
            run.isStopped = true
        }
        run.nextCheck = .now + checkInterval
        return run.isStopped
    }

    /// `unlocks`: salt okunur klasöre silebilmek için yazma izni verilebilir mi? Yalnızca kendisi de silinecekse.
    /// `covers`: bu klasörün içindeki hangi adlar silinebilir?
    private func empty(
        _ folder: DirectoryHandle, at path: String, unlocks: Bool, covers: (String) -> Bool = { _ in true }, run: inout Run
    ) {
        let fd = folder.fd
        let folderName = (path as NSString).lastPathComponent
        // Klasörün içine bağlanmış başka bir disk varsa ona girilmez.
        guard let info = folder.status(), info.st_dev == run.device else {
            run.report.fail(folderName, errno: EXDEV)
            return
        }
        // Kullanıcı onay ekranındaki ölçümü onayladı; sonradan taşınan veya o sırada okunamayan klasör ona dahil değil.
        guard run.approved.folders.contains(info.st_ino) else {
            run.report.fail(folderName, String(localized: "wasn't there when you confirmed"))
            return
        }
        guard let names = try? DirectoryListing.entries(of: fd) else {
            run.report.fail(path, String(localized: "the folder couldn't be read"))
            return
        }
        for name in names where covers(name) {
            if isInterrupted(&run) { return }
            willRemove?(name)
            guard isInPlace(folder, at: path) else {
                run.report.fail(path, String(localized: "the folder was moved during deletion"))
                return
            }
            var info = stat()
            guard fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else {
                if errno != ENOENT { run.report.fail(name, errno: errno) }
                continue
            }
            guard info.st_mode & S_IFMT == S_IFDIR else {
                // Sonradan gelen veya değişen dosya da onaylanan ölçüme dahil değil.
                // .DS_Store'u Finder klasöre bakınca kendisi yazar, içinde veri yoktur.
                guard info.changedAt <= run.approved.startedAt || run.relinked.contains(info.st_ino) || name == ".DS_Store" else {
                    run.report.fail(name, String(localized: "added or changed after you confirmed"))
                    continue
                }
                if info.st_nlink > 1 { run.relinked.insert(info.st_ino) }
                // Sembolik bağlantı da buraya düşer: bağlantının kendisi silinir, gösterdiği yer değil.
                if remove(name, from: folder, at: unlocks ? path : nil, isFolder: false, run: &run), info.st_nlink == 1 {
                    run.report.removedBytes += Int64(info.st_blocks) * 512
                }
                continue
            }
            // Okunamayan klasörün boyutu da gösterilememiştir; izin değiştirip silmek yerine bildirilir.
            let childFD = openat(fd, name, PathGuard.openFlags)
            guard childFD >= 0 else {
                if errno != ENOENT { run.report.fail(name, errno: errno) }
                continue
            }
            let child = DirectoryHandle(childFD)
            let failuresBefore = run.report.failures
            let childPath = path + "/" + name
            empty(child, at: childPath, unlocks: true, run: &run)
            didEmpty?(childPath)
            if run.report.failures == failuresBefore {
                // Alt ağaç silinirken geçen sürede üst klasörlerden biri taşınmış olabilir.
                guard isInPlace(child, at: childPath) else {
                    run.report.fail(childPath, String(localized: "the folder was moved during deletion"))
                    return
                }
                remove(name, from: folder, at: unlocks ? path : nil, isFolder: true, run: &run)
            }
        }
    }

    /// `path` verilirse, klasör hâlâ oradaysa salt okunur olduğunda yazma izni verip bir kez daha dener.
    @discardableResult
    private func remove(
        _ name: String, from folder: DirectoryHandle, at path: String?, isFolder: Bool, run: inout Run
    ) -> Bool {
        let flags = isFolder ? AT_REMOVEDIR : 0
        var code = unlinkat(folder.fd, name, flags) == 0 ? 0 : errno
        // Paket araçları bazı klasörleri salt okunur bırakır.
        if code == EACCES, let path, isInPlace(folder, at: path), fchmod(folder.fd, 0o700) == 0, isInPlace(folder, at: path) {
            code = unlinkat(folder.fd, name, flags) == 0 ? 0 : errno
        }
        switch code {
        case 0:
            run.report.removed += 1
            return true
        case ENOENT:
            return false
        case ENOTEMPTY, EEXIST:
            run.report.fail(name, String(localized: "new files appeared during deletion"))
        default:
            run.report.fail(name, errno: code)
        }
        return false
    }
}
