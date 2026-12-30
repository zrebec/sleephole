import Foundation
import Testing
@testable import SleepCore

// Build 18, step 18b: the 20 new town buildings on the app side.

private let newIds: Set<String> = Set(["stadium-a", "stadium-b", "sports-hall-a", "sports-hall-b", "pool-outdoor",
    "pool-indoor", "station-a", "station-b", "cinema-a", "cinema-b", "post-office-a", "post-office-b", "hotel-a",
    "hotel-b", "church-a", "church-b", "observatory"].map { "l3-" + $0 }
    + ["l4-amusement-park", "l4-castle-a", "l4-castle-b"])

private func result(_ i: Int, _ id: String) -> NightResult {
    NightResult(key: NightKey("2026-10-01")!.adding(days: i, calendar: bratislava), outcome: .complete, buildingId: id)
}

@Suite struct TownBuildings18Tests {
    @Test(arguments: 1...20)
    func newBuildingsComeFirst(seed: Int) throws {
        let catalog = try loadRealCatalog()
        #expect(newIds.count == 20 && newIds.allSatisfy { catalog[$0] != nil })
        var history = (1...4).flatMap { catalog.buildable(level: $0) }.map(\.id).filter { !newIds.contains($0) }.sorted()
        var missing = newIds
        var rng = SeededGenerator(seed: UInt64(seed))
        for _ in 0..<600 where !missing.isEmpty {
            let e = BuildingPicker.pick(maxLevel: 4, catalog: catalog, history: history, rng: &rng)
            if missing.contains(where: { catalog[$0]!.level == e.level }) {
                #expect(missing.contains(e.id), "\(e.id) drawn while level \(e.level) still has new buildings")
            }
            missing.remove(e.id)
            history.append(e.id)
        }
        #expect(missing.isEmpty)
    }

    @Test func bigNewBuildingsLeaveTheOldTownAlone() throws {
        let catalog = try loadRealCatalog()
        let old = Catalog(entries: catalog.entries.filter { !newIds.contains($0.id) })
        var rng = SeededGenerator(seed: 18)
        var history: [String] = []
        for _ in 0..<150 {
            history.append(BuildingPicker.pick(maxLevel: 4, catalog: old, history: history, rng: &rng).id)
        }
        let before = TownBuilder.build(results: history.enumerated().map { result($0, $1) }, catalog: catalog)
        let added = ["l4-castle-a", "l3-station-a", "l3-stadium-b", "l3-stadium-a"]
        let after = TownBuilder.build(results: (history + added).enumerated().map { result($0, $1) }, catalog: catalog)
        let n = before.layout.placements.count
        #expect(Array(after.layout.placements.prefix(n)) == before.layout.placements)
        #expect(after.layout.placements.count == n + 4)
        #expect(after.layout.placements.suffix(4).map { [$0.size, $0.rows] } == [[4, 4], [2, 4], [2, 4], [4, 4]])
        var seen = Set<Cell>()
        for p in after.layout.placements {
            for c in p.cells {
                #expect(seen.insert(c).inserted, "overlap at \(c)")
                #expect(!TownLayout.isRoad(c), "road at \(c)")
            }
            #expect(Set(p.cells.map { TownLayout.block($0) }).count == 1, "straddles a block")
        }
    }

    @Test func nobodyLivesInThem() {
        for id in newIds { #expect(Population.residents(buildingId: id, nightKey: NightKey("2027-01-02")!) == 0, "\(id)") }
    }

    @Test func onlyARealSkyscraperUnlocksFirstSkyscraper() throws {
        let catalog = try loadRealCatalog()
        func unlocked(_ id: String) -> Bool {
            Achievements.unlocked(results: [result(0, id)], catalog: catalog, calendar: bratislava)
                .contains { $0.achievement == .firstSkyscraper }
        }
        #expect(!unlocked("l4-castle-a") && !unlocked("l4-amusement-park"))
        #expect(unlocked("l4-sky-a-0") && unlocked("l4-tower-m"))
    }

    @Test func redrawNeverOffersTheOtherVersion() throws {
        let catalog = try loadRealCatalog()
        func excluded(_ id: String) -> Set<String> { Reroll.excluded(tried: [id], catalog: catalog) }
        #expect(excluded("l3-hotel-a") == ["l3-hotel-a", "l3-hotel-b"])
        #expect(excluded("l4-castle-a") == ["l4-castle-a", "l4-castle-b"])
        #expect(excluded("l3-stadium-a") == ["l3-stadium-a", "l3-stadium-b"])
        #expect(excluded("l4-sky-a-0") == ["l4-sky-a-0"])
        #expect(excluded("l1-house-a-0") == ["l1-house-a-0"])
        #expect(excluded("l3-pool-indoor") == ["l3-pool-indoor"])
    }
}
