import Foundation
import Testing
@testable import SleepCore

@Suite struct AchievementsTests {
    let first = NightKey("2026-10-01")!

    func key(_ day: Int) -> NightKey { first.adding(days: day, calendar: bratislava) }

    func results(_ outcomes: [Outcome], building: (Int) -> String = { _ in "l1-house-a-0" },
                 skip: Set<Int> = []) -> [NightResult] {
        var out: [NightResult] = []
        var day = 0
        for (i, o) in outcomes.enumerated() {
            while skip.contains(day) { day += 1 }
            out.append(NightResult(key: key(day), outcome: o, buildingId: building(i)))
            day += 1
        }
        return out
    }

    func unlocked(_ r: [NightResult], naps: [NightResult] = [], repairs: [NightKey] = [],
                  catalog: Catalog? = nil) -> [Achievement: NightKey] {
        Dictionary(uniqueKeysWithValues: Achievements.unlocked(results: r, naps: naps, repairs: repairs,
                                                               catalog: catalog, calendar: bratislava)
            .map { ($0.achievement, $0.key) })
    }

    @Test func nothingWithoutNights() {
        #expect(Achievements.unlocked(results: [], catalog: nil, calendar: bratislava).isEmpty)
    }

    @Test func firstBuildingAndStreaksAsInTheCoinLedger() {
        // ruins first, then 3 complete, an unfinished (neutral), then 4 more complete = 7 in a row
        let r = results([.ruins, .complete, .complete, .complete, .unfinished, .complete, .complete, .complete, .complete])
        let u = unlocked(r)
        #expect(u[.firstBuilding] == key(1))
        #expect(u[.streak3] == key(3) && u[.streak7] == key(8) && u[.streak30] == nil)
    }

    @Test func aGapOrARuinBreaksTheStreak() {
        #expect(unlocked(results([.complete, .complete, .complete], skip: [2]))[.streak3] == nil)
        #expect(unlocked(results([.complete, .complete, .ruins, .complete]))[.streak3] == nil)
    }

    @Test func builtNightsCountCompleteAndUnfinished() {
        let r = results(Array(repeating: .unfinished, count: 100))
        let u = unlocked(r)
        #expect(u[.built10] == key(9) && u[.built50] == key(49) && u[.built100] == key(99))
        #expect(u[.streak3] == nil)                                   // unfinished never makes a streak
    }

    @Test func firstBuildingOfEachLevel() throws {
        let catalog = try loadRealCatalog()
        let ids = ["l1-house-a-0", "l2-road-lit-ns", "l2-library-a", "l3-police", "l4-sky-a-0"]
        let r = results([.complete, .complete, .ruins, .complete, .unfinished], building: { ids[$0] })
        let u = unlocked(r, catalog: catalog)
        #expect(u[.firstLevel2] == nil)                               // lit streets don't count, the library became ruins
        #expect(u[.firstLevel3] == key(3) && u[.firstSkyscraper] == key(4))
    }

    @Test func napAndRepair() {
        let naps = [NightResult(key: key(4), outcome: .unfinished, buildingId: nil),
                    NightResult(key: key(6), outcome: .complete, buildingId: nil)]
        let u = unlocked([], naps: naps, repairs: [key(9), key(7)])
        #expect(u[.firstNap] == key(6) && u[.firstRepair] == key(7))
    }

    @Test func rewardsAndOrder() {
        for a in Achievement.allCases {
            let expected = switch a {
            case .streak30, .built100: 200
            case let a where Self.kinds.contains(a): 500
            default: 50
            }
            #expect(a.reward == expected, "\(a)")
        }
        let list = Achievements.unlocked(results: results([.complete, .complete, .complete]), catalog: nil,
                                         calendar: bratislava)
        #expect(list.map(\.achievement) == [.firstBuilding, .streak3])
        #expect(Achievements.coins(list) == 100)
        #expect(Achievement.firstNap.id == "firstNap")
    }

    // MARK: one achievement per kind of big building (18b2)

    static let kinds: [Achievement] = [.firstSkyscraper, .firstLandmark, .firstFun, .firstStadium, .firstSports,
                                       .firstShopping, .firstTravel, .firstSafety, .firstCivic, .firstStars]

