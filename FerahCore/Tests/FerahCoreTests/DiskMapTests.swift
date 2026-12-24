import Foundation
import Testing
@testable import FerahCore

@Suite("Disk halkası")
struct DiskMapTests {
    let disk = DiskSpace(total: 1000, free: 200)

    func map(selected: [CacheKind: Int64] = [:], infos: [InfoKind: Int64] = [.docker: 100]) -> DiskMap {
        DiskMap(disk: disk, cleanable: [.npm: 50, .xcodeBuilds: 150], selected: selected, infos: infos)
    }

    @Test("Dilimler dolu alanı boşluksuz kaplar")
    func coversUsedSpace() {
        for map in [map(), map(selected: [.xcodeBuilds: 150]), map(selected: [.xcodeBuilds: 60, .npm: 50])] {
            var position = 0.0
            for slice in map.slices {
                #expect(abs(slice.start - position) < 1e-9)
                position += slice.length
            }
            #expect(abs(position - 0.8) < 1e-9)
            #expect(map.restBytes == 500)
        }
    }

    @Test("Seçim, temizlenebilir alanı değiştirmeden onun içinden ayrılır")
    func selectionMovesInsideCleanable() {
        let before = map(), after = map(selected: [.xcodeBuilds: 60])
        #expect(before.range(of: .cleanable) == after.range(of: .cleanable))
        #expect(abs(after.range(of: .selected).upperBound - 0.8) < 1e-9)
        #expect(abs(after.range(of: .selected).lowerBound - 0.74) < 1e-9)
        #expect(before.range(of: .total) == 0...1)
        // Boş alana en yakın yerde seçilenler durur; kimlikler değişmez ki geçiş akıcı olsun.
        #expect(before.slices.map(\.id) == after.slices.map(\.id))
    }

    @Test("Ölçülen parçalar toplamı aşarsa halka taşmaz")
    func neverOverflows() {
        let crowded = map(infos: [.docker: 900, .simulators: 900])
        #expect(crowded.restBytes == 0)
        #expect(crowded.slices.allSatisfy { $0.start + $0.length <= 0.8 + 1e-9 })
        let absurd = DiskMap(disk: disk, cleanable: [.npm: 5000], selected: [.npm: 9000], infos: [:])
        #expect(absurd.slices.allSatisfy { $0.length >= 0 && $0.start + $0.length <= 1 + 1e-9 })
        let empty = DiskMap(disk: DiskSpace(total: 0, free: 0), cleanable: [:], selected: [:], infos: [:])
        #expect(empty.slices.allSatisfy { $0.length == 0 })
    }

    @Test("Ayrılmamış bölüm tek yay olarak çizilir, açılınca dilimlerine ayrılır")
    func splitsOnlyFocusedGroup() {
        let map = map(selected: [.npm: 50, .xcodeBuilds: 40])
        let whole = map.arcs(splitting: nil).filter { $0.isVisible && $0.length > 0 }
        #expect(whole.count == 3)
        for (arc, next) in zip(whole, whole.dropFirst()) { #expect(abs(arc.start + arc.length - next.start) < 1e-9) }
        #expect(abs((whole.last.map { $0.start + $0.length } ?? 0) - 0.8) < 1e-9)
        #expect(map.arcs(splitting: .cleanable).filter { $0.isVisible && $0.length > 0 }.count == 1 + 1 + 2)
        #expect(map.arcs(splitting: .other).filter { $0.isVisible && $0.length > 0 }.count == 2 + 1 + 1)
    }

    @Test("Halkadaki noktadan dilim bulunur, boş alan boştur")
    func findsSlices() {
        let map = map(selected: [.npm: 50])
        #expect(map.slice(at: 0.05)?.item == .info(.docker))
        #expect(map.slice(at: 0.4)?.item == .rest)
        #expect(map.slice(at: 0.62)?.id == .init(group: .cleanable, item: .cache(.xcodeBuilds)))
        #expect(map.slice(at: 0.77)?.id == .init(group: .selected, item: .cache(.npm)))
        #expect(map.slice(at: 0.9) == nil)
    }

    @Test("Yakınlaşınca bölüm halkanın tamamını kaplar ve tıklama doğru yere denk gelir")
    func lensMapsBothWays() {
        let map = map(selected: [.npm: 50])
        for group in [DiskMap.Group.other, .cleanable, .selected] {
            let range = map.range(of: group), lens = RingLens(on: range)
            #expect(abs(lens.place(range.lowerBound)) < 1e-9)
            #expect(abs(lens.place(range.upperBound) - 1) < 1e-9)
            for place in stride(from: 0.05, to: 1, by: 0.1) { #expect(abs(lens.place(lens.position(at: place)) - place) < 1e-9) }
            // Yolun her yerinde bölüm görünür kalır ve hep aynı yöne büyür.
            var last = 0.0
            for step in stride(from: 0.0, through: 1, by: 0.05) {
                let midway = RingLens(zoom: lens.zoom * step, pull: lens.pull * step)
                let seen = midway.place(range.upperBound) - midway.place(range.lowerBound)
                #expect(seen > last)
                last = seen
            }
        }
        #expect(RingLens(on: 0.4...0.4) == RingLens())
        #expect(RingLens(on: 0...1) == RingLens())
    }
}
