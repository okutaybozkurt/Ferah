import Darwin
import Foundation

public struct DiskSpace: Sendable, Equatable {
    public let total: Int64
    public let free: Int64

    public init(total: Int64, free: Int64) {
        self.total = total
        self.free = free
    }

    public var usedFraction: Double {
        total > 0 ? min(1, max(0, Double(total - free) / Double(total))) : 0
    }

    /// `df` ile aynı kaynak: şu an gerçekten yazılabilir alan.
    public static func current(at path: String = NSHomeDirectory()) -> DiskSpace? {
        var info = statfs()
        guard statfs(path, &info) == 0 else { return nil }
        let block = Int64(info.f_bsize)
        return DiskSpace(total: Int64(info.f_blocks) * block, free: Int64(info.f_bavail) * block)
    }

    /// macOS silinen alanı birkaç saniye gecikmeyle geri verir. Değer durulana kadar bekler.
    static func settled(at path: String, timeout: Duration = .seconds(10)) async -> DiskSpace? {
        let clock = ContinuousClock()
        let start = clock.now
        var last = current(at: path)
        var stableReadings = 0
        while clock.now - start < timeout, stableReadings < 4 {
            try? await Task.sleep(for: .milliseconds(500))
            let next = current(at: path)
            let change = abs((next?.free ?? 0) - (last?.free ?? 0))
            stableReadings = change < 20 << 20 ? stableReadings + 1 : 0
            last = next
        }
        return last
    }
}
