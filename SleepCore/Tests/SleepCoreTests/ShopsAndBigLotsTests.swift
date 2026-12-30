import Foundation
import Testing
@testable import SleepCore

// Build 14, step 14c2b: non-square / 4×4 footprints, the shops, their ordinals and the audit of the catalog uses.

private func entry(_ id: String, level: Int, fp: [Int], kind: String = "building") -> CatalogEntry {
    let json = """
    {"id":"\(id)","level":\(level),"kind":"\(kind)","nameSK":"x","footprint":\(fp),"file":"L\(level)/\(id).png",
     "size":[100,100],"anchor":[0.5,0.5]}
    """
    return try! JSONDecoder().decode(CatalogEntry.self, from: Data(json.utf8))
}

/// The six shops and the overlays of the id contract, with their footprints.
private func shopCatalog(extra: [CatalogEntry] = []) -> Catalog {
    var e = [
        entry("l1-house-a-0", level: 1, fp: [1, 1]), entry("l1-house-b-0", level: 1, fp: [1, 1]),
        entry("l2-park-small", level: 2, fp: [1, 1]), entry("l3-police", level: 3, fp: [2, 2]),
        entry("l2-retail-park-a", level: 2, fp: [2, 2]), entry("l2-retail-park-b", level: 2, fp: [2, 2]),
        entry("l3-retail-park-long-a", level: 3, fp: [2, 4]), entry("l3-retail-park-long-b", level: 3, fp: [2, 4]),
        entry("l3-shopping-hall", level: 3, fp: [2, 2]), entry("l3-shopping-centre", level: 3, fp: [4, 4]),
        entry("o-ruin-1", level: 0, fp: [1, 1], kind: "overlay"), entry("o-ruin-2", level: 0, fp: [2, 2], kind: "overlay"),
    ]
    e += extra
    return Catalog(entries: e)
}

// MARK: - the FROZEN placement algorithm of HEAD before build 14 (never edit)

private struct FrozenLayout {
    var taken = Set<Cell>()
    static let q: [(Int, Int)] = [(2, 2), (2, 0), (0, 2), (0, 0)]
    static let small: [(Int, Int)] = q.flatMap { q in [(1, 1), (1, 0), (0, 1), (0, 0)].map { (q.0 + $0.0, q.1 + $0.1) } }
    static let big: [(Int, Int)] = q.reversed()
    static func lot(_ b: Cell, _ o: (Int, Int)) -> Cell { Cell(b.col * 5 + 1 + o.0, b.row * 5 + 1 + o.1) }

    mutating func place(size: Int) -> Cell {
        for k in 1...10_000 {
            for block in TownLayout.blocks(ring: k) {
                if size == 1 {
                    if let o = Self.small.first(where: { !taken.contains(Self.lot(block, $0)) }) {
                        let c = Self.lot(block, o); taken.insert(c); return c
                    }
                } else if let o = Self.big.first(where: { o in
                    [(0, 0), (1, 0), (0, 1), (1, 1)].allSatisfy { !taken.contains(Self.lot(block, (o.0 + $0.0, o.1 + $0.1))) }
                }) {
                    let c = Self.lot(block, o)
                    for dc in 0..<size { for dr in 0..<size { taken.insert(c.offset(dc, dr)) } }
                    return c
                }
            }
        }
        fatalError()
    }
}

private func result(_ i: Int, _ id: String?, _ o: Outcome) -> NightResult {
    NightResult(key: NightKey("2026-10-01")!.adding(days: i, calendar: bratislava), outcome: o, buildingId: id)
}

@Suite struct BigLotPlacementTests {
    @Test(arguments: [1, 2, 3, 4, 5, 6])
    func goldenReplayOfOldTownsIsIdentical(seed: Int) throws {
        // The catalog of old towns: no shops and nothing but 1x1 / 2x2 buildings, whatever the live catalog holds.
        let real = try loadRealCatalog()
        let catalog = Catalog(entries: real.entries.filter {
            !Shops.isShop($0.id) && $0.kind != .seasonal && ($0.kind != .building || $0.footprintKey == "1" || $0.footprintKey == "2")
        })
        var rng = SeededGenerator(seed: UInt64(900 + seed))
        var history: [String] = []
        var layout = TownLayout()
        var frozen = FrozenLayout()
        for night in 0..<600 {
            let e = BuildingPicker.pick(maxLevel: Progression.unlockedMaxLevel(builtBefore: night), catalog: catalog,
                                        history: history, rng: &rng)
            history.append(e.id)
            if e.kind == .roadLit { continue }
            let size = max(1, e.footprint.first ?? 1)
            let p = layout.place(e)
            let want = frozen.place(size: size)
            #expect(p.origin == want && p.size == size && p.rows == size, "night \(night) \(e.id)")
        }
        #expect(layout.placements.count > 400)
    }

