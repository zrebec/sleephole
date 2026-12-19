import Foundation
import Testing
@testable import SleepCore

/// Build 15, step 15c: where the Christmas decorations stand. The seasonal sprites joined the real catalog in step 15f; the render tests
/// still swap in stand-in entries (256 x 256) in a copy of it.
@Suite struct TownSeasonalTests {
    let real = try! loadRealCatalog()
    let first = NightKey("2026-10-01")!
    let items = TownSeasonal.spriteIds
    let parcel = BoxCatalog.ids(.decoration)

    var catalog: Catalog {
        let stand = items.map { id in
            CatalogEntry(id: id, level: 0, kind: .seasonal, nameSK: id, nameEN: id, nameCS: nil, footprint: [1, 1],
                         file: "x/\(id).png", fileEN: nil, fileCS: nil, size: [256, 256], anchor: [0.5, 0.2], connects: nil)
        }
        return Catalog(entries: real.entries.filter { $0.kind != .seasonal } + stand)
    }

    func town(_ n: Int) -> TownSnapshot {
        let results = (0..<n).map {
            NightResult(key: first.adding(days: $0, calendar: bratislava), outcome: .complete, buildingId: "l1-house-a-0")
        }
        return TownBuilder.build(results: results, catalog: real)
    }

    func close(_ a: Cell, _ b: Cell) -> Bool { abs(a.col - b.col) <= 1 && abs(a.row - b.row) <= 1 }

