import Foundation
import SleepCore
import SwiftData
import Testing
@testable import SleepHole

/// Build 15, step 15f: the seven Christmas decorations in the app – which days, the switch, the render model, taps,
/// VoiceOver and the Today island.
@MainActor @Suite(.serialized) struct ChristmasDecorationsTests {
    let sprites = SpriteLibrary.loadFromBundle()
    let cal = Calendar.current
    let ids = Set(TownSeasonal.spriteIds)

    init() { AudioKeeper.muted = true; Lang.current = .en }

    func date(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: min))!
    }

    /// A device on 18 December 2026 with 12 complete nights behind it (mornings 7 – 18 December).
    func town() -> (model: AppModel, clock: FakeClock) {
        let c = try! ModelContainer(for: NightRecord.self, UserProgress.self, CoinSpend.self, ScheduleChange.self,
                                    JokerRecord.self, BoxRecord.self,
                                    configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let clock = FakeClock(date(2026, 12, 6, 12))
        var s = AppSettings(); s.wakeCode = "1234"
        let model = AppModel(context: c.mainContext, catalog: sprites.catalog, clock: clock, settings: s,
                             servicesEnabled: false, defaults: UserDefaults(suiteName: "sleephole-xmas-\(UUID().uuidString)")!,
                             calendar: cal)
        model.sync.firstReadDone = true
        for morning in 7...18 {
            clock.now = date(2026, 12, morning - 1, 22, 25); model.refresh(); model.startNight()
            clock.now = date(2026, 12, morning, 6, 31); model.refresh(); _ = model.confirm(code: "1234")
            model.acknowledgeResult()
        }
        return (model, clock)
    }

    func standing(_ m: AppModel) -> [SpriteInstance] { m.townRender?.sprites.filter { ids.contains($0.spriteId) } ?? [] }

    func restoreSnowSwitch() { var s = AppSettings.load(); s.snowInTown = true; s.save() }

    @Test func theDecorationsStandFrom20DecemberTo6JanuaryOnly() {
        let d = town()
        #expect(d.model.townRender?.sprites.contains { $0.spriteId.hasPrefix("l") } == true)
        for (y, mo, day, expected) in [(2026, 12, 19, false), (2026, 12, 20, true), (2026, 12, 31, true), (2027, 1, 6, true),
                                       (2027, 1, 7, false)] {
            d.clock.now = date(y, mo, day); d.model.refresh()
            #expect(d.model.decorationsShown == expected, "\(mo)-\(day)")
            #expect(standing(d.model).isEmpty == !expected, "\(mo)-\(day) sprites")
            #expect(d.model.snowShown, "the snow stays through all of it")
        }
    }

    @Test func theSwitchHidesThemAtOnceAndBringsThemBack() {
        defer { restoreSnowSwitch() }
        let d = town()
        d.clock.now = date(2026, 12, 24); d.model.refresh()
        #expect(standing(d.model).count == 7)
        let v = d.model.townVersion
        d.model.settings.snowInTown = false
        #expect(!d.model.decorationsShown && standing(d.model).isEmpty && d.model.townVersion > v)
        d.model.settings.snowInTown = true
        #expect(d.model.decorationsShown && standing(d.model).count == 7)
    }

    @Test func onlyTheDecorationsChangingNeverTellsTheSnowSink() {
        let d = town()
        var calls = 0
        d.model.snowSink = { _ in calls += 1 }
        d.clock.now = date(2026, 12, 19, 12); d.model.refresh()
        let v = d.model.townVersion
        d.clock.now = date(2026, 12, 20, 0, 5); d.model.refresh()
        #expect(d.model.decorationsShown && d.model.townVersion > v && calls == 0)
    }

    @Test func aDateChangeWaitsForTheEndOfANight() {
        let d = town()
        d.clock.now = date(2026, 12, 19, 22, 25); d.model.refresh(); d.model.startNight()
        d.clock.now = date(2026, 12, 20, 0, 1); d.model.refresh()
        #expect(!d.model.decorationsShown)
        d.clock.now = date(2026, 12, 20, 6, 31); d.model.refresh(); _ = d.model.confirm(code: "1234"); d.model.refresh()
        #expect(!d.model.decorationsShown)
        d.model.acknowledgeResult()
        #expect(d.model.decorationsShown && standing(d.model).count == 7)
    }

    @Test func theyAreNeverTappableNorReadByVoiceOverNorOnTheIsland() throws {
        let d = town()
        d.clock.now = date(2026, 12, 24); d.model.refresh()
        let render = try #require(d.model.townRender), snap = try #require(d.model.townSnapshot)
        for s in standing(d.model) {
            #expect(s.buildingIndex == nil && s.layer == .object)
            #expect(TownRender.buildingCandidates(at: s.position, in: render).allSatisfy { !ids.contains($0.spriteId) })
        }
        let plain = TownAccessibility.entries(snap, name: { _ in "b" })
        #expect(plain.count == snap.buildings.count && plain.count == 12)
        #expect(TownRender.island(render, town: snap).sprites.allSatisfy { !ids.contains($0.spriteId) })
    }

    @Test func theTownsOwnSpritesAreTheSameWithAndWithoutThem() {
        let d = town()
        d.clock.now = date(2026, 12, 19); d.model.refresh()
        let without = d.model.townRender?.sprites.filter { !ids.contains($0.spriteId) }
        d.clock.now = date(2026, 12, 24); d.model.refresh()
        #expect(d.model.townRender?.sprites.filter { !ids.contains($0.spriteId) } == without)
    }
}
