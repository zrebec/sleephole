import Foundation
import SleepCore
import SwiftData
import Testing
@testable import SleepHole

/// Build 14c2c: shops are named after cats, the big lots get their own overlays, the developer "Next building" switch.
@MainActor
struct ShopNamesTests {
    let catalog = SpriteLibrary.loadFromBundle().catalog!

    private func inLanguage<T>(_ lang: AppLanguage, _ body: () -> T) -> T {
        let saved = Lang.current
        defer { Lang.current = saved }
        Lang.current = lang
        return body()
    }

    @Test func aShopIsNamedAfterACatInEveryLanguage() {
        let centre = catalog["l3-shopping-centre"]!
        // the first shop is the app's cat name #5 (Pepper / Felix)
        #expect(inLanguage(.en) { centre.instanceName(shopOrdinal: 0) } == "Pepper Shopping Centre")
        #expect(inLanguage(.sk) { centre.instanceName(shopOrdinal: 0) } == "Nákupné centrum Felix")
        #expect(inLanguage(.cs) { centre.instanceName(shopOrdinal: 0) } == "Nákupní centrum Felix")
        #expect(inLanguage(.en) { centre.instanceName(shopOrdinal: 1) } == "Muffin Shopping Centre")
        // the names wrap after the twelve cats
        #expect(inLanguage(.en) { centre.instanceName(shopOrdinal: 12) } == "Pepper Shopping Centre")
        // no ordinal, or not a shop: the plain type name
        #expect(inLanguage(.en) { centre.instanceName(shopOrdinal: nil) } == "Shopping Centre")
        let police = catalog["l3-police"]!
        #expect(inLanguage(.en) { police.instanceName(shopOrdinal: 3) } == police.nameEN)
    }

    @Test func everyShopHasAnInstanceNameInAllLanguages() {
        for id in Shops.ids {
            let e = catalog[id]!
            for lang in AppLanguage.allCases {
                for n in 0..<13 {
                    let name = inLanguage(lang) { e.instanceName(shopOrdinal: n) }
                    #expect(name.contains(inLanguage(lang) { e.displayName }) && !name.contains("%"), "\(id) \(lang) \(n): \(name)")
                }
            }
        }
    }

    @Test func bigLotsGetTheirOwnOverlays() {
        #expect(catalog["l3-shopping-centre"]?.footprintKey == "4")
        #expect(catalog["l3-retail-park-long-a"]?.footprintKey == "2x4")
        #expect(catalog["l2-retail-park-a"]?.footprintKey == "2")
        let centre = catalog["l3-shopping-centre"]!
        for base in ["o-site", "o-scaffold", "o-ruin"] {
            let id = catalog.overlayId(base, footprintKey: centre.footprintKey)
            #expect(id == "\(base)-4" && catalog[id] != nil)
        }
        let long = catalog["l3-retail-park-long-a"]!
        for base in ["o-site", "o-scaffold", "o-ruin"] {
            let id = catalog.overlayId(base, footprintKey: long.footprintKey)
            #expect(id == "\(base)-2x4" && catalog[id] != nil)
        }
        #expect(catalog.overlayId("o-scaffold", footprintKey: catalog["l2-retail-park-a"]!.footprintKey) == "o-scaffold-2")
    }