    func check(_ n: Int, parcels: Int, items wanted: [String] = TownSeasonal.spriteIds) -> [TownDecorations.Placed] {
        let t = town(n).layout
        let deco = TownDecorations.layout(town: t, owned: Array(parcel.prefix(parcels)))
        let placed = TownSeasonal.layout(town: t, decorations: deco, items: wanted)
        #expect(placed == TownSeasonal.layout(town: t, decorations: deco, items: wanted), "deterministic")
        let roads = t.drawnRoads, occupied = t.occupied
        let usedBlocks = Set(occupied.map { TownLayout.block($0) })
        let cells = occupied.union(roads)
        let m = deco.margin
        let (c0, c1) = (cells.map(\.col).min() ?? 0, cells.map(\.col).max() ?? 0)
        let (r0, r1) = (cells.map(\.row).min() ?? 0, cells.map(\.row).max() ?? 0)
        for (i, p) in placed.enumerated() {
            let c = p.cell
            #expect(p.collectibleId == p.spriteId && wanted.contains(p.spriteId))
            #expect(!TownLayout.isRoad(c) && !roads.contains(c) && !occupied.contains(c), "on a road or a lot \(c)")
            #expect(!usedBlocks.contains(TownLayout.block(c)), "in a built block \(c)")
            #expect(!TownLayout.ring(of: TownLayout.block(c)).isSubset(of: roads), "in a drawn block \(c)")
            #expect((c0 - m...c1 + m).contains(c.col) && (r0 - m...r1 + m).contains(c.row), "outside the grass \(c)")
            for d in deco.placed { #expect(!close(c, d.cell), "beside a parcel decoration \(c)") }
            for q in placed[(i + 1)...] { #expect(!close(c, q.cell), "neighbours \(c) \(q.cell)") }
        }
        return placed
    }

    // MARK: the table

    @Test func theSevenIdsAreFixed() {
        #expect(items == ["x-tree", "x-snowmen", "x-stall", "x-reindeer", "x-bench", "x-pines", "x-nutcrackers"])
        #expect(Set(items).count == 7 && Set(items).isDisjoint(with: Set(TownDecorations.spriteIds)))
    }

    // MARK: placement

    @Test(arguments: [0, 1, 5, 30, 120], [0, 3, 12])
    func everySeasonalItemStandsOnFreeGrassBehindTheTown(buildings: Int, parcels: Int) {
        let placed = check(buildings, parcels: parcels)
        // With all 12 parcel decorations the small towns' grass is used up by the front (real numbers: 0 buildings → 0,
        // 1 → 4, 5 → 4 seasonal items); the parcel decorations always win, so only fewer than 12 promise 3 or more.
        if parcels <= 3 || buildings >= 30 { #expect(placed.count >= 3, "\(buildings) buildings, \(parcels) parcels: \(placed.count)") }
    }

    @Test func theCountsOfTheEmptyAndTheThirtyBuildingTowns() {
        let empty = check(0, parcels: 0).count, thirty = check(30, parcels: 0).count
        #expect(empty >= 3, "empty town: \(empty)")
        #expect(thirty == 7, "30 buildings: \(thirty)")
    }

    @Test(arguments: [0, 1, 5, 30, 120], [0, 3, 12])
    func theParcelDecorationsAndTheMarginDoNotChange(buildings: Int, parcels: Int) {
        let t = town(buildings).layout
        let before = TownDecorations.layout(town: t, owned: Array(parcel.prefix(parcels)))
        _ = TownSeasonal.layout(town: t, decorations: before, items: items)
        #expect(before == TownDecorations.layout(town: t, owned: Array(parcel.prefix(parcels))))
        // and through the render: the ground sprites and the parcel decorations are identical with and without
        let today = first.adding(days: buildings, calendar: bratislava)
        let owned = Array(parcel.prefix(parcels))
        let plain = TownRender.build(town(buildings), catalog: catalog, today: today, calendar: bratislava, decorations: owned)
        let snowy = TownRender.build(town(buildings), catalog: catalog, today: today, calendar: bratislava, decorations: owned,
                                     seasonal: items)
        func ground(_ m: TownRenderModel) -> [SpriteInstance] { m.sprites.filter { $0.layer != .object } }
        func parcelSprites(_ m: TownRenderModel) -> [SpriteInstance] { m.sprites.filter { TownDecorations.spriteIds.contains($0.spriteId) } }
        #expect(ground(plain) == ground(snowy) && parcelSprites(plain) == parcelSprites(snowy))
    }

    @Test func theBackComesFirstAndTheOrderOfItemsDecides() {
        let t = town(5).layout
        let deco = TownDecorations.layout(town: t, owned: [])
        let a = TownSeasonal.layout(town: t, decorations: deco, items: ["x-tree", "x-stall"])
        let b = TownSeasonal.layout(town: t, decorations: deco, items: ["x-stall", "x-tree"])
        #expect(a[0].cell == b[0].cell && a[1].cell == b[1].cell)
        #expect(a[0].spriteId == "x-tree" && b[0].spriteId == "x-stall")
        #expect(a[0].cell != a[1].cell)
        // the first item stands on the smallest col + row of all the free cells; the parcel decorations take the front
        let all = TownSeasonal.layout(town: t, decorations: deco, items: items)
        #expect(all.map { $0.cell.col + $0.cell.row }.first == all.map { $0.cell.col + $0.cell.row }.min())
        let front = TownDecorations.layout(town: t, owned: parcel).placed.map { $0.cell.col + $0.cell.row }.min()!
        #expect(all[0].cell.col + all[0].cell.row < front)
    }

    @Test func theBackEdgeTieGoesToTheCellNearestTheMiddle() {
        let t = town(1).layout
        let plain = TownDecorations.layout(town: t, owned: [])
        let (c0, c1, r0, r1) = TownDecorations.Grass(town: t).area(margin: plain.margin)
        // a parcel decoration in the back corner's neighbourhood takes the corner and its neighbours out of play, so two
        // free cells share the smallest col + row: (c0 + 3, r0) and (c0, r0 + 3)
        let blocker = TownDecorations.Placed(collectibleId: "b", spriteId: "b", cell: Cell(c0 + 1, r0 + 1))
        let deco = TownDecorations.Layout(placed: [blocker], margin: plain.margin)
        let a = Cell(c0 + 3, r0), b = Cell(c0, r0 + 3)
        let middle = Double((c0 + c1) - (r0 + r1)) / 2                       // the middle of the back edge as col − row
        let expected = abs(Double(a.col - a.row) - middle) <= abs(Double(b.col - b.row) - middle) ? a : b
        #expect(abs(Double(a.col - a.row) - middle) != abs(Double(b.col - b.row) - middle), "the test needs a real asymmetry")
        let placed = TownSeasonal.layout(town: t, decorations: deco, items: ["x-tree"])
        #expect(placed.first?.cell == expected, "\(String(describing: placed.first?.cell)) vs \(expected)")
    }

    @Test func noItemsOrAnUnplaceableOneIsSkippedLeavingTheRestToTry() {
        let t = town(1).layout
        let deco = TownDecorations.layout(town: t, owned: parcel)
        #expect(TownSeasonal.layout(town: t, decorations: deco, items: []).isEmpty)
        let twice = TownSeasonal.layout(town: t, decorations: deco, items: ["x-tree", "x-tree"])
        #expect(twice.count == 1)                                // a duplicate id is placed once
        // the grass of a one-house town with all 12 parcel decorations has fewer free cells than the 7 items
        let many = TownSeasonal.layout(town: t, decorations: deco, items: items + items + items)
        #expect(many.count < items.count && !many.isEmpty, "\(many.count)")
        #expect(Set(many.map(\.spriteId)).count == many.count && many.allSatisfy { items.contains($0.spriteId) })
        for (i, p) in many.enumerated() { for q in many[(i + 1)...] { #expect(!close(p.cell, q.cell)) } }
        // the empty town with 12 parcel decorations has even less room
        let t0 = town(0).layout
        let none = TownSeasonal.layout(town: t0, decorations: TownDecorations.layout(town: t0, owned: parcel), items: items)
        #expect(none.count < items.count, "\(none.count)")
    }

    // MARK: rendering

    @Test func renderAddsSeasonalSpritesAsUntappableObjects() {
        let t = town(12)
        let today = first.adding(days: 12, calendar: bratislava)
        let plain = TownRender.build(t, catalog: catalog, today: today, calendar: bratislava)
        #expect(plain == TownRender.build(t, catalog: catalog, today: today, calendar: bratislava, seasonal: []))
        let m = TownRender.build(t, catalog: catalog, today: today, calendar: bratislava, seasonal: items)
        let x = m.sprites.filter { items.contains($0.spriteId) }
        #expect(x.count == 7 && x.allSatisfy { $0.layer == .object && $0.buildingIndex == nil && $0.reveal == 1 })
        #expect(m.sprites.map(\.zPosition) == m.sprites.map(\.zPosition).sorted())
        #expect(m.sprites.filter { $0.layer == .ground }.count == plain.sprites.filter { $0.layer == .ground }.count)
        #expect(m.sprites.filter { $0.layer == .road }.count == plain.sprites.filter { $0.layer == .road }.count)
        #expect(m.buildingCount == 12 && m.sprites.compactMap(\.buildingIndex) == plain.sprites.compactMap(\.buildingIndex))
        for s in x {
            let c = IsoProjection.cell(at: s.position)
            #expect(s.zPosition == Double(c.col + c.row) * 10)
            #expect(TownRender.buildingCandidates(at: s.position, in: m).allSatisfy { $0.buildingIndex != nil && !items.contains($0.spriteId) })
        }
        // an id the catalog does not know is skipped
        let odd = TownRender.build(t, catalog: catalog, today: today, calendar: bratislava, seasonal: ["x-tree", "x-bogus"])
        #expect(odd.sprites.filter { items.contains($0.spriteId) }.count == 1)
        // an id of a building (not a seasonal sprite) is skipped like an unknown one
        let building = real.entries.first { $0.kind == .building }!.id
        let withBuilding = TownRender.build(t, catalog: catalog, today: today, calendar: bratislava, seasonal: [building, "x-tree"])
        #expect(withBuilding == TownRender.build(t, catalog: catalog, today: today, calendar: bratislava, seasonal: ["x-tree"]))
        // an unknown id gets no cell: the next item keeps the best one
        let alone = TownRender.build(t, catalog: catalog, today: today, calendar: bratislava, seasonal: ["x-tree"])
        let skipped = TownRender.build(t, catalog: catalog, today: today, calendar: bratislava, seasonal: ["x-bogus", "x-tree"])
        #expect(alone == skipped)
        // the real catalog (since 15f) knows the seven ids: they are drawn; a catalog without them draws nothing
        let shipped = TownRender.build(t, catalog: real, today: today, calendar: bratislava, seasonal: items)
        #expect(shipped.sprites.filter { items.contains($0.spriteId) }.count == 7)
        let without = Catalog(entries: real.entries.filter { $0.kind != .seasonal })
        #expect(TownRender.build(t, catalog: without, today: today, calendar: bratislava, seasonal: items)
                == TownRender.build(t, catalog: without, today: today, calendar: bratislava))
    }

    // MARK: the catalog kind

    @Test func aSeasonalKindDecodesAndIsNeverBuildable() throws {
        let json = """
        [{"id":"x-tree","level":0,"kind":"seasonal","nameSK":"Stromček","footprint":[1,1],"file":"X/x-tree.png",
          "size":[256,256],"anchor":[0.5,0.2]},
         {"id":"l1-house-a-0","level":1,"kind":"building","nameSK":"Dom","footprint":[1,1],"file":"L1/h.png",
          "size":[256,256],"anchor":[0.5,0.2]}]
        """
        let c = try Catalog(jsonData: Data(json.utf8))
        #expect(c["x-tree"]?.kind == .seasonal && CatalogEntry.Kind.seasonal.rawValue == "seasonal")
        #expect(c.buildable(level: 0).isEmpty && c.buildable(level: 1).map(\.id) == ["l1-house-a-0"])
        for level in 0...5 { #expect(catalog.buildable(level: level).allSatisfy { $0.kind != .seasonal }) }
        // never a night's building
        let r = NightResult(key: first, outcome: .complete, buildingId: "x-tree")
        #expect(TownBuilder.build(results: [r], catalog: catalog).buildings.isEmpty)
        #expect(BuildingPicker.candidates(level: 0, catalog: catalog).allSatisfy { $0.kind != .seasonal })
    }

    // MARK: the shipped sprites (15f)

    @Test func theRealCatalogHoldsExactlyTheSevenChristmasSprites() throws {
        let seasonal = real.entries.filter { $0.kind == .seasonal }
        #expect(seasonal.count == 7)
        #expect(Set(seasonal.map(\.id)) == Set(TownSeasonal.spriteIds))
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("assets")
        func pngSize(_ url: URL) throws -> [Int] {
            let d = try Data(contentsOf: url)
            #expect(d.count > 24 && Array(d.prefix(4)) == [0x89, 0x50, 0x4E, 0x47])
            func be(_ o: Int) -> Int { (0..<4).reduce(0) { $0 << 8 | Int(d[o + $1]) } }
            return [be(16), be(20)]
        }
        for e in seasonal {
            #expect(e.level == 0 && e.footprint == [1, 1], "\(e.id)")
            #expect(!(e.nameSK ?? "").isEmpty && !(e.nameEN ?? "").isEmpty && !(e.nameCS ?? "").isEmpty, "\(e.id) names")
            let names = ["x-tree": ("Vianočný stromček", "Christmas tree", "Vánoční stromeček"),
                         "x-snowmen": ("Snehuliaci", "Snowmen", "Sněhuláci"),
                         "x-stall": ("Vianočný stánok", "Christmas stall", "Vánoční stánek"),
                         "x-reindeer": ("Sob so saňami", "Reindeer with a sleigh", "Sob se saněmi"),
                         "x-bench": ("Lavička s lampášom", "Bench with a lantern", "Lavička s lucernou"),
                         "x-pines": ("Smrečky so svetielkami", "Pines with lights", "Smrčky se světýlky"),
                         "x-nutcrackers": ("Luskáčikovia", "Nutcrackers", "Louskáčci")][e.id]!
            #expect(e.nameSK == names.0 && e.nameEN == names.1 && e.nameCS == names.2, "\(e.id) names")
            #expect(try pngSize(root.appendingPathComponent("sprites/\(e.file)")) == e.size, "\(e.id) plain")
            #expect(try pngSize(root.appendingPathComponent("sprites-snow/\(e.file)")) == e.size, "\(e.id) snowy")
        }
        for level in 1...4 { #expect(real.buildable(level: level).allSatisfy { $0.kind != .seasonal }) }
    }

    @Test func theTwelveParcelDecorationsStandOnTheSameCellsWithAndWithoutTheChristmasOnes() {
        let t = town(30)
        let today = first.adding(days: 30, calendar: bratislava)
        let owned = parcel
        let plain = TownRender.build(t, catalog: real, today: today, calendar: bratislava, decorations: owned)
        let xmas = TownRender.build(t, catalog: real, today: today, calendar: bratislava, decorations: owned, seasonal: items)
        func parcels(_ m: TownRenderModel) -> [SpriteInstance] {
            m.sprites.filter { $0.spriteId.hasPrefix("d-") }
        }
        #expect(parcels(plain).count == 12 && parcels(plain) == parcels(xmas))
        #expect(xmas.sprites.filter { items.contains($0.spriteId) }.count == 7)
        #expect(xmas.sprites.filter { !items.contains($0.spriteId) }.map(\.position) == plain.sprites.map(\.position))
    }

    /// The review of 15f: in a grown town with tall buildings the decorations must not stand behind them.
    @Test func theyAreNotHiddenBehindTheTallBuildingsOfAGrownTown() {
        let tall = (1...4).flatMap { real.buildable(level: $0) }.filter { $0.footprint == [2, 2] || $0.footprint == [1, 1] }
        for n in [45, 70, 100, 150] {
            let results = (0..<n).map {
                NightResult(key: first.adding(days: $0, calendar: bratislava), outcome: .complete, buildingId: tall[($0 * 7) % tall.count].id)
            }
            let t = TownBuilder.build(results: results, catalog: real)
            let today = first.adding(days: n, calendar: bratislava)
            let plain = TownRender.build(t, catalog: real, today: today, calendar: bratislava)
            let xmas = TownRender.build(t, catalog: real, today: today, calendar: bratislava, seasonal: items)
            let standing = plain.sprites.filter { $0.layer == .object }.map { (frame: $0.frame, z: $0.zPosition) }
            let placed = xmas.sprites.filter { items.contains($0.spriteId) }
            #expect(placed.count == 7, "n=\(n)")
            for s in placed {
                let cell = IsoProjection.cell(at: s.position)
                let h = TownSeasonal.hidden(s.spriteId, cell, standing) { id, c in
                    let e = real[id]!
                    return SpriteInstance(spriteId: id, position: IsoProjection.scenePoint(x: Double(c.col), z: Double(c.row)),
                                          anchor: e.anchor, size: e.size.map(Double.init), zPosition: 0, layer: .object, reveal: 1, buildingIndex: nil).frame
                }
                #expect(h <= 0.5, "n=\(n) \(s.spriteId) at \(cell) hidden \(h)")
            }
        }
    }
}