    @Test func fourByFourTakesTheFirstFullyEmptyBlock() {
        var l = TownLayout()
        let one = entry("a", level: 1, fp: [1, 1]), big = entry("c", level: 3, fp: [4, 4])
        let first = l.place(one)                                   // dirties the first block
        let p = l.place(big)
        let b0 = TownLayout.blocks(ring: 1)[0]
        #expect(first.origin == TownLayout.lot(TownLayout.block(first.origin), (3, 3)))
        #expect(TownLayout.block(first.origin) == b0)
        #expect(TownLayout.block(p.origin) == TownLayout.blocks(ring: 1)[1])
        #expect(p.origin == TownLayout.lot(TownLayout.blocks(ring: 1)[1], (0, 0)))
        #expect(p.cells.count == 16 && p.size == 4 && p.rows == 4)
        // the next one goes to the third block, a house still fills the first block's gaps
        #expect(l.place(big).origin == TownLayout.lot(TownLayout.blocks(ring: 1)[2], (0, 0)))
        #expect(TownLayout.block(l.place(one).origin) == b0)
    }

    @Test func twoByFourTakesTheEastHalfAndFourByTwoTheSouthHalf() {
        var l = TownLayout()
        let long = entry("l", level: 3, fp: [2, 4]), wide = entry("w", level: 3, fp: [4, 2])
        let b = TownLayout.blocks(ring: 1)
        let p = l.place(long)
        #expect(p.origin == TownLayout.lot(b[0], (2, 0)) && p.size == 2 && p.rows == 4)
        #expect(Set(p.cells) == Set((2..<4).flatMap { c in (0..<4).map { r in TownLayout.lot(b[0], (c, r)) } }))
        // the west half of that block is still free for houses and a 2×2
        let hall = l.place(entry("h", level: 3, fp: [2, 2]))
        #expect(TownLayout.block(hall.origin) == b[0])
        // a second long building needs another block; a wide one takes a south half
        #expect(TownLayout.block(l.place(long).origin) != b[0])
        var m = TownLayout()
        let q = m.place(wide)
        #expect(q.origin == TownLayout.lot(b[0], (0, 2)) && q.size == 4 && q.rows == 2)
    }

    @Test func smallBuildingsFillAroundTheBigOnes() {
        var l = TownLayout()
        _ = l.place(entry("c", level: 3, fp: [4, 4]))
        for _ in 0..<40 { _ = l.place(entry("a", level: 1, fp: [1, 1])) }
        #expect(Set(l.occupied).count == l.occupied.count && l.occupied.count == 16 + 40)
    }

    @Test(arguments: [11, 12, 13, 14, 15])
    func mixedHistoriesNeverOverlapNorTouchRoads(seed: Int) {
        let catalog = shopCatalog()
        let pool = catalog.entries.filter { $0.kind == .building }
        var rng = SeededGenerator(seed: UInt64(seed))
        var l = TownLayout()
        var seen = Set<Cell>()
        for _ in 0..<300 {
            let e = pool.randomElement(using: &rng)!
            let p = l.place(e)
            let w = e.footprint[0], d = e.footprint.count > 1 ? e.footprint[1] : w
            #expect(p.size == w && p.rows == d)
            for c in p.cells {
                #expect(seen.insert(c).inserted, "overlap at \(c)")
                #expect(!TownLayout.isRoad(c), "road at \(c)")
            }
            #expect(Set(p.cells.map { TownLayout.block($0) }).count == 1, "straddles a block")
        }
    }