    /// Level 3 and 4 buildings of the live catalog, by kind.
    func buildingsByKind(_ catalog: Catalog) -> [Achievement: [String]] {
        Dictionary(grouping: (catalog.buildable(level: 3) + catalog.buildable(level: 4)).map(\.id)) {
            Achievements.kind(of: $0) ?? .firstBuilding              // .firstBuilding = "no kind", checked below
        }
    }

    @Test func theKindsAreInOrderAfterTheSkyscraper() {
        let all = Achievement.allCases
        let i = all.firstIndex(of: .firstSkyscraper)!
        #expect(Array(all[i..<(i + Self.kinds.count)]) == Self.kinds)
    }

    @Test func everyBigBuildingBelongsToExactlyOneKindAndNoSmallOne() throws {
        let catalog = try loadRealCatalog()
        let grouped = buildingsByKind(catalog)
        #expect(grouped[.firstBuilding] == nil, "no kind: \(grouped[.firstBuilding] ?? [])")
        #expect(Set(grouped.keys) == Set(Self.kinds))                 // every kind has a building
        for id in (catalog.buildable(level: 1) + catalog.buildable(level: 2)).map(\.id) {
            #expect(Achievements.kind(of: id) == nil, "\(id)")
        }
        // the mapping as the owner's kinds read
        let expected: [String: Achievement] = [
            "l4-castle-a": .firstLandmark, "l4-amusement-park": .firstFun, "l3-cinema-b": .firstFun,
            "l3-stadium-a": .firstStadium, "l3-sports-hall-a": .firstSports, "l3-pool-outdoor": .firstSports,
            "l3-shopping-centre": .firstShopping, "l3-shopping-hall": .firstShopping,
            "l3-retail-park-long-b": .firstShopping, "l3-station-a": .firstTravel, "l3-hotel-a": .firstTravel,
            "l3-police": .firstSafety, "l3-firestation": .firstSafety, "l3-hospital": .firstSafety,
            "l3-townhall": .firstCivic, "l3-school": .firstCivic, "l3-post-office-a": .firstCivic,
            "l3-church-a": .firstStars, "l3-observatory": .firstStars,
            "l4-sky-a-0": .firstSkyscraper, "l4-tower-m": .firstSkyscraper,
        ]
        for (id, a) in expected { #expect(Achievements.kind(of: id) == a, "\(id)") }
    }

    @Test func everyBuildingOfAKindUnlocksItAndASecondOneChangesNothing() throws {
        let catalog = try loadRealCatalog()
        for (kind, ids) in buildingsByKind(catalog) {
            for id in ids {
                for outcome in [Outcome.complete, .unfinished] {
                    let u = unlocked(results([outcome], building: { _ in id }), catalog: catalog)
                    #expect(u[kind] == key(0), "\(id) \(outcome)")
                    #expect(Set(u.keys).intersection(Self.kinds) == [kind], "\(id)")
                }
            }
            let twice = results([.complete, .complete], building: { [ids[0], ids[ids.count - 1]][$0] })
            #expect(unlocked(twice, catalog: catalog)[kind] == key(0))
        }
    }

    @Test func ruinsAndMissedNightsUnlockNoKind() throws {
        let catalog = try loadRealCatalog()
        for id in buildingsByKind(catalog).values.flatMap({ $0 }) {
            let u = unlocked(results([.ruins, .missed, .excused], building: { _ in id }), catalog: catalog)
            #expect(u.isEmpty, "\(id)")
        }
    }

    @Test func oneNightUnlocksLevel3AndItsKind() throws {
        let list = Achievements.unlocked(results: results([.complete], building: { _ in "l3-observatory" }),
                                         catalog: try loadRealCatalog(), calendar: bratislava)
        #expect(list.map(\.achievement) == [.firstBuilding, .firstLevel3, .firstStars])
        #expect(Achievements.coins(list) == 50 + 50 + 500)
    }

    @Test func townRecordsTheNightsThatRepairedARuin() throws {
        let catalog = try loadRealCatalog()
        let r = results([.ruins, .complete, .complete])
        let town = TownBuilder.build(results: r, catalog: catalog)
        #expect(town.repairs == [key(1)])
    }
}
