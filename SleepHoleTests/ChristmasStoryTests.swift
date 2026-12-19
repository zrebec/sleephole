import Foundation
import SleepCore
import SwiftData
import Testing
@testable import SleepHole

/// Build 15, step 15i (role B): one whole Christmas story with a `FakeClock`, the relaunch across the decoration edges
/// (19 -> 20 December, 6 -> 7 January) and the lists that must never show a seasonal sprite.
@MainActor @Suite(.serialized) struct ChristmasStoryTests {
    let sprites = SpriteLibrary.loadFromBundle()
    let cal = Calendar.current

    init() { AudioKeeper.muted = true; Lang.current = .en }

    func date(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: min))!
    }

    typealias Device = (model: AppModel, context: ModelContext, clock: FakeClock)

    func device(at now: Date) -> Device {
        let c = try! ModelContainer(for: NightRecord.self, UserProgress.self, CoinSpend.self, ScheduleChange.self,
                                    JokerRecord.self, BoxRecord.self,
                                    configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let clock = FakeClock(now)
        var s = AppSettings(); s.wakeCode = "1234"
        let model = AppModel(context: c.mainContext, catalog: sprites.catalog, clock: clock, settings: s, servicesEnabled: false,
                             defaults: UserDefaults(suiteName: "sleephole-story-\(UUID().uuidString)")!, calendar: cal)
        model.sync.firstReadDone = true
        return (model, c.mainContext, clock)
    }

    /// A complete night from the evening before `morning` (a day of `month`, 2026) to its on-time confirmation.
    func night(_ d: Device, month: Int = 12, morning: Int) {
        d.clock.now = date(2026, month, morning - 1, 22, 25); d.model.refresh(); d.model.startNight()
        d.clock.now = date(2026, month, morning, 6, 31); d.model.refresh(); _ = d.model.confirm(code: "1234")
        d.model.acknowledgeResult()
    }

    func xs(_ m: AppModel) -> Int { m.townRender?.sprites.filter { TownSeasonal.spriteIds.contains($0.spriteId) }.count ?? 0 }
    func giftCount(_ m: AppModel) -> Int { m.boxes().filter(Boxes.isGift).count }
    func boughtCount(_ m: AppModel) -> Int { m.boxes().filter { !Boxes.isGift($0) }.count }
    func giftCoins(_ m: AppModel) -> Int { m.boxes().filter(Boxes.isGift).reduce(0) { $0 + $1.payout } }

    func openGifts(_ d: Device, seeds: [UInt64]) -> [BoxPurchase] {
        seeds.compactMap { let g = d.model.openGift(seed: $0); d.model.openingParcel = nil; return g }
    }

    /// The offer's number and price must be what the shop would show with no gift in the book at all.
    func checkOrdinaryOffer(_ d: Device, number: Int, _ label: String) {
        guard case .available(let price, let n) = d.model.boxOffer() else { Issue.record("\(label): no parcel on offer"); return }
        #expect(n == number, "\(label) number")
        let unpriced = giftCoins(d.model)       // all gifts of this test lie in December
        #expect(price == BoxRules.price(balance: d.model.coins - unpriced, boxNumber: n), "\(label) price")
    }

    @Test func aWholeChristmasStory() {
        let d = device(at: date(2026, 12, 2))
        for m in 3...22 { night(d, morning: m) }                                          // 20 complete nights
        #expect(boughtCount(d.model) == 0 && giftCount(d.model) == 0)

        // 23 Dec: snow, decorations, the announcement – and no gift yet
        d.clock.now = date(2026, 12, 23, 12); d.model.refresh()
        #expect(d.model.snowShown && d.model.decorationsShown && xs(d.model) == 7)
        #expect(d.model.giftOffer() == .announced && d.model.giftsLeft == 0 && d.model.openGift() == nil && giftCount(d.model) == 0)
        night(d, morning: 24)                                                             // sleeps, confirms on 24 Dec

        // 24 Dec: two gifts, the third refused, the balance moves by exactly the prizes, then the ordinary parcel
        d.clock.now = date(2026, 12, 24, 12); d.model.refresh()
        #expect(d.model.giftOffer() == .available(left: 2) && d.model.giftsLeft == 2)
        checkOrdinaryOffer(d, number: 1, "24 Dec before")
        let coins0 = d.model.coins
        let opened = openGifts(d, seeds: [11, 12, 13])
        #expect(opened.count == 2 && opened.allSatisfy { $0.price == 0 })
        #expect(d.model.coins == coins0 + opened.reduce(0) { $0 + $1.payout })
        #expect(d.model.giftOffer() == .allOpened && d.model.giftsLeft == 0 && d.model.openGift() == nil)
        checkOrdinaryOffer(d, number: 1, "24 Dec after the gifts")
        let coins1 = d.model.coins
        let first = d.model.buyBox(seed: 21)
        #expect(first != nil && first!.price > 0 && d.model.coins == coins1 - first!.price + first!.payout)
        #expect(boughtCount(d.model) == 1 && giftCount(d.model) == 2)
        #expect(d.model.snowShown && d.model.decorationsShown && xs(d.model) == 7)
        night(d, morning: 25)                                                             // 24 -> 25

        // 25 Dec: two new gifts, the ordinary parcel is the second of the month
        d.clock.now = date(2026, 12, 25, 12); d.model.refresh()
        #expect(d.model.giftOffer() == .available(left: 2))
        checkOrdinaryOffer(d, number: 2, "25 Dec before")
        let coins2 = d.model.coins
        let opened2 = openGifts(d, seeds: [31, 32, 33])
        #expect(opened2.count == 2 && d.model.coins == coins2 + opened2.reduce(0) { $0 + $1.payout })
        #expect(giftCount(d.model) == 4 && d.model.openGift() == nil)
        checkOrdinaryOffer(d, number: 2, "25 Dec after the gifts")
        #expect(d.model.buyBox(seed: 41) != nil && boughtCount(d.model) == 2 && giftCount(d.model) == 4)

        // 26 Dec: the gift card is gone, the look stays
        d.clock.now = date(2026, 12, 26, 12); d.model.refresh()
        #expect(d.model.giftOffer() == .none && d.model.giftsLeft == 0 && d.model.openGift() == nil && giftCount(d.model) == 4)
        #expect(d.model.snowShown && d.model.decorationsShown && xs(d.model) == 7)
        #expect(!d.model.buddyLines(now: d.clock.now).contains { if case .gifts = $0 { true } else { false } })

        // 7 Jan: the decorations are gone, the snow stays; 1 Feb: green
        d.clock.now = date(2027, 1, 7, 12); d.model.refresh()
        #expect(d.model.snowShown && !d.model.decorationsShown && xs(d.model) == 0 && d.model.giftOffer() == .none)
        d.clock.now = date(2027, 1, 31, 23, 59); d.model.refresh()
        #expect(d.model.snowShown)
        d.clock.now = date(2027, 2, 1, 0, 1); d.model.refresh()
        #expect(!d.model.snowShown && !d.model.decorationsShown && xs(d.model) == 0)
        #expect(boughtCount(d.model) == 2 && giftCount(d.model) == 4)                      // nothing was lost on the way
    }

    // MARK: a relaunch across the decoration edges (15f)

    func store(_ now: Date) -> (container: ModelContainer, clock: FakeClock, defaults: UserDefaults) {
        let c = try! ModelContainer(for: NightRecord.self, UserProgress.self, CoinSpend.self, ScheduleChange.self,
                                    JokerRecord.self, BoxRecord.self,
                                    configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        return (c, FakeClock(now), UserDefaults(suiteName: "sleephole-story-\(UUID().uuidString)")!)
    }

    func open(_ s: (container: ModelContainer, clock: FakeClock, defaults: UserDefaults)) -> AppModel {
        var set = AppSettings(); set.wakeCode = "1234"
        let m = AppModel(context: s.container.mainContext, catalog: sprites.catalog, clock: s.clock, settings: set,
                         servicesEnabled: false, defaults: s.defaults, calendar: cal)
        m.sync.firstReadDone = true
        return m
    }

    @Test func aRelaunchAcrossTheStartOfTheDecorationsKeepsTheBareLookUntilTheResultIsClosed() {
        let s = store(date(2026, 12, 19, 22, 25))
        let first = open(s); first.refresh(); first.startNight()
        #expect(first.active != nil && !first.decorationsShown && first.snowShown)
        s.clock.now = date(2026, 12, 20, 0, 30)
        let second = open(s)
        #expect(second.active != nil && !second.decorationsShown && !second.appliedDateDecorated)
        s.clock.now = date(2026, 12, 20, 6, 31)
        let third = open(s); third.refresh()
        _ = third.confirm(code: "1234"); third.refresh()
        #expect(third.shownResult != nil && !third.decorationsShown)
        third.acknowledgeResult()
        #expect(third.decorationsShown && third.appliedDateDecorated)
    }

    @Test func aRelaunchAcrossTheEndOfTheDecorationsKeepsThemUntilTheResultIsClosed() {
        let s = store(date(2027, 1, 6, 22, 25))
        let first = open(s); first.refresh(); first.startNight()
        #expect(first.active != nil && first.decorationsShown)
        s.clock.now = date(2027, 1, 7, 0, 30)
        let second = open(s)
        #expect(second.active != nil && second.decorationsShown && second.appliedDateDecorated && second.snowShown)
        s.clock.now = date(2027, 1, 7, 6, 31)
        let third = open(s); third.refresh()
        _ = third.confirm(code: "1234"); third.refresh()
        #expect(third.shownResult != nil && third.decorationsShown)
        third.acknowledgeResult()
        #expect(!third.decorationsShown && !third.appliedDateDecorated && third.snowShown)
    }

    // MARK: the lists

    @Test func noListOfBuildingsOrCollectiblesEverNamesAChristmasSprite() {
        let seasonal = Set(TownSeasonal.spriteIds)
        let cat = sprites.catalog!
        for level in 0...4 { #expect(cat.buildable(level: level).allSatisfy { !seasonal.contains($0.id) }, "level \(level)") }
        for group in NextBuildingView.groups(cat) { #expect(group.entries.allSatisfy { !seasonal.contains($0.id) && !$0.id.hasPrefix("x-") }) }
        for ids in [BoxContents.postcardIds, BoxContents.decorationIds, BoxContents.accessoryIds, BoxContents.skyIds] {
            #expect(ids.allSatisfy { !seasonal.contains($0) && !$0.hasPrefix("x-") })
        }
        #expect(BoxContents.decorationIds.allSatisfy { BoxContents.sprite(of: $0).map { !seasonal.contains($0) } == true })
        // gifts won on both days: what the collection owns stays in the parcel catalogs
        let d = device(at: date(2026, 12, 24))
        _ = openGifts(d, seeds: [1, 2]); d.clock.now = date(2026, 12, 25, 12); _ = openGifts(d, seeds: [3, 4])
        #expect(Boxes.ownedInOrder(.decoration, boxes: d.model.boxes()).allSatisfy { !seasonal.contains($0) && BoxCatalog.ids(.decoration).contains($0) })
    }
}
