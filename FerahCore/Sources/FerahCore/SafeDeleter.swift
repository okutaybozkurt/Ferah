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
        /// Silebilmek için yazma izni verdiğimiz klasörlerin eski izni; klasör kalırsa geri konur.
        var unlocked: [ino_t: mode_t] = [:]
        /// Birkaç adı olan dosyanın bir adını silmek değişiklik anını yeniler. Bizim yol açtığımız yeni an burada durur;
        /// dosya ondan sonra bir daha değişirse yine onaylanmamış sayılır.
        var relinked: [ino_t: Int64] = [:]
        var nextCheck: ContinuousClock.Instant
        var isStopped = false
    }

    /// İç içe klasörler özyinelemeyle silinir ve arka plan kuyruklarının yığını (512 KB) derin ağaçlarda taşar.
    /// Yol en çok 1024 karakter, yani en çok yaklaşık 500 kat olabilir; ayrı iş parçacığının 32 MB'ı hepsine rahat yeter.
    public func delete(_ scanned: ScannedFolder) throws(DeletionError) -> DeletionReport {
        let outcome = Outcome()
        let isDone = DispatchSemaphore(value: 0)
        let thread = Thread {
            do throws(DeletionError) {
                outcome.value = .success(try deleteOnThisThread(scanned))
            } catch {
                outcome.value = .failure(error)
            }
            isDone.signal()
        }
        thread.stackSize = 32 << 20
        thread.qualityOfService = .userInitiated
        thread.start()
        isDone.wait()
        return try outcome.value!.get()
    }

    private func deleteOnThisThread(_ scanned: ScannedFolder) throws(DeletionError) -> DeletionReport {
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
        guard scanned.isRecognized, (try? target.isRecognized(folder)) == true, let real = folder.realPath(), DeletionTarget(absolutePath: real, home: home) == target else {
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
            if (try? DirectoryListing.entries(of: folder.fd))?.contains(where: { name in folder.type(of: name).map { target.covers(name, $0) } ?? false }) != false {
                run.report.fail(name, String(localized: "new files appeared during deletion"))
            }
            return run.report
        }
        guard isInPlace(folder, at: real), parent.identity(of: name) == scanned.identity else {
            relock(folder, run: run)
            run.report.fail(name, String(localized: "the folder was moved during deletion"))
            return run.report
        }
        // Üst klasör seçilmedi; izinleri değiştirilmez.
        if !remove(name, from: parent, at: nil, isFolder: true, run: &run) { relock(folder, run: run) }
        return run.report
    }

    private final class Outcome: @unchecked Sendable {
        var value: Result<DeletionReport, DeletionError>?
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
    /// `covers`: bu klasörün içindekilerden hangileri silinebilir?
    private func empty(
        _ folder: DirectoryHandle, at path: String, unlocks: Bool, covers: (String, EntryType) -> Bool = { _, _ in true },
        parent: ino_t? = nil, run: inout Run
    ) {
        let fd = folder.fd
        let failuresAtStart = run.report.failures
        defer { if run.report.failures > failuresAtStart { relock(folder, run: run) } }
        let folderName = (path as NSString).lastPathComponent
        // Klasörün içine bağlanmış başka bir disk varsa ona girilmez.
        guard let own = folder.status(), own.st_dev == run.device else {
            run.report.fail(folderName, errno: EXDEV)
            return
        }
        // Kullanıcı onay ekranındaki ölçümü onayladı; sonradan gelen, taşınan, adı veya izni değişen
        // ya da o sırada okunamayan klasör ona dahil değil.
        guard let stamp = run.approved.folders[own.st_ino], stamp.mode == own.st_mode,
              parent == nil || stamp.name == folderName && stamp.parent == parent else {
            run.report.fail(folderName, String(localized: "added or changed after you confirmed"))
            return
        }
        guard let names = try? DirectoryListing.entries(of: fd) else {
            run.report.fail(path, String(localized: "the folder couldn't be read"))
            return
        }
        for name in names where covers(name, .unknown) || name == ".DS_Store" {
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
            guard covers(name, info.type) else { continue }
            guard info.type == .folder else {
                // Sonradan gelen veya değişen dosya da onaylanan ölçüme dahil değil.
                // .DS_Store'u Finder klasöre bakınca kendisi yazar, içinde veri yoktur.
                let approved = run.relinked[info.st_ino] ?? run.approved.files[info.st_ino]
                guard approved == info.changedAt || info.type == .file && name == ".DS_Store" else {
                    run.report.fail(name, String(localized: "added or changed after you confirmed"))
                    continue
                }
                // Sembolik bağlantı da buraya düşer: bağlantının kendisi silinir, gösterdiği yer değil.
                removeFile(name, info, isApproved: approved == info.changedAt, from: folder, at: unlocks ? path : nil, run: &run)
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
            empty(child, at: childPath, unlocks: true, parent: own.st_ino, run: &run)
            didEmpty?(childPath)
            if run.report.failures == failuresBefore {
                // Alt ağaç silinirken geçen sürede üst klasörlerden biri taşınmış olabilir.
                guard isInPlace(child, at: childPath) else {
                    relock(child, run: run)
                    run.report.fail(childPath, String(localized: "the folder was moved during deletion"))
                    return
                }
                if !remove(name, from: folder, at: unlocks ? path : nil, isFolder: true, run: &run) { relock(child, run: run) }
            }
        }
    }

    private func removeFile(
        _ name: String, _ info: stat, isApproved: Bool, from folder: DirectoryHandle, at path: String?, run: inout Run
    ) {
        guard info.st_nlink > 1, info.type == .file else {
            if remove(name, from: folder, at: path, isFolder: false, run: &run) {
                run.report.removedBytes += Int64(info.st_blocks) * 512
            }
            return
        }
        // Dosyanın öbür adı da bu önbellekteyse sırası gelince tanınabilsin. Açılamayan dosyanın öbür adı silinmeden kalır.
        let file = DirectoryHandle(openat(folder.fd, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC))
        guard remove(name, from: folder, at: path, isFolder: false, run: &run), let after = file.status(),
              FolderIdentity(after) == FolderIdentity(info), after.st_size == info.st_size,
              after.st_mtimespec.tv_sec == info.st_mtimespec.tv_sec, after.st_mtimespec.tv_nsec == info.st_mtimespec.tv_nsec
        else { return }
        // .DS_Store ayrıcalığıyla silinen dosyanın öbür adı bundan yararlanamaz.
        if isApproved { run.relinked[info.st_ino] = after.changedAt }
        // Son adı da gittiyse yeri şimdi açılmıştır.
        if after.st_nlink == 0 { run.report.removedBytes += Int64(info.st_blocks) * 512 }
    }

    /// Silinemeyip yerinde kalan klasörün iznini eski haline getirir.
    private func relock(_ folder: DirectoryHandle, run: Run) {
        // Bu arada izni başkası değiştirdiyse onun dediği kalır.
        guard let info = folder.status(), let mode = run.unlocked[info.st_ino], info.st_mode & 0o7777 == 0o700 else { return }
        fchmod(folder.fd, mode)
    }

    /// `path` verilirse, klasör hâlâ oradaysa salt okunur olduğunda yazma izni verip bir kez daha dener.
    @discardableResult
    private func remove(
        _ name: String, from folder: DirectoryHandle, at path: String?, isFolder: Bool, run: inout Run
    ) -> Bool {
        let flags = isFolder ? AT_REMOVEDIR : 0
        var code = unlinkat(folder.fd, name, flags) == 0 ? 0 : errno
        // Paket araçları bazı klasörleri salt okunur bırakır.
        // İzin, onaydan sonra veya silme sürerken değiştirildiyse kullanıcının kararıdır; açılmaz.
        if code == EACCES, let path, let info = folder.status(), info.st_mode == run.approved.folders[info.st_ino]?.mode,
           isInPlace(folder, at: path), fchmod(folder.fd, 0o700) == 0 {
            run.unlocked[info.st_ino] = run.unlocked[info.st_ino] ?? info.st_mode & 0o7777
            if isInPlace(folder, at: path) { code = unlinkat(folder.fd, name, flags) == 0 ? 0 : errno }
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