    @Test func unknownFootprintTakesAWholeBlock() {
        var l = TownLayout()
        let p = l.place(entry("odd", level: 3, fp: [3, 3]))
        #expect(p.origin == TownLayout.lot(TownLayout.blocks(ring: 1)[0], (0, 0)) && p.size == 3 && p.rows == 3)
        #expect(!TownLayout.isRoad(Cell(p.cells.last!.col, p.cells.last!.row)))
    }
}

@Suite struct PlacementGeometryTests {
    @Test func cellsCentreDepthAndKeyOfNonSquareFootprints() {
        let a = Placement(catalogId: "x", origin: Cell(8, 1), size: 2, rows: 4)         // 2 along x, 4 along z
        #expect(a.cells.count == 8 && Set(a.cells).contains(Cell(9, 4)) && !Set(a.cells).contains(Cell(10, 1)))
        #expect(a.centre.x == 8.5 && a.centre.z == 2.5)
        #expect(a.depth == 8 + 1 + 1 + 3 && a.footprintKey == "2x4")
        let b = Placement(catalogId: "x", origin: Cell(1, 1), size: 4, rows: 4)
        #expect(b.cells.count == 16 && b.centre.x == 2.5 && b.centre.z == 2.5 && b.depth == 8 && b.footprintKey == "4")
        let c = Placement(catalogId: "x", origin: Cell(1, 3), size: 4, rows: 2)
        #expect(c.cells.count == 8 && c.depth == 4 + 4 && c.footprintKey == "4x2")
        #expect(Placement(catalogId: "x", origin: Cell(1, 1), size: 1).footprintKey == "1")
        #expect(Placement(catalogId: "x", origin: Cell(1, 1), size: 2).rows == 2)      // default: square
    }

    @Test func catalogEntryFootprintKey() {
        #expect(entry("a", level: 1, fp: [1, 1]).footprintKey == "1")
        #expect(entry("a", level: 3, fp: [2, 2]).footprintKey == "2")
        #expect(entry("a", level: 3, fp: [4, 4]).footprintKey == "4")
        #expect(entry("a", level: 3, fp: [2, 4]).footprintKey == "2x4")
        #expect(entry("a", level: 3, fp: [4, 2]).footprintKey == "4x2")
        #expect(entry("a", level: 3, fp: [2]).footprintKey == "2")                       // missing depth = width
    }

    @Test func codableRoundTripAndOldJSONWithoutRows() throws {
        let p = Placement(catalogId: "l3-shopping-centre", origin: Cell(1, 6), size: 4, rows: 4)
        #expect(try JSONDecoder().decode(Placement.self, from: JSONEncoder().encode(p)) == p)
        let q = Placement(catalogId: "l3-retail-park-long-a", origin: Cell(3, 1), size: 2, rows: 4)
        #expect(try JSONDecoder().decode(Placement.self, from: JSONEncoder().encode(q)).rows == 4)
        let old = #"{"catalogId":"l3-police","origin":{"col":1,"row":2},"size":2}"#
        let d = try JSONDecoder().decode(Placement.self, from: Data(old.utf8))
        #expect(d.size == 2 && d.rows == 2 && d.cells.count == 4)
    }

    @Test func overlayIdsUseTheKeyWithFallbackToTwo() {
        let full = shopCatalog(extra: [entry("o-site-4", level: 0, fp: [4, 4], kind: "overlay"),
                                       entry("o-ruin-4", level: 0, fp: [4, 4], kind: "overlay")])
        #expect(full.overlayId("o-ruin", footprintKey: "4") == "o-ruin-4")
        #expect(full.overlayId("o-ruin", footprintKey: "2") == "o-ruin-2")
        #expect(full.overlayId("o-ruin", footprintKey: "1") == "o-ruin-1")
        #expect(full.overlayId("o-ruin", footprintKey: "2x4") == "o-ruin-2")              // an older catalog: the "2" variant
        #expect(full.overlayId("o-scaffold", footprintKey: "4") == "o-scaffold-2")
    }

