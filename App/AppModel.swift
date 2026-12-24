import FerahCore
import Foundation
import Observation

@Observable
final class AppModel {
    enum Screen: Equatable {
        case list
        case confirm
        case cleaning(done: Int, total: Int, name: String)
        case measuring
        case result(CleanupResult)
        case settings
        case history
    }

    /// Listede kaydırılabilecek yerler.
    enum ListPlace: Hashable {
        case cache(CacheKind)
        case infos
    }
    struct Spotlight: Equatable {
        let place: ListPlace
        /// Aynı yere yeniden basılınca da kaydırılsın diye değişir.
        let request: Int
    }

    private(set) var screen = Screen.list
    private(set) var spotlight: Spotlight?
    private(set) var disk: DiskSpace?
    private(set) var rows: [CacheKind: CacheRow] = [:]
    private(set) var infos: [InfoKind: InfoRow] = [:]
    private(set) var order = CacheKind.allCases
    private(set) var openTools: [CacheKind: [Blocker]] = [:]
    private(set) var isMeasuringCaches = false
    private(set) var isMeasuringInfos = false
    private(set) var lastScan: Date?
    /// `nil`: boyutlar ve açık uygulamalar henüz denetleniyor.
    private(set) var confirmItems: [ReviewedPart]?
    private(set) var selection = Selection()
    private var cleaning: [CacheKind: Int64] = [:]
    /// Parçaları açık gösterilen türler; panel kapanıp açılınca korunur.
    var expanded: Set<CacheKind> = []
    private(set) var history: [CleanupRecord]
    /// Geçmişten düşen eski kayıtlar da bu toplamda kalır.
    private(set) var totalCleaned: Int64
    /// Yer açılan her temizlikte artar; ekrandaki kutlama bununla başlar.
    private(set) var celebrations = 0
    var showsMenuBarIcon: Bool {
        didSet { defaults.set(showsMenuBarIcon, forKey: Key.menuBar) }
    }

    let alerts: AlertCenter
    let login = LoginItem()

    @ObservationIgnored var onCleaningFinished: (() -> Void)?
    @ObservationIgnored var openDashboard: () -> Void = {}
    @ObservationIgnored private let defaults: UserDefaults
    private enum Key {
        static let menuBar = "menuCubuguSimgesi"
        static let history = "temizlikGecmisi"
        static let total = "toplamTemizlenen"
    }
    @ObservationIgnored private let home: HomeDirectory?
    @ObservationIgnored private let engine: CleanupEngine?
    @ObservationIgnored private var lastBackgroundScan: Date?
    @ObservationIgnored private var confirmRequest = 0

    init(home: HomeDirectory?, defaults: UserDefaults = .standard) {
        self.home = home
        self.defaults = defaults
        alerts = AlertCenter(defaults: defaults)
        showsMenuBarIcon = defaults.object(forKey: Key.menuBar) as? Bool ?? true
        let history = CleanupHistory.decode(defaults.data(forKey: Key.history))
        self.history = history
        totalCleaned = (defaults.object(forKey: Key.total) as? NSNumber)?.int64Value ?? history.reduce(0) { $0 + $1.bytes }
        engine = home.map { CleanupEngine(home: $0) }
        refreshDisk()
    }

    // MARK: Türetilen değerler

    var visibleRows: [CacheKind] { order.filter { rows[$0]?.state != .empty } }
    var emptyKinds: [CacheKind] { order.filter { rows[$0]?.state == .empty } }
    var cleanable: Int64 { rows.values.reduce(0) { $0 + $1.size.bytes } }
    /// İçi hiç veya tam okunamadığı için toplama girmeyenler; toplam bunlar yokmuş gibi gösterilmez.
    var unreadableKinds: [CacheKind] {
        order.filter { kind in
            rows[kind].map { [.noAccess, .failed].contains($0.state) || $0.size.unreadable > 0 } ?? false
        }
    }
    var cleanableSize: FolderSize { FolderSize(bytes: cleanable, unreadable: unreadableKinds.count) }
    var hasScanned: Bool { rows.count == CacheKind.allCases.count }
    var isLow: Bool {
        disk.map { $0.free < Int64(alerts.settings.freeBelowGB) * SizeText.gigabyte } ?? false
    }
    var isCleaning: Bool {
        switch screen {
        case .cleaning, .measuring: true
        default: false
        }
    }
    var selectedParts: [CachePart] {
        visibleRows.flatMap { rows[$0]?.parts ?? [] }.filter { $0.isSelectable && selection.contains($0) }
    }
    /// Halkada vurgulanan pay: onayda ve silerken yalnızca gerçekten silinecek olanlar.
    var highlighted: [CacheKind: Int64] {
        switch screen {
        case .confirm: Self.bytes(of: confirmItems?.filter(\.canClean).map(\.part) ?? selectedParts)
        case .cleaning, .measuring: cleaning
        case .result: [:]
        case .list, .settings, .history: Self.bytes(of: selectedParts)
        }
    }
    var highlightedBytes: Int64 { highlighted.values.reduce(0, +) }
    private static func bytes(of parts: [CachePart]) -> [CacheKind: Int64] {
        Dictionary(parts.compactMap { part in part.targets.first.map { ($0.kind, part.size.bytes) } }, uniquingKeysWith: +)
    }
    var suggestion: Suggestion { Suggestion(rows: order.compactMap { rows[$0] }) }
    var isSuggestionSelected: Bool { suggestion.parts.allSatisfy { selection.contains($0) } }
    var selectedBytes: Int64 { selectedParts.reduce(0) { $0 + $1.size.bytes } }