    private func model(defaults: UserDefaults) -> AppModel {
        let c = try! ModelContainer(for: NightRecord.self, UserProgress.self, CoinSpend.self, ScheduleChange.self, JokerRecord.self, BoxRecord.self,
                                    configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let cal = Calendar.current
        let clock = FakeClock(cal.date(from: DateComponents(year: 2026, month: 10, day: 5, hour: 22, minute: 25))!)
        var s = AppSettings()
        s.schedule = Schedule(bedtime: TimeOfDay(22, 30), wake: TimeOfDay(6, 30))
        s.wakeCode = "1234"
        return AppModel(context: c.mainContext, catalog: catalog, clock: clock, settings: s, servicesEnabled: false, defaults: defaults)
    }

    private func freshDefaults() -> UserDefaults {
        let name = "shopnames-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    #if DEBUG
    @Test func nextBuildingChoiceRules() {
        #expect(AppModel.nextBuildingChoice("l3-shopping-centre", catalog: catalog, maxLevel: 3)?.id == "l3-shopping-centre")
        #expect(AppModel.nextBuildingChoice("l3-shopping-centre", catalog: catalog, maxLevel: 2) == nil)     // level too high
        #expect(AppModel.nextBuildingChoice("no-such-building", catalog: catalog, maxLevel: 4) == nil)
        #expect(AppModel.nextBuildingChoice("o-site-1", catalog: catalog, maxLevel: 4) == nil)               // not a building
        for e in catalog.entries where e.kind == .roadLit {
            #expect(AppModel.nextBuildingChoice(e.id, catalog: catalog, maxLevel: 4) == nil)
        }
    }

    @Test func theNextNightBuildsTheChosenBuildingOnceAndTheKeyIsCleared() {
        let d = freshDefaults()
        let m = model(defaults: d)
        let chosen = catalog.buildable(level: 1).first { $0.kind != .roadLit }!.id
        m.devNextBuildingId = chosen
        #expect(d.string(forKey: "dev.nextBuildingId") == chosen)
        m.refresh(); m.startNight()
        #expect(m.active?.buildingId == chosen)
        #expect(d.string(forKey: "dev.nextBuildingId") == nil && m.devNextBuildingId == nil)
    }

    @Test func aChoiceAboveTheLevelIsIgnoredButStillCleared() {
        let d = freshDefaults()
        let m = model(defaults: d)
        m.devNextBuildingId = "l3-shopping-centre"        // a new player is on level 1
        m.refresh(); m.startNight()
        #expect(m.active != nil && m.active?.buildingId != "l3-shopping-centre")
        #expect(d.string(forKey: "dev.nextBuildingId") == nil)
    }
    #endif

    @Test func tonightsShopOrdinalIsTheNumberOfShopsInTheTown() {
        let m = model(defaults: freshDefaults())
        #expect(m.tonightShopOrdinal == 0)
        #expect(m.buildingName(id: "l3-shopping-centre", nightKey: nil) == inLanguage(.fallback) { catalog["l3-shopping-centre"]!.instanceName(shopOrdinal: 0) })
        #expect(m.buildingName(id: "l3-police", nightKey: nil) == catalog["l3-police"]!.displayName)
        #expect(m.buildingName(id: "nope", nightKey: nil) == nil)
    }

    // MARK: - fix round 1: the right shop in the right place

    /// Plays a night on `day` that builds `shop` and ends with `outcome` (complete, or ruins by abandoning).
    private func playShopNight(_ h: AppModelTests.Harness, day: Int, shop: String, complete: Bool = true) {
        let cal = Calendar.current
        func date(_ d: Int, _ hh: Int, _ mm: Int = 0) -> Date { cal.date(from: DateComponents(year: 2026, month: 10, day: d, hour: hh, minute: mm))! }
        h.clock.now = date(day, 22, 25); h.model.refresh(); h.model.startNight()
        h.model.active?.buildingId = shop
        if complete {
            h.clock.now = date(day + 1, 6, 31); h.model.refresh()
            #expect(h.model.confirm(code: "1234"))
        } else {
            h.model.abandonNight()
        }
        h.model.acknowledgeResult()
    }

    @Test func aFinalizedNightOutsideTheTownNeverBorrowsTheNextShopsName() {
        let t = AppModelTests()
        let h = t.harness(at: t.date(5, 12))
        playShopNight(h, day: 5, shop: "l3-shopping-centre")
        let key = NightKey(year: 2026, month: 10, day: 6)      // a night is keyed by its morning
        let e = catalog["l3-shopping-centre"]!
        #expect(h.model.townBuilding(for: key)?.shopOrdinal == 0)
        // the night is turned into a missed one (as a joker or a rule would): it leaves the town
        let rec = h.model.records().first { $0.keyString == key.description }!
        rec.outcomeRaw = Outcome.missed.rawValue
        _ = h.model.renameTown("Testville")          // any save: drops the model's cached derived rows
        h.model.rebuildTown()
        #expect(h.model.townBuilding(for: key) == nil)
        let first = inLanguage(.en) { e.instanceName(shopOrdinal: 0) }
        #expect(first == "Pepper Shopping Centre")
        // its detail shows the plain type name, NOT the name the next real shop is about to get
        #expect(inLanguage(.en) { h.model.buildingName(id: "l3-shopping-centre", nightKey: key) } == "Shopping Centre")
        playShopNight(h, day: 6, shop: "l3-shopping-centre")
        let key6 = NightKey(year: 2026, month: 10, day: 7)
        let n6 = inLanguage(.en) { h.model.buildingName(id: "l3-shopping-centre", nightKey: key6) }
        #expect(n6 == first)
        #expect(inLanguage(.en) { h.model.buildingName(id: "l3-shopping-centre", nightKey: key) } != n6)
    }

    @Test func theCatsLineNamesTheCompleteShopNotALaterRuinWithTheSameId() {
        let t = AppModelTests()
        let h = t.harness(at: t.date(5, 12))
        playShopNight(h, day: 5, shop: "l2-retail-park-a")                       // ordinal 0, complete
        playShopNight(h, day: 6, shop: "l3-shopping-hall")                       // ordinal 1
        playShopNight(h, day: 7, shop: "l2-retail-park-a", complete: false)      // ordinal 2, ruins
        let town = h.model.townSnapshot!
        let ruin = town.buildings.first { $0.nightKey == NightKey(year: 2026, month: 10, day: 8) }!
        #expect(ruin.state == .ruins)
        let k5 = NightKey(year: 2026, month: 10, day: 6)
        let line = BuddyLine.shopVisit(buildingId: "l2-retail-park-a", nightKey: k5)
        let text = inLanguage(.en) {
            BuddyTalkText.text(for: line, buildingName: { h.model.buildingName(newest: $0) ?? "?" },
                               instanceName: { h.model.buildingName(id: $0, nightKey: $1) ?? "?" })
        }
        let right = inLanguage(.en) { catalog["l2-retail-park-a"]!.instanceName(shopOrdinal: 0) }
        let wrong = inLanguage(.en) { catalog["l2-retail-park-a"]!.instanceName(shopOrdinal: ruin.shopOrdinal) }
        #expect(text.contains(right) && !text.contains(wrong), "\(text)")
    }

    /// Fix round 2: a developer test night shares its key with the last real finalized night (both are "today").
    /// Its name must come from tonight's ordinal, during the night and in the result - never from that real night.
    @Test func aDeveloperTestNightNamesItsShopFromTonightsOrdinalNotFromTheRealNightWithTheSameKey() {
        let t = AppModelTests()
        let h = t.harness(at: t.date(5, 12))
        playShopNight(h, day: 5, shop: "l3-shopping-centre")                     // real, finalized, key Oct 6, ordinal 0
        let cal = Calendar.current
        h.clock.now = cal.date(from: DateComponents(year: 2026, month: 10, day: 6, hour: 15))!
        h.model.refresh()
        h.model.startTestNight(minutes: 4, grace: 20)
        h.model.startNight()
        let rec = h.model.active!
        #expect(rec.isDebug && rec.window.key == NightKey(year: 2026, month: 10, day: 6))
        h.model.active?.buildingId = "l3-shopping-centre"
        let e = catalog["l3-shopping-centre"]!
        let tonight = inLanguage(.en) { e.instanceName(shopOrdinal: h.model.tonightShopOrdinal) }
        #expect(h.model.tonightShopOrdinal == 1)
        let during = inLanguage(.en) { h.model.buildingName(id: "l3-shopping-centre", nightKey: rec.window.key, isDebug: h.model.active!.isDebug) }
        #expect(during == tonight && during != inLanguage(.en) { e.instanceName(shopOrdinal: 0) })
        h.clock.now += 4 * 60; h.model.refresh()
        #expect(h.model.confirm())
        let shown = h.model.shownResult!
        #expect(shown.isDebug)
        let result = inLanguage(.en) { h.model.buildingName(id: shown.buildingId, nightKey: shown.window.key, isDebug: shown.isDebug) }
        #expect(result == tonight && result == during)
    }

    /// A counted developer night ("next test night counts for the town") shares today's key with the last real night:
    /// the town lookup must match the key AND the id, so each of the two shops keeps its own cat.
    @Test func aCountedTestNightAndARealNightWithTheSameKeyKeepTheirOwnShopNames() {
        let t = AppModelTests()
        let h = t.harness(at: t.date(5, 12))
        playShopNight(h, day: 5, shop: "l3-shopping-centre")                     // real, key Oct 6, ordinal 0
        let cal = Calendar.current
        h.clock.now = cal.date(from: DateComponents(year: 2026, month: 10, day: 6, hour: 15))!
        h.model.refresh()
        h.model.nextTestNightCounts = true
        h.model.startTestNight(minutes: 4, grace: 20)
        h.model.startNight()
        h.model.active?.buildingId = "l3-retail-park-long-a"
        h.clock.now += 4 * 60; h.model.refresh()
        #expect(h.model.confirm())
        h.model.acknowledgeResult()
        let key = NightKey(year: 2026, month: 10, day: 6)
        let sameKey = h.model.townSnapshot!.buildings.filter { $0.nightKey == key }
        #expect(sameKey.count == 2, "\(sameKey.count) buildings with the key")
        let centre = inLanguage(.en) { h.model.buildingName(id: "l3-shopping-centre", nightKey: key) }
        let long = inLanguage(.en) { h.model.buildingName(id: "l3-retail-park-long-a", nightKey: key) }
        #expect(centre == "Pepper Shopping Centre")
        #expect(long == "Muffin Long Retail Park", "\(String(describing: long))")
    }
}