    @Test func renderUsesTheBigOverlays() throws {
        let ex = ["o-ruin", "o-ruin-flowers", "o-scaffold"].flatMap { b in
            ["4", "2x4"].map { entry("\(b)-\($0)", level: 0, fp: $0 == "4" ? [4, 4] : [2, 4], kind: "overlay") }
        } + [entry("o-ruin-flowers-2", level: 0, fp: [2, 2], kind: "overlay"), entry("o-scaffold-2", level: 0, fp: [2, 2], kind: "overlay")]
        let cat = shopCatalog(extra: ex)
        let town = TownBuilder.build(results: [result(0, "l3-shopping-centre", .ruins), result(1, "l3-retail-park-long-a", .unfinished)],
                                     catalog: cat)
        let m = TownRender.build(town, catalog: cat, today: NightKey("2026-10-02")!, calendar: bratislava)
        let ids = Set(m.sprites.map(\.spriteId))
        #expect(ids.contains("o-ruin-4") && ids.contains("o-scaffold-2x4"))
    }
}

@Suite struct ShopOrdinalTests {
    @Test func shopIdsAreTheSixOfTheContract() {
        #expect(Shops.ids.count == 6 && Set(Shops.ids).count == 6)
        #expect(Shops.isShop("l3-shopping-centre") && !Shops.isShop("l3-police") && !Shops.isShop("o-ruin-2"))
    }

    @Test func ordinalsFollowTheReplayOrder() {
        let cat = shopCatalog()
        let results = [
            result(0, "l1-house-a-0", .complete),
            result(1, "l2-retail-park-a", .complete),        // shop 0
            result(2, "l3-shopping-hall", .missed),          // nothing
            result(3, "l3-shopping-centre", .excused),       // nothing
            result(4, "l3-retail-park-long-b", .ruins),      // shop 1 (ruins count)
            result(5, "l3-shopping-hall", .unfinished),      // shop 2 (unfinished count)
            result(6, "l2-park-small", .complete),
            result(7, "l2-retail-park-b", .complete),        // shop 3
        ]
        let town = TownBuilder.build(results: results.shuffled(), catalog: cat)            // any order in, replay sorted
        #expect(town.buildings.map(\.shopOrdinal) == [nil, 0, 1, 2, nil, 3])
        #expect(Shops.nextOrdinal(in: town) == 4)
        #expect(TownBuilder.build(results: [], catalog: cat).buildings.isEmpty)
        #expect(Shops.nextOrdinal(in: TownSnapshot()) == 0)
    }

    @Test func catNameIndexStartsAtFiveAndWraps() {
        #expect(Shops.catNameIndex(ordinal: 0) == 5)
        #expect(Shops.catNameIndex(ordinal: 6) == 11)
        #expect(Shops.catNameIndex(ordinal: 7) == 0)
        #expect(Shops.catNameIndex(ordinal: 12) == 5)
        #expect(Shops.catNameCount == BuddyLine.catNameCount)
    }

    @Test func ordinalsAreDeterministicAcrossReplays() {
        let cat = shopCatalog()
        let rs = (0..<30).map { result($0, Shops.ids[$0 % 6], .complete) }
        #expect(TownBuilder.build(results: rs, catalog: cat).buildings.map(\.shopOrdinal)
                == TownBuilder.build(results: rs.reversed(), catalog: cat).buildings.map(\.shopOrdinal))
    }
}

// MARK: - audit: adding the shops changes nothing about the past