    // MARK: Tarama

    /// Pano veya panel öne geldiğinde; son tarama tazeyse yalnızca boş alan ve açık uygulamalar yenilenir.
    func panelOpened() async {
        refreshDisk()
        await alerts.refreshPermission()
        if let lastScan, Date.now.timeIntervalSince(lastScan) < 5 * 60 {
            await refreshOpenTools()
        } else {
            // Uzun süre sonra temiz başlanır; eski seçim kendiliğinden geri gelmez.
            if !isCleaning, let lastScan, Date.now.timeIntervalSince(lastScan) > 30 * 60 {
                screen = .list
                selection = Selection()
            }
            await scanAll()
        }
    }

    func scanAll() async {
        async let caches: Void = scanCaches(priority: .userInitiated)
        async let infos: Void = scanInfos()
        _ = await (caches, infos)
    }

    private func scanCaches(priority: DispatchQoS.QoSClass) async {
        // Onay ekranı açıkken seçim ve ölçüm değişmez: silinecek olan, ekranda görünendir.
        guard let home, !isMeasuringCaches, !isCleaning, screen != .confirm else { return }
        isMeasuringCaches = true
        refreshDisk()
        let scanner = Scanner(home: home)
        await withTaskGroup(of: CacheRow.self) { group in
            for kind in CacheKind.allCases {
                group.addTask { await Background.run(priority) { scanner.scan(kind) } }
            }
            for await row in group { rows[row.kind] = row }
        }
        // Satırlar ölçülürken yer değiştirmesin diye sıralama en sonda bir kez yapılır.
        order = CacheKind.allCases.sorted { (rows[$0]?.size.bytes ?? 0) > (rows[$1]?.size.bytes ?? 0) }
        selection.refresh(rows.values)
        lastScan = .now
        isMeasuringCaches = false
        await refreshOpenTools()
    }

    private func scanInfos() async {
        guard let home, !isMeasuringInfos else { return }
        isMeasuringInfos = true
        let scanner = Scanner(home: home)
        await withTaskGroup(of: InfoRow.self) { group in
            for kind in InfoKind.allCases {
                group.addTask { await Background.run(.utility) { scanner.scan(kind) } }
            }
            for await row in group { infos[row.kind] = row }
        }
        isMeasuringInfos = false
    }

    private func refreshDisk() {
        disk = home.flatMap { DiskSpace.current(at: $0.path) }
    }

    private func refreshOpenTools() async {
        guard let engine else { return }
        let targets = rows.mapValues { $0.parts.flatMap(\.targets) }
        openTools = await Background.run(.userInitiated) {
            targets.compactMapValues { targets in
                targets.first.flatMap { try? engine.blockers(for: $0.kind, targets: targets) }
            }
        }
    }

    // MARK: Seçim ve temizlik

    func isSelected(_ part: CachePart) -> Bool { selection.contains(part) }

    func setSelected(_ part: CachePart, _ isOn: Bool) { selection.set(part, isOn) }

    /// Önerilenleri işaretler ve neyi işaretlediği görülsün diye listede açar. Silmek için yine onay gerekir.
    func selectSuggestion() {
        selection.add(suggestion)
        expanded.formUnion(suggestion.parts.compactMap { $0.targets.first?.kind })
    }

