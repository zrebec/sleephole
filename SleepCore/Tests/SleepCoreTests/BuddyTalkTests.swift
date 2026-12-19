import Foundation
import Testing
@testable import SleepCore

@Suite struct BuddyTalkTests {
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    private func date(_ d: Int, _ h: Int = 10) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 10, day: d, hour: h))!
    }
    private func town(_ ids: [(String, BuildingState)]) -> TownSnapshot {
        var t = TownSnapshot()
        for (n, e) in ids.enumerated() {
            t.buildings.append(TownBuilding(placement: Placement(catalogId: e.0, origin: Cell(n, 0), size: 1),
                                            nightKey: NightKey(year: 2026, month: 9, day: n % 28 + 1),
                                            buildingId: e.0, state: e.1))
        }
        return t
    }
    private func input(day: Int = 14, hour: Int = 10, town t: TownSnapshot = TownSnapshot(), last: BuddyTalkInput.LastNight? = nil,
                       streak: Int = 1, best: Int = 1, built: Int = 20, level: Int = 1,
                       bed: Date? = nil) -> BuddyTalkInput {
        BuddyTalkInput(now: date(day, hour), calendar: cal, town: t, lastNight: last, streak: streak, bestStreak: best,
                       builtNights: built, unlockedMaxLevel: level, nextBedtime: bed)
    }
    private func last(_ o: Outcome, id: String? = "l1-house-a", res: Int = 4, day: Int = 14) -> BuddyTalkInput.LastNight {
        .init(key: NightKey(year: 2026, month: 10, day: day), outcome: o, buildingId: id, residents: res)
    }
    private func lines(_ i: BuddyTalkInput) -> [BuddyLine] { BuddyTalk.lines(i) }

    @Test func lastNightLines() {
        #expect(lines(input(last: last(.complete))).contains(.movedIn(buildingId: "l1-house-a", people: 4)))
        #expect(lines(input(last: last(.complete, id: "l2-park-small", res: 0))).contains(.newSight(buildingId: "l2-park-small")))
        #expect(lines(input(last: last(.unfinished))).contains(.waiting(buildingId: "l1-house-a")))
        #expect(lines(input(last: last(.excused, id: nil))).contains(.streakSafe))
        #expect(!lines(input(last: last(.missed, id: nil))).contains { $0.tier == 1 })
    }

    @Test func shopLines() {
        let shop = "l3-shopping-centre"
        // the morning after a finished shop: newShop replaces newSight (a shop has no residents)
        let morning = lines(input(last: last(.complete, id: shop, res: 0)))
        #expect(morning.contains(.newShop(buildingId: shop)))
        #expect(!morning.contains(.newSight(buildingId: shop)))
        #expect(BuddyLine.newShop(buildingId: shop).tier == 1 && BuddyLine.newShop(buildingId: shop).isNews)
        // a park keeps newSight, a house keeps movedIn
        #expect(lines(input(last: last(.complete, id: "l2-park-small", res: 0))).contains(.newSight(buildingId: "l2-park-small")))
        #expect(!lines(input(last: last(.complete, id: "l2-park-small", res: 0))).contains(.newShop(buildingId: "l2-park-small")))
        // the occasional line: the newest complete shop, tier 4 (like `newest`), one candidate only, never from ruins / unfinished
        let t = town([("l1-house-a", .complete), ("l2-retail-park-a", .complete), (shop, .complete), ("l3-shopping-hall", .ruins)])
        let visits = lines(input(town: t)).filter { if case .shopVisit = $0 { true } else { false } }
        let k3 = NightKey(year: 2026, month: 9, day: 3)
        #expect(visits == [.shopVisit(buildingId: shop, nightKey: k3)])
        #expect(BuddyLine.shopVisit(buildingId: shop, nightKey: k3).tier == 4 && !BuddyLine.shopVisit(buildingId: shop, nightKey: k3).isNews)
        // the line carries WHICH building: a later ruin of the same id (night 3) must not take over the complete one (night 1)
        let shadow = town([("l2-retail-park-a", .complete), ("l1-house-a", .complete), ("l2-retail-park-a", .ruins)])
        let k1 = NightKey(year: 2026, month: 9, day: 1)
        #expect(lines(input(town: shadow)).contains(.shopVisit(buildingId: "l2-retail-park-a", nightKey: k1)))
        #expect(!lines(input(town: shadow)).contains { if case .shopVisit(_, let k) = $0 { k != k1 } else { false } })
        // `newest` skips a newer ruin and names the standing one by its night
        let shadow2 = town([("l2-retail-park-a", .complete), ("l1-house-a", .ruins), ("l2-retail-park-a", .ruins)])
        #expect(lines(input(town: shadow2)).contains(.newest(buildingId: "l2-retail-park-a", nightKey: k1)))
        let notComplete = town([("l1-house-a", .complete), ("l3-shopping-hall", .unfinished), ("l2-retail-park-b", .ruins)])
        #expect(!lines(input(town: notComplete)).contains { if case .shopVisit = $0 { true } else { false } })
        #expect(!lines(input(town: town([("l1-house-a", .complete)]))).contains { if case .shopVisit = $0 { true } else { false } })
        // not on the morning the shop was built (night key == today): the morning line speaks then
        var built = TownSnapshot()
        built.buildings.append(TownBuilding(placement: Placement(catalogId: shop, origin: Cell(0, 0), size: 4, rows: 4),
                                            nightKey: NightKey(year: 2026, month: 10, day: 14), buildingId: shop, state: .complete))
        #expect(!lines(input(town: built, last: last(.complete, id: shop, res: 0))).contains { if case .shopVisit = $0 { true } else { false } })
    }

    @Test func shopCatNamesShareTheBuddysNameCount() {
        #expect(Shops.catNameCount == BuddyLine.catNameCount)
        #expect((0..<30).allSatisfy { (0..<BuddyLine.catNameCount).contains(Shops.catNameIndex(ordinal: $0)) })
    }

    private func ruinTown(older: [(String, BuildingState)] = [], lastId: String = "l1-house-a",
                          catalogId: String? = nil, lastDay: Int = 14) -> TownSnapshot {
        var t = TownSnapshot()
        for (n, e) in older.enumerated() {
            t.buildings.append(TownBuilding(placement: Placement(catalogId: e.0, origin: Cell(n, 0), size: 1),
                                            nightKey: NightKey(year: 2026, month: 9, day: n + 1),
                                            buildingId: e.0, state: e.1))
        }
        t.buildings.append(TownBuilding(placement: Placement(catalogId: catalogId ?? lastId, origin: Cell(9, 9), size: 1),
                                        nightKey: NightKey(year: 2026, month: 10, day: lastDay),
                                        buildingId: lastId, state: .ruins))
        return t
    }
    private func ruinedLine(_ t: TownSnapshot, last l: BuddyTalkInput.LastNight? = nil) -> [BuddyLine] {
        lines(input(town: t, last: l ?? last(.ruins))).filter { $0.tier == 1 }
    }

    @Test func ruinsNameTheBuildingAndTellTheTruthAboutRepair() {
        // nothing older to help → tonight repairs it
        #expect(ruinedLine(ruinTown()) == [.ruined(buildingId: "l1-house-a", repairsTonight: true)])
        // an older unfinished building goes first
        #expect(ruinedLine(ruinTown(older: [("l1-house-b", .unfinished)]))
                == [.ruined(buildingId: "l1-house-a", repairsTonight: false)])
        // an older repairable ruin goes first
        #expect(ruinedLine(ruinTown(older: [("l1-house-b", .ruins)]))
                == [.ruined(buildingId: "l1-house-a", repairsTonight: false)])
        // an older lit-street ruin is never repaired → does not count
        var lit = ruinTown(older: [("l2-road-lit-we", .ruins)])
        lit.buildings[0] = TownBuilding(placement: Placement(catalogId: "o-ruin-1", origin: Cell(0, 0), size: 1),
                                        nightKey: lit.buildings[0].nightKey, buildingId: "l2-road-lit-we", state: .ruins)
        #expect(ruinedLine(lit) == [.ruined(buildingId: "l1-house-a", repairsTonight: true)])
    }

    @Test func ruinsWithoutRepairableBuildingSayNothingInTierOne() {
        var litTown = ruinTown(older: [("l1-house-b", .complete)], lastId: "l2-road-lit-we", catalogId: "o-ruin-1")
        #expect(ruinedLine(litTown).isEmpty)
        litTown.buildings.removeLast()
        #expect(ruinedLine(litTown).isEmpty)                       // building missing
        // not last night's morning → no line
        #expect(ruinedLine(ruinTown(), last: last(.ruins, day: 13)).isEmpty)
        // a missed night → no ruined line
        #expect(ruinedLine(ruinTown(), last: last(.missed, id: nil)).isEmpty)
    }

    @Test func lastNightOnlyOnItsMorning() {
        let l = lines(input(day: 15, last: last(.complete, day: 14)))
        #expect(!l.contains { $0.tier == 1 })
        #expect(lines(input(day: 14, last: last(.complete, day: 14))).contains { $0.tier == 1 })
        #expect(!lines(input()).contains { $0.tier == 1 })
    }

    @Test func bedtimeOnlyWithinTwoHours() {
        let soon = lines(input(hour: 21, bed: date(14, 22)))
        #expect(soon.contains(.bedtimeSoon(date(14, 22))))
        #expect(!soon.contains(.tonight))
        let far = lines(input(hour: 10, bed: date(14, 22)))
        #expect(!far.contains { $0.tier == 2 })
        #expect(far.contains(.tonight))
        #expect(!lines(input(hour: 23, bed: date(14, 22))).contains { $0.tier == 2 })   // already past
    }

    @Test func streakLines() {
        #expect(lines(input(streak: 7)).contains(.week))
        #expect(lines(input(streak: 7)).contains(.streak(7)))
        #expect(!lines(input(streak: 8)).contains(.week))
        #expect(lines(input(streak: 14)).contains(.week))
        #expect(!lines(input(streak: 1)).contains { if case .streak = $0 { true } else { false } })
        #expect(lines(input(streak: 0, best: 3)).contains(.newStreak))
        #expect(!lines(input(streak: 0, best: 0)).contains(.newStreak))
        #expect(!lines(input(streak: 2, best: 3)).contains(.newStreak))
    }

    @Test func sizeLinesNeedResidents() {
        #expect(!lines(input()).contains { if case .size = $0 { true } else { false } })
        let t = town([("l1-house-a", .complete), ("l1-house-b", .complete)])
        let p = Population.total(t)
        #expect(p > 0)
        let l = lines(input(town: t))
        #expect(l.contains(.size(.hamlet, people: p)))
        #expect(l.contains(.nextSize(missing: 100 - p, .village)))
        // ruins hold nobody
        #expect(!lines(input(town: town([("l1-house-a", .ruins)]))).contains { if case .size = $0 { true } else { false } })
    }

    @Test func biggestSizeHasNoNextSize() {
        #expect(TownSize.metropolis.next == nil)
        #expect(TownSize.hamlet.next == .village)
        for s in TownSize.allCases { #expect(TownSize.of(residents: s.minResidents) == s) }
    }

    @Test func firstNeighboursOnlyEarly() {
        #expect(lines(input(built: 5)).contains(.firstNeighbours))
        #expect(!lines(input(built: 6)).contains(.firstNeighbours))
    }

    @Test func placesInTheTown() {
        let t = town([("l2-park-small", .complete), ("l2-park-pond", .unfinished), ("l2-park-garden", .ruins),
                      ("l2-library-a", .complete), ("l2-museum-b", .complete), ("l4-tower-m", .complete)])
        let l = lines(input(town: t))
        #expect(l.contains(.parks(2)))
        #expect(l.contains(.library)); #expect(l.contains(.museum)); #expect(l.contains(.tallest))
        let none = lines(input(town: town([("l2-library-a", .ruins)])))
        #expect(!none.contains(.library)); #expect(!none.contains(.tallest))
        #expect(!none.contains { if case .parks = $0 { true } else { false } })
    }

    @Test func servicesOnlyFromLevelThree() {
        let low = lines(input(level: 2))
        #expect(!low.contains(.noFireStation)); #expect(!low.contains(.noTownHall))
        let high = lines(input(level: 3))
        for x in [BuddyLine.noFireStation, .noHospital, .noPolice, .noSchool, .noTownHall] { #expect(high.contains(x)) }
        let t = town([("l3-firestation", .complete), ("l3-hospital", .complete), ("l3-school", .ruins)])
        let l = lines(input(town: t, level: 3))
        #expect(l.contains(.fireStation)); #expect(l.contains(.hospital))
        #expect(!l.contains(.noFireStation)); #expect(!l.contains(.noHospital))
        #expect(l.contains(.noSchool))      // a ruin is not a school
        #expect(l.contains(.noPolice))
    }

    private func owned(_ l: [BuddyLine], _ p: OwnedPlace) -> Bool {
        l.contains { if case .owned(p, _) = $0 { true } else { false } }
    }
    private func tale(_ l: [BuddyLine], _ t: CatTale) -> Bool {
        l.contains { if case .catTale(t, _) = $0 { true } else { false } }
    }

    @Test func ownedLinesFollowTheStandingBuildings() {
        let cases: [(OwnedPlace, String)] = [
            (.library, "l2-library-b"), (.museum, "l2-museum-a"), (.pondPark, "l2-park-pond"),
            (.fountainPark, "l2-park-fountain"), (.statueGarden, "l2-park-garden"), (.fireStation, "l3-firestation"),
            (.hospital, "l3-hospital"), (.police, "l3-police"), (.school, "l3-school"), (.townHall, "l3-townhall"),
            (.skyscraper, "l4-sky-c-a"), (.skyscraper, "l4-tower-m")]
        for (place, id) in cases {
            #expect(owned(lines(input(town: town([(id, .complete)]))), place), "\(id)")
            #expect(owned(lines(input(town: town([(id, .unfinished)]))), place), "\(id)")
            #expect(!owned(lines(input(town: town([(id, .ruins)]))), place), "ruins \(id)")
            #expect(!owned(lines(input()), place))
        }
        let museum = lines(input(town: town([("l2-museum-b", .complete)])))
        #expect(museum.contains(.owned(.museum, 0)) && museum.contains(.owned(.museum, 1)))
        // a small park is not a pond park
        #expect(!owned(lines(input(town: town([("l2-park-small", .complete)]))), .pondPark))
        #expect(OwnedPlace.allCases.count == 11)
        #expect(lines(input(town: town([("l3-police", .complete)]))).filter { $0.tier == 4 }.contains(.owned(.police, 0)))
    }

    @Test func catTalesFollowTheirBuildings() {
        let cases: [(CatTale, String)] = [
            (.libraryCat, "l2-library-a"), (.benchCat, "l2-park-small"), (.treeCat, "l3-firestation"),
            (.lostCat, "l3-police"), (.classCat, "l3-school"), (.clerkCat, "l3-townhall"), (.liftCat, "l4-sky-a-0")]
        for (t, id) in cases {
            #expect(tale(lines(input(town: town([(id, .complete)]))), t), "\(id)")
            #expect(!tale(lines(input(town: town([(id, .ruins)]))), t), "ruins \(id)")
            #expect(!tale(lines(input()), t))
        }
        // the doorstep cat is always there, as chatter (tier 5); the others are tier 4
        let l = lines(input())
        #expect(tale(l, .doorstepCat))
        #expect(BuddyLine.catTale(.doorstepCat, name: 0).tier == 5)
        #expect(BuddyLine.catTale(.lostCat, name: 0).tier == 4)
    }

    @Test func catNamesAreStableInRangeAndDifferent() {
        var seen = Set<Int>()
        for d in 0..<30 {
            let key = NightKey(year: 2026, month: 10, day: 1).adding(days: d, calendar: cal)
            for t in CatTale.allCases {
                let n = t.nameIndex(day: key)
                #expect((0..<BuddyLine.catNameCount).contains(n))
                #expect(n == t.nameIndex(day: key))
            }
            let names = CatTale.allCases.map { $0.nameIndex(day: key) }
            #expect(Set(names).count == names.count, "two tales share a name on \(key)")
            seen.insert(CatTale.lostCat.nameIndex(day: key))
        }
        #expect(seen.count > 3)
        // the same day gives equal lines at any hour (the bag compares by value)
        let t = town([("l3-police", .complete)])
        #expect(lines(input(day: 14, hour: 8, town: t)) == lines(input(day: 14, hour: 22, town: t)))
    }

    @Test func newestBuildingRules() {
        func newest(_ l: [BuddyLine]) -> String? {
            for x in l { if case let .newest(id, _) = x { return id } }
            return nil
        }
        // town() gives night keys 2026-09-(n+1): the last one is the newest
        #expect(newest(lines(input(town: town([("l1-house-a", .complete), ("l2-park-small", .complete)])))) == "l2-park-small")
        // the newest ruin is skipped
        #expect(newest(lines(input(town: town([("l1-house-a", .complete), ("l2-park-small", .complete), ("l3-police", .ruins)])))) == "l2-park-small")
        // fewer than two buildings: nothing
        #expect(newest(lines(input(town: town([("l1-house-a", .complete)])))) == nil)
        // built today: left to the morning-after lines
        var t = town([("l1-house-a", .complete)])
        t.buildings.append(TownBuilding(placement: Placement(catalogId: "l1-house-b", origin: Cell(5, 5), size: 1),
                                        nightKey: NightKey(year: 2026, month: 10, day: 14), buildingId: "l1-house-b", state: .complete))
        #expect(newest(lines(input(day: 14, town: t))) == nil)
        #expect(newest(lines(input(day: 15, town: t))) == "l1-house-b")
        #expect(BuddyLine.newest(buildingId: "x", nightKey: NightKey(year: 2026, month: 9, day: 1)).tier == 4)
    }

    @Test func chatterCountIsSeven() {
        #expect(BuddyLine.chatterCount == 7)
        #expect(BuddyLine.catNameCount == 12)
    }

    @Test func chatterAlwaysThere() {
        let l = lines(input())
        for k in 0..<BuddyLine.chatterCount { #expect(l.contains(.chatter(k))) }
    }

    @Test func tiersAreInOrder() {
        let t = town([("l1-house-a", .complete), ("l2-park-small", .complete), ("l2-library-a", .complete)])
        let l = lines(input(town: t, last: last(.complete), streak: 7, level: 3, bed: date(14, 11)))
        let tiers = l.map(\.tier)
        #expect(tiers == tiers.sorted())
        #expect(Set(tiers) == [1, 2, 3, 4, 5])
    }

    @Test func availableLinesAreInTierOrder() {
        let t = town([("l1-house-a", .complete), ("l2-park-small", .complete), ("l2-library-a", .complete)])
        let a = lines(input(day: 14, town: t, level: 3))
        #expect(a == lines(input(day: 14, hour: 20, town: t, level: 3)))
        #expect(a.map(\.tier) == a.map(\.tier).sorted())
    }

    // MARK: the bag (owner 2026-10-15)

    private let l1 = BuddyLine.chatter(0), l2 = BuddyLine.chatter(1), l3 = BuddyLine.chatter(2), l4 = BuddyLine.chatter(3)
    private let news1 = BuddyLine.ruined(buildingId: "l1-house-a", repairsTonight: true), news2 = BuddyLine.equinox

    @Test func newsLeadsTierOneBeforeTwo() {
        for seed in 0..<20 {
            var g = SeededGenerator(seed: UInt64(seed)); var bag = BuddyBag()
            #expect(bag.open(available: [l1, news2, l2, news1], ledToday: [], using: &g) == news1)
            var g2 = SeededGenerator(seed: UInt64(seed)); var bag2 = BuddyBag()
            #expect(bag2.open(available: [l1, news2, l2], ledToday: [], using: &g2) == news2)
        }
    }

    @Test func newsThatLedTodayDoesNotLeadAgain() {
        var openers = Set<BuddyLine>()
        for seed in 0..<40 {
            var g = SeededGenerator(seed: UInt64(seed)); var bag = BuddyBag()
            openers.insert(bag.open(available: [l1, l2, news1], ledToday: [news1.newsKey], using: &g)!)
        }
        #expect(openers == [l1, l2, news1])     // no longer forced: a plain random opener
        for seed in 0..<20 {
            var g = SeededGenerator(seed: UInt64(seed))
            var bag2 = BuddyBag()
            // tier 1 already led, tier 2 still may
            #expect(bag2.open(available: [l1, news1, news2], ledToday: [news1.newsKey], using: &g) == news2)
        }
    }

    @Test func withoutNewsTheOpenerIsFromTheAvailableSet() {
        var seen = Set<BuddyLine>()
        for seed in 0..<60 {
            var g = SeededGenerator(seed: UInt64(seed)); var bag = BuddyBag()
            if let o = bag.open(available: [l1, l2, l3], ledToday: [], using: &g) { seen.insert(o) }
        }
        #expect(seen == [l1, l2, l3])
        var g = SeededGenerator(seed: 1); var empty = BuddyBag()
        #expect(empty.open(available: [], ledToday: [], using: &g) == nil)
    }

    @Test func noRepeatWithinARoundAndEveryLineOnce() {
        for seed in 0..<30 {
            var g = SeededGenerator(seed: UInt64(seed)); var bag = BuddyBag()
            let all = [l1, l2, l3, l4]
            var round = [bag.open(available: all, ledToday: [], using: &g)!]
            for _ in 0..<3 { round.append(bag.next(available: all, using: &g)!) }
            #expect(Set(round) == Set(all))
        }
    }

    @Test func aNewRoundNeverStartsWithTheLineOnScreen() {
        for seed in 0..<50 {
            var g = SeededGenerator(seed: UInt64(seed)); var bag = BuddyBag()
            let all = [l1, l2, l3]
            var prev = bag.open(available: all, ledToday: [], using: &g)!
            for _ in 0..<30 {
                let n = bag.next(available: all, using: &g)!
                #expect(n != prev)
                prev = n
            }
        }
    }

    @Test func aSingleLineStays() {
        var g = SeededGenerator(seed: 3); var bag = BuddyBag()
        #expect(bag.open(available: [l1], ledToday: [], using: &g) == l1)
        #expect(bag.next(available: [l1], using: &g) == l1)
    }

    @Test func vanishedLinesAreNotShownAndNewOnesJoin() {
        for seed in 0..<30 {
            var g = SeededGenerator(seed: UInt64(seed)); var bag = BuddyBag()
            _ = bag.open(available: [l1, l2, l3], ledToday: [], using: &g)
            let shown = bag.current!
            // l3 disappears, l4 appears – the line on screen is untouched until a tap
            let now = [l1, l2, l4]
            #expect(bag.current == shown)
            let n = bag.next(available: now, using: &g)!
            #expect(now.contains(n) && n != shown)
            // the second tap still has an unheard line (l4 joined) before any line repeats
            let m = bag.next(available: now, using: &g)!
            #expect(now.contains(m) && m != n)
        }
    }

    @Test func aTickDoesNotResetWhatWasHeard() {
        var g = SeededGenerator(seed: 5); var bag = BuddyBag()
        let all = [l1, l2, l3]
        var round = [bag.open(available: all, ledToday: [], using: &g)!]
        round.append(bag.next(available: all, using: &g)!)
        round.append(bag.next(available: all, using: &g)!)
        #expect(Set(round).count == 3)
    }

    @Test func forceShowsTheGivenLine() {
        var bag = BuddyBag()
        #expect(bag.force(l2) == l2 && bag.current == l2)
    }

    // MARK: build 15 (15h) – the winter lines

    private func winter(_ cal0: Calendar? = nil, year: Int = 2026, month: Int = 12, day: Int, gifts: Int = 0, snow: Bool = false) -> BuddyTalkInput {
        let c = cal0 ?? cal
        var g = Calendar(identifier: .gregorian); g.timeZone = c.timeZone
        let now = g.date(from: DateComponents(year: year, month: month, day: day, hour: 10))!
        return BuddyTalkInput(now: now, calendar: c, town: TownSnapshot(), lastNight: nil, streak: 1, bestStreak: 1,
                              builtNights: 20, unlockedMaxLevel: 1, nextBedtime: nil, giftsLeft: gifts, snowShown: snow)
    }

    @Test func giftsLineNeedsGiftsLeftAndLeadsTheDay() {
        #expect(!lines(winter(day: 24)).contains { if case .gifts = $0 { true } else { false } })
        #expect(lines(winter(day: 24, gifts: 2)).contains(.gifts(left: 2)))
        #expect(lines(winter(day: 24, gifts: 1)).contains(.gifts(left: 1)))
        #expect(BuddyLine.gifts(left: 2).tier == 1 && BuddyLine.gifts(left: 1).isNews)
        // the gifts lead on the first opening of a day that also has the greeting
        for seed in 0..<200 {
            var g = SeededGenerator(seed: UInt64(seed))
            var bag = BuddyBag()
            let first = bag.open(available: lines(winter(day: 24, gifts: 2)), ledToday: [], using: &g)
            #expect(first == .gifts(left: 2))
        }
        // opened gifts: never again
        for seed in 0..<200 {
            var g = SeededGenerator(seed: UInt64(seed))
            var bag = BuddyBag()
            let first = bag.open(available: lines(winter(day: 24, gifts: 0)), ledToday: [], using: &g)
            if case .gifts = first { Issue.record("gifts line with none left") }
        }
        // after the gifts led, the greeting may lead
        var g = SeededGenerator(seed: 1)
        var bag = BuddyBag()
        #expect(bag.open(available: lines(winter(day: 24, gifts: 2)), ledToday: [BuddyLine.gifts(left: 2).newsKey], using: &g) == .merryChristmas)
    }

    @Test func merryChristmasOnlyOn24To26December() {
        for year in [2026, 2027, 2031] {
            for day in 24...26 { #expect(lines(winter(year: year, day: day)).contains(.merryChristmas), "\(year)-12-\(day)") }
            for day in [23, 27] { #expect(!lines(winter(year: year, day: day)).contains(.merryChristmas)) }
        }
        #expect(!lines(winter(month: 11, day: 25)).contains(.merryChristmas))
        #expect(BuddyLine.merryChristmas.tier == 2 && BuddyLine.merryChristmas.isNews)
        // a device with another calendar greets on the Gregorian day
        var buddhist = Calendar(identifier: .buddhist); buddhist.timeZone = TimeZone(identifier: "UTC")!
        #expect(lines(winter(buddhist, day: 25)).contains(.merryChristmas))
        #expect(!lines(winter(buddhist, day: 27)).contains(.merryChristmas))
    }

    @Test func giftsLeadEvenWithAMorningAfterLine() {
        // the common case: a night finished this morning (tier 1 as well) – the gifts still lead, every time
        let c = cal
        var g0 = Calendar(identifier: .gregorian); g0.timeZone = c.timeZone
        let now = g0.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 10))!
        let morning = BuddyTalkInput.LastNight(key: NightKey(year: 2026, month: 12, day: 24), outcome: .complete,
                                               buildingId: "l1-house-a", residents: 4)
        let i = BuddyTalkInput(now: now, calendar: c, town: TownSnapshot(), lastNight: morning, streak: 1, bestStreak: 1,
                               builtNights: 20, unlockedMaxLevel: 1, nextBedtime: nil, giftsLeft: 2, snowShown: false)
        let all = lines(i)
        #expect(all.contains(.movedIn(buildingId: "l1-house-a", people: 4)) && all.contains(.gifts(left: 2)))
        for seed in 0..<400 {
            var g = SeededGenerator(seed: UInt64(seed))
            var bag = BuddyBag()
            #expect(bag.open(available: all, ledToday: [], using: &g) == .gifts(left: 2))
        }
        // once the gifts have led, the morning line follows
        var g = SeededGenerator(seed: 3)
        var bag = BuddyBag()
        #expect(bag.open(available: all, ledToday: [BuddyLine.gifts(left: 2).newsKey], using: &g) == .movedIn(buildingId: "l1-house-a", people: 4))
    }

    @Test func merryChristmasOnCalendarsWhoseMonthsDifferFromTheGregorianOnes() {
        for id in [Calendar.Identifier.hebrew, .islamicUmmAlQura, .persian] {
            var c = Calendar(identifier: id); c.timeZone = TimeZone(identifier: "UTC")!
            #expect(lines(winter(c, day: 25)).contains(.merryChristmas), "\(id)")
            #expect(!lines(winter(c, day: 27)).contains(.merryChristmas), "\(id)")
        }
    }

    @Test func snowyTownOnlyWithSnowShown() {
        #expect(lines(winter(day: 10, snow: true)).contains(.snowyTown))
        #expect(!lines(winter(day: 10, snow: false)).contains(.snowyTown))
        #expect(BuddyLine.snowyTown.tier == 5 && !BuddyLine.snowyTown.isNews)
        #expect(!lines(input()).contains(.snowyTown))
    }

    @Test func winterLinesKeepTheTierOrder() {
        let l = lines(winter(day: 24, gifts: 2, snow: true))
        #expect(l.map(\.tier) == l.map(\.tier).sorted())
    }
}