@Suite struct ShopAuditTests {
    /// Fix: a shop is never residential (the generic code already returned 0; now explicit).
    @Test func nobodyLivesInAShop() {
        for id in Shops.ids { #expect(Population.residents(buildingId: id, nightKey: NightKey("2026-11-01")!) == 0) }
        let town = TownBuilder.build(results: [result(0, "l3-shopping-centre", .complete)], catalog: shopCatalog())
        #expect(Population.total(town) == 0)
    }

    @Test func buddyDoesNotSayMovedInForAShop() {
        let cat = shopCatalog()
        let town = TownBuilder.build(results: [result(0, "l2-retail-park-a", .complete)], catalog: cat)
        let key = NightKey("2026-10-01")!
        let night = BuddyTalkInput.LastNight(key: key, outcome: .complete, buildingId: "l2-retail-park-a",
                                             residents: Population.residents(of: town.buildings[0]))
        #expect(night.residents == 0)
    }

    @Test func achievementsAndCoinsOfOldNightsAreIndependentOfNewEntries() throws {
        // `real` = the catalog before the shops and the big-lot overlays (as in the golden test above, minus the
        // o-site / o-scaffold / o-ruin overlays of the 4 and 2x4 lots) and before the 20 town buildings of build 18,
        // `plus` = the live catalog that holds them
        let build18 = Set(["stadium-a", "stadium-b", "sports-hall-a", "sports-hall-b", "pool-outdoor", "pool-indoor",
                           "station-a", "station-b", "cinema-a", "cinema-b", "post-office-a", "post-office-b", "hotel-a",
                           "hotel-b", "church-a", "church-b", "observatory"].map { "l3-" + $0 }
                          + ["l4-amusement-park", "l4-castle-a", "l4-castle-b"])
        let plus = try loadRealCatalog()
        #expect(build18.count == 20 && build18.allSatisfy { plus[$0] != nil })
        let real = Catalog(entries: plus.entries.filter {
            !build18.contains($0.id) && !Shops.isShop($0.id) && $0.kind != .seasonal && ($0.kind != .building || $0.footprintKey == "1" || $0.footprintKey == "2")
                && !($0.kind == .overlay && ($0.id.hasSuffix("-4") || $0.id.hasSuffix("-2x4")))
        })
        #expect(real.entries.count == 202)
        #expect(plus.entries.count > real.entries.count)
        var rng = SeededGenerator(seed: 5)
        var history: [String] = []
        var rs: [NightResult] = []
        for i in 0..<120 {
            let e = BuildingPicker.pick(maxLevel: Progression.unlockedMaxLevel(builtBefore: i), catalog: real, history: history, rng: &rng)
            history.append(e.id)
            rs.append(result(i, e.id, i % 9 == 4 ? .ruins : .complete))
        }
        #expect(Achievements.unlocked(results: rs, catalog: real, calendar: bratislava)
                == Achievements.unlocked(results: rs, catalog: plus, calendar: bratislava))
        #expect(Economy.ledger(rs, calendar: bratislava, catalog: real) == Economy.ledger(rs, calendar: bratislava, catalog: plus))
        // the town of old nights is identical with the bigger catalog
        #expect(TownBuilder.build(results: rs, catalog: real).layout == TownBuilder.build(results: rs, catalog: plus).layout)
    }

    @Test func aShopCountsLikeAnyBuildingOfItsLevel() {
        let cat = shopCatalog()
        #expect(Economy.level(of: result(0, "l2-retail-park-a", .complete), catalog: cat) == 2)
        #expect(Economy.level(of: result(0, "l3-shopping-centre", .complete), catalog: cat) == 3)
        let a = Achievements.unlocked(results: [result(0, "l3-shopping-centre", .complete)], catalog: cat, calendar: bratislava)
        #expect(a.contains { $0.achievement == .firstLevel3 })
    }

    @Test func decorationsStayOnGrassAroundBigLots() {
        var l = TownLayout()
        for e in [entry("c", level: 3, fp: [4, 4]), entry("l", level: 3, fp: [2, 4]), entry("w", level: 3, fp: [4, 2]),
                  entry("c", level: 3, fp: [4, 4]), entry("h", level: 3, fp: [2, 2])] { l.place(e) }
        let owned = BoxCatalog.ids(.decoration)
        let out = TownDecorations.layout(town: l, owned: owned)
        #expect(out.placed.count == owned.count)
        let occ = l.occupied
        for d in out.placed { #expect(!occ.contains(d.cell) && !TownLayout.isRoad(d.cell)) }
    }

    @Test func freshShopsComeFirstInsideTheirLevel() {
        let cat = shopCatalog()
        var rng = SeededGenerator(seed: 8)
        // history holds every old level-3 building, so only the new shops are fresh
        let e = BuildingPicker.pick(maxLevel: 3, catalog: cat, history: ["l3-police"], rng: &rng)
        #expect(e.level != 3 || Shops.isShop(e.id))
        let l3 = BuildingPicker.candidates(level: 3, catalog: cat).filter { BuildingPicker.isNew($0.id, history: ["l3-police"]) }
        #expect(l3.allSatisfy { Shops.isShop($0.id) })
    }
}