    func askForConfirmation() async {
        guard let engine, !selection.isEmpty, !isCleaning else { return }
        confirmItems = nil
        screen = .confirm
        confirmRequest += 1
        let request = confirmRequest
        let chosen = selectedParts
        let items = await Background.run(.userInitiated) { engine.review(chosen) }
        // Vazgeçilip başka seçimle dönüldüyse eski denetimin yanıtı atılır.
        if screen == .confirm, request == confirmRequest { confirmItems = selection.reconcile(items) }
    }

    /// Bekleyen araçlar kapatıldıktan sonra. Hazır olanlar yeniden ölçülmez.
    func recheckConfirmation() async {
        guard let engine, screen == .confirm, let shown = confirmItems else { return }
        confirmItems = nil
        confirmRequest += 1
        let request = confirmRequest
        let items = await Background.run(.userInitiated) { engine.recheck(shown) }
        if screen == .confirm, request == confirmRequest { confirmItems = selection.reconcile(items) }
    }

    /// Yalnızca onay ekranındaki "Temizle" düğmesi, ekranda gösterdiği listeyle çağırır.
    func cleanConfirmed(_ shown: [ReviewedPart]) async {
        guard let engine, screen == .confirm, shown == confirmItems else { return }
        let parts = shown.filter(\.canClean).map(\.part)
        guard !parts.isEmpty else { return }
        cleaning = Self.bytes(of: parts)
        confirmItems = nil
        screen = .cleaning(done: 0, total: parts.count, name: parts[0].title)
        let result = await engine.clean(parts) { [weak self] index in
            await self?.showProgress(index, of: parts)
        }
        for part in parts { selection.set(part, false) }
        refreshDisk()
        remember(result)
        if result.hasGained, result.hasRemoved { celebrations += 1 }
        screen = .result(result)
        onCleaningFinished?()
        await scanCaches(priority: .userInitiated)
    }

    private func showProgress(_ index: Int, of parts: [CachePart]) {
        screen = index < parts.count
            ? .cleaning(done: index, total: parts.count, name: parts[index].title) : .measuring
    }

    private func remember(_ result: CleanupResult) {
        guard let record = CleanupRecord(result) else { return }
        history = CleanupHistory.adding(record, to: history)
        totalCleaned += record.bytes
        defaults.set(NSNumber(value: totalCleaned), forKey: Key.total)
        if let data = try? JSONEncoder().encode(history) { defaults.set(data, forKey: Key.history) }
    }

    /// Kullanıcı silmeden önce klasöre kendi gözüyle bakabilsin.
    func folderURL(_ kind: CacheKind) -> URL? {
        home.map { URL(filePath: $0.path(appending: kind.definition.path)) }
    }

    func folderURLs(_ part: CachePart) -> [URL] {
        home.map { home in part.targets.map { URL(filePath: home.path(appending: $0.components)) } } ?? []
    }

    /// Soldaki halkadan seçileni listede açar, oraya kaydırır ve kısa süre vurgular.
    func reveal(_ place: ListPlace) {
        guard !isCleaning else { return }
        if case .cache(let kind) = place { expanded.insert(kind) }
        screen = .list
        spotlight = Spotlight(place: place, request: (spotlight?.request ?? 0) + 1)
    }

    func endSpotlight() { spotlight = nil }

    func showHistory() { if !isCleaning { screen = .history } }
    func showSettings() { if !isCleaning { screen = .settings } }
    func showList() { if !isCleaning { screen = .list } }

    // MARK: Arka plan

    func start() {
        Task {
            await alerts.requestPermissionIfNeeded()
            while !Task.isCancelled {
                refreshDisk()
                await alertIfNeeded()
                try? await Task.sleep(for: .seconds(5 * 60), tolerance: .seconds(60))
            }
        }
    }

    private func alertIfNeeded() async {
        guard let disk, alerts.isWorthScanning(free: disk.free) else { return }
        if let last = lastBackgroundScan, Date.now.timeIntervalSince(last) < 6 * 60 * 60 { return }
        lastBackgroundScan = .now
        await scanCaches(priority: .utility)
        await alerts.alertIfNeeded(free: disk.free, cleanable: cleanable, suggested: suggestion.bytes)
    }
}

/// Dosya sistemi işleri arayüzü ve Swift'in ortak iş parçacıklarını bekletmesin diye ayrı kuyrukta yapılır.
nonisolated enum Background {
    static func run<T: Sendable>(_ priority: DispatchQoS.QoSClass, _ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: priority).async { continuation.resume(returning: work()) }
        }
    }
}
