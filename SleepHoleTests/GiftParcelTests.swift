import Foundation
import Observation
import SleepCore
import SwiftData
import Testing
@testable import SleepHole

/// Build 15, step 15g: the Christmas gift parcels (24 and 25 December 2026) in the app – the season day, the offer, opening,
/// storing under the device's record key, the Debug switch, backup / sync and the lists.
private final class GiftChangeFlag: @unchecked Sendable { var on = false }

@MainActor @Suite(.serialized) struct GiftParcelTests {
    let sprites = SpriteLibrary.loadFromBundle()
    let cal = Calendar.current

    init() { AudioKeeper.muted = true; Lang.current = .en }

    func date(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: min))!
    }

    func device(at now: Date, calendar: Calendar = .current) -> (model: AppModel, context: ModelContext, clock: FakeClock) {
        let c = try! ModelContainer(for: NightRecord.self, UserProgress.self, CoinSpend.self, ScheduleChange.self,
                                    JokerRecord.self, BoxRecord.self,
                                    configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let clock = FakeClock(now)
        var s = AppSettings(); s.wakeCode = "1234"
        let defaults = UserDefaults(suiteName: "sleephole-gift-\(UUID().uuidString)")!
        let model = AppModel(context: c.mainContext, catalog: sprites.catalog, clock: clock, settings: s,
                             servicesEnabled: false, defaults: defaults, calendar: calendar)
        model.sync.firstReadDone = true
        return (model, c.mainContext, clock)
    }

    /// A real night that starts on the evening before `morning` of December 2026 and is confirmed on time (complete).
    /// Leaves the clock at the confirmation.
    func night(_ d: (model: AppModel, context: ModelContext, clock: FakeClock), morning: Int) {
        d.clock.now = date(2026, 12, morning - 1, 22, 25); d.model.refresh(); d.model.startNight()
        d.clock.now = date(2026, 12, morning, 6, 31); d.model.refresh(); _ = d.model.confirm(code: "1234")
        d.model.acknowledgeResult()
    }

    /// The first seed (from 1 up) whose gift draw matches – the draw is deterministic.
    func seed(where match: (BoxDraw) -> Bool) -> UInt64 {
        let day = NightKey(year: 2026, month: 12, day: 24)
        for s in 1...50_000 {
            let d = BoxRules.draw(seed: UInt64(s), price: BoxRules.giftNotionalPrice, nightKey: day, boxes: [], uses: [], calendar: cal)
            if match(d) { return UInt64(s) }
        }
        fatalError("no seed found")
    }

    /// Opens a gift and closes its opening, like the player does (the model keeps `openingParcel` until the cover is closed).
    @discardableResult
    func open(_ m: AppModel, seed: UInt64? = nil) -> BoxPurchase? {
        let g = m.openGift(seed: seed)
        m.openingParcel = nil
        return g
    }

    // MARK: the season day

    @Test func theSeasonDayIsTheGregorianDate() {
        let d = device(at: date(2026, 12, 24, 15))
        #expect(d.model.seasonDay == NightKey(year: 2026, month: 12, day: 24))
        d.clock.now = date(2027, 1, 31, 23, 59)
        #expect(d.model.seasonDay == NightKey(year: 2027, month: 1, day: 31))
    }

    @Test func aBuddhistCalendarStillGivesTheGregorianSeasonDay() {
        let d = device(at: date(2026, 12, 24, 15), calendar: Calendar(identifier: .buddhist))
        #expect(d.model.boxDay.year == 2569)
        #expect(d.model.seasonDay == NightKey(year: 2026, month: 12, day: 24))
    }

    @Test func theLaunchArgumentSeasonDateWins() {
        #expect(AppModel.launchSeasonDate(args: ["-seasonDate", "2026-12-21"]) == NightKey(year: 2026, month: 12, day: 21))
        #expect(AppModel.launchSeasonDate(args: ["-seasonDate", "nope"]) == nil)
        #expect(AppModel.launchSeasonDate(args: ["-seasonDate", "2026-13-01"]) == nil)
        #expect(AppModel.launchSeasonDate(args: []) == nil)
        let d = device(at: date(2026, 10, 3))
        d.model.seasonDateOverride = NightKey(year: 2026, month: 12, day: 24)
        #expect(d.model.seasonDay == NightKey(year: 2026, month: 12, day: 24))
        #expect(d.model.giftOffer() == .available(left: 2))
        #expect(d.model.boxDay == NightKey(year: 2026, month: 10, day: 3))           // the record day is still the real one
    }

    // MARK: the offer and the opening

    @Test func theDaysAroundChristmas() {
        let d = device(at: date(2026, 12, 23))
        #expect(d.model.giftOffer() == .announced)
        #expect(d.model.openGift() == nil && d.model.boxes().isEmpty && d.model.openingParcel == nil)
        d.clock.now = date(2026, 12, 24, 9)
        #expect(d.model.giftOffer() == .available(left: 2))
        #expect(open(d.model) != nil && d.model.giftOffer() == .available(left: 1))
        #expect(open(d.model) != nil && d.model.giftOffer() == .allOpened)
        #expect(d.model.openGift() == nil && d.model.boxes().count == 2)              // the third writes nothing
        d.clock.now = date(2026, 12, 25, 9)
        #expect(d.model.giftOffer() == .available(left: 2))
        #expect(open(d.model) != nil && open(d.model) != nil && d.model.openGift() == nil)
        #expect(d.model.boxes().count == 4)
        d.clock.now = date(2026, 12, 26, 9)
        #expect(d.model.giftOffer() == .none && d.model.openGift() == nil)
        d.clock.now = date(2027, 12, 24, 9)
        #expect(d.model.giftOffer() == .none && d.model.openGift() == nil && d.model.boxes().count == 4)
    }

    @Test func midnightGivesTwoNewGiftsNotThree() {
        let d = device(at: date(2026, 12, 24, 23, 59))
        #expect(open(d.model) != nil && d.model.giftOffer() == .available(left: 1))
        d.clock.now = date(2026, 12, 25, 0, 0)
        #expect(d.model.giftOffer() == .available(left: 2))
    }

    @Test func aGiftIsStoredUnderTheDeviceKeyOnABuddhistCalendar() {
        let d = device(at: date(2026, 12, 24, 12), calendar: Calendar(identifier: .buddhist))
        #expect(d.model.giftOffer() == .available(left: 2))
        let first = open(d.model)
        #expect(first?.nightKey.year == 2569 && first?.nightKey == d.model.boxDay)
        #expect(d.model.giftOffer() == .available(left: 1))
        #expect(open(d.model) != nil && d.model.giftOffer() == .allOpened && d.model.giftsLeft == 0)
        #expect(d.model.boxes().allSatisfy { $0.nightKey.year == 2569 })
    }

    @Test func aJokerWonFromAGiftIsHeldTheNextDayOnABuddhistCalendar() {
        let joker = seed { if case .joker(.bronze) = $0.prize { true } else { false } }
        let d = device(at: date(2026, 12, 24, 12), calendar: Calendar(identifier: .buddhist))
        let gift = open(d.model, seed: joker)
        #expect(gift?.price == 0 && gift?.nightKey.year == 2569)
        d.clock.now = date(2026, 12, 25, 12); d.model.refresh()
        #expect(d.model.heldBoxJokers().map(\.id) == [gift!.id])
    }

    @Test func theDebugSwitchMakesAnyDayAGiftDayForTheGiftRuleOnly() {
        let d = device(at: date(2026, 10, 10, 12))
        #expect(d.model.giftOffer() == .none && d.model.openGift() == nil)
        d.model.giftDayOverride = true
        let season = d.model.seasonDay
        #expect(d.model.giftOffer() == .available(left: 2))
        #expect(d.model.giftsLeft == 2)
        let g = open(d.model)
        #expect(g?.nightKey == NightKey(year: 2026, month: 10, day: 10))               // the real record day
        #expect(d.model.giftsLeft == 1)
        #expect(d.model.seasonDay == season && !Seasons.snow(on: d.model.seasonDay))   // the snow keeps the real day
        d.model.giftDayOverride = false
        #expect(d.model.giftOffer() == .none && d.model.giftsLeft == 0)
    }

    @Test func theCatMentionsTheGiftsOnlyWhileSomeAreLeft() {
        let d = device(at: date(2026, 12, 24, 12))
        func giftLine() -> BuddyLine? { d.model.buddyLines(now: d.clock.now).first { if case .gifts = $0 { true } else { false } } }
        #expect(d.model.buddyLines(now: d.clock.now).contains(.merryChristmas))
        #expect(giftLine() == .gifts(left: 2))
        _ = open(d.model)
        #expect(giftLine() == .gifts(left: 1))
        _ = open(d.model)
        #expect(giftLine() == nil && d.model.giftsLeft == 0)
        // the Debug day switch makes the line appear like a real gift day
        let e = device(at: date(2026, 10, 10, 12))
        #expect(!e.model.buddyLines(now: e.clock.now).contains { if case .gifts = $0 { true } else { false } })
        e.model.giftDayOverride = true
        #expect(e.model.buddyLines(now: e.clock.now).contains(.gifts(left: 2)))
        // -seasonDate moves the season lines
        let f = device(at: date(2026, 10, 10, 12))
        f.model.seasonDateOverride = NightKey(year: 2026, month: 12, day: 25)
        #expect(f.model.buddyLines(now: f.clock.now).contains(.merryChristmas))
    }

    @Test func everyGiftIsFreeAndPaysExactlyItsPayout() {
        let kinds: [(BoxDraw) -> Bool] = [
            { $0.prize == .coins && $0.payout > 0 },                                   // a coin prize
            { if case .collectible(.postcard, _) = $0.prize { true } else { false } }, // a collectible
            { $0.prize == .luckyNight },
        ]
        for match in kinds {
            let d = device(at: date(2026, 12, 24, 12))
            let before = d.model.coins
            let g = d.model.openGift(seed: seed(where: match))
            #expect(g?.price == 0 && g?.nightKey == NightKey(year: 2026, month: 12, day: 24) && g?.at == d.clock.now)
            #expect(d.model.coins == before + (g?.payout ?? -1))
            #expect(Boxes.isGift(g!) && d.model.openingParcel?.id == g?.id)
        }
        // a duplicate: own the whole collection first, then the next gift pays the quarter back
        let d = device(at: date(2026, 12, 24, 12))
        let owned = BoxCatalog.ids(.postcard).enumerated().map { i, id in
            BoxPurchase(id: "own\(i)", at: date(2026, 11, 1, 8, i), nightKey: NightKey(year: 2026, month: 11, day: 1 + i % 28),
                        price: 0, seed: 1, tableVersion: BoxRules.tableVersion, prize: .collectible(.postcard, id: id), payout: 0)
        }
        for b in owned { d.context.insert(BoxRecord(b)) }
        try? d.context.save()
        let before = d.model.coins
        let dupSeed = seed { if case .collectible(.postcard, _) = $0.prize { true } else { false } }
        let dup = d.model.openGift(seed: dupSeed)
        #expect(before == 0)
        #expect(dup?.price == 0 && (dup?.payout ?? 0) > 0 && d.model.coins == before + dup!.payout)
    }

    @Test func aDecorationWonFromAGiftStandsInTheTown() {
        let deco = seed { if case .collectible(.decoration, _) = $0.prize { true } else { false } }
        let d = device(at: date(2026, 12, 24, 12))
        guard case .collectible(_, let id)? = d.model.openGift(seed: deco)?.prize,
              let sprite = TownDecorations.spriteId(for: id) else { Issue.record("no decoration won"); return }
        #expect(d.model.townRender?.sprites.contains { $0.spriteId == sprite } == true)
    }

    // MARK: the ordinary parcel is untouched

    @Test func theOrdinaryParcelDoesNotNoticeTheGifts() {
        let d = device(at: date(2026, 12, 19))
        for m in 20...24 { night(d, morning: m) }
        d.clock.now = date(2026, 12, 24, 12); d.model.refresh()
        let calm = seed { if case .collectible(.postcard, _) = $0.prize { true } else { false } }
        let before = d.model.boxOffer()
        guard case .available = before else { Issue.record("no parcel on offer: \(before)"); return }
        #expect(open(d.model, seed: calm) != nil && open(d.model, seed: calm &+ 1) != nil)
        #expect(d.model.boxOffer() == before)                                          // the same case, number and price
        #expect(d.model.todaysBox() == nil)
        let bought = d.model.buyBox()
        #expect(bought != nil && bought?.price != 0)
        #expect(d.model.todaysBox()?.id == bought?.id)                                 // never a gift
        #expect(d.model.boxes().filter { !Boxes.isGift($0) }.count == 1)
    }

    /// Owner 2026-12-18: a gift – whatever it pays – changes neither the number nor the price of the ordinary parcel; its coins
    /// can still pay for it.
    @Test func aCoinGiftChangesNeitherTheNumberNorThePriceOfTheOrdinaryParcel() {
        let d = device(at: date(2026, 12, 19))
        for m in 20...24 { night(d, morning: m) }
        // a rich player: a negative spend lifts the balance so that the ordinary price (20 % of it) is far above the 400 floor
        d.context.insert(CoinSpend(at: date(2026, 12, 19), amount: -6_000, reason: "test-balance")); try? d.context.save()
        d.clock.now = date(2026, 12, 24, 12); d.model.refresh()
        let before = d.model.boxOffer()
        guard case .available(let price, _) = before else { Issue.record("no parcel on offer: \(before)"); return }
        #expect(price > BoxRules.floorPrice)                                           // the gift's coins would show as a dearer price
        let coinsBefore = d.model.coins
        let gift = open(d.model, seed: seed { $0.prize == .coins && $0.payout > 0 })
        #expect((gift?.payout ?? 0) > 0 && d.model.coins == coinsBefore + (gift?.payout ?? 0))
        #expect(d.model.boxOffer() == before)                                          // the same case, price and number
        let coinsMid = d.model.coins
        let bought = d.model.buyBox(seed: 5)
        #expect(bought?.price == price && d.model.coins == coinsMid - price + (bought?.payout ?? 0))
    }

    @Test func onlyGiftsInTheListDoNotMakeTheFirstBoughtParcelNotFirst() {
        let d = device(at: date(2026, 12, 19))
        for m in 20...24 { night(d, morning: m) }
        d.clock.now = date(2026, 12, 24, 12); d.model.refresh()
        let withoutGifts = d.model.boxOffer()
        // two gifts with fixed prizes that pay nothing (postcards), so the balance – and the price – cannot move
        let ids = BoxCatalog.ids(.postcard)
        for (i, id) in ids.prefix(2).enumerated() {
            let g = BoxPurchase(id: "gift\(i)", at: date(2026, 12, 24, 12, i), nightKey: d.model.boxDay, price: 0, seed: 1,
                                tableVersion: BoxRules.tableVersion, prize: .collectible(.postcard, id: id), payout: 0)
            d.context.insert(BoxRecord(g))
        }
        try? d.context.save()
        #expect(d.model.boxes().count == 2 && d.model.boxes().allSatisfy(Boxes.isGift))
        #expect(d.model.boxOffer() == withoutGifts)
        // the offer is the first-ever one: with gifts only no joker reserve is asked, so the exemption applies in the core too
        #expect(!d.model.boxes().contains { !Boxes.isGift($0) })
        guard case .available(let price, let number) = d.model.boxOffer() else { Issue.record("no parcel on offer"); return }
        #expect(number == 1)
        let bought = d.model.buyBox(seed: 5)
        #expect(bought?.price == price && d.model.boxes().filter { !Boxes.isGift($0) }.count == 1)
    }

    @Test func aNewInstallOpensItsTwoGifts() {
        let d = device(at: date(2026, 12, 24, 20))
        #expect(d.model.coins == 0 && d.model.boxes().isEmpty)
        #expect(open(d.model) != nil && open(d.model) != nil && d.model.openGift() == nil)
        #expect(d.model.boxes().count == 2)
    }

    // MARK: a running night

    @Test func duringANightTheGiftsWaitAndComeBack() {
        let d = device(at: date(2026, 12, 24, 12))
        d.clock.now = date(2026, 12, 24, 22, 25); d.model.refresh(); d.model.startNight()
        #expect(d.model.active != nil)
        #expect(d.model.giftOffer() == .none && d.model.giftsLeft == 0 && d.model.openGift() == nil && d.model.boxes().isEmpty)
        d.clock.now = date(2026, 12, 25, 6, 31); d.model.refresh(); _ = d.model.confirm(code: "1234")
        d.model.acknowledgeResult()
        d.clock.now = date(2026, 12, 25, 12); d.model.refresh()
        #expect(d.model.giftOffer() == .available(left: 2) && d.model.giftsLeft == 2)
    }

    @Test func duringANapTheGiftsWaitToo() {
        let d = device(at: date(2026, 12, 24, 13, 30))
        d.model.startNap()
        #expect(d.model.active != nil)
        #expect(d.model.giftOffer() == .none && d.model.openGift() == nil)
        d.model.abandonNight()
        d.model.acknowledgeResult()
        #expect(d.model.giftOffer() == .available(left: 2))
    }

    @Test func giftsLeftCountsDownAndIsZeroOutsideTheGiftDays() {
        let d = device(at: date(2026, 12, 24, 12))
        #expect(d.model.giftsLeft == 2)
        open(d.model); #expect(d.model.giftsLeft == 1)
        open(d.model); #expect(d.model.giftsLeft == 0)
        d.clock.now = date(2026, 12, 22); #expect(d.model.giftsLeft == 0)              // announced only
        d.clock.now = date(2026, 12, 27); #expect(d.model.giftsLeft == 0)
    }

    // MARK: backup, sync, the list

    func giftRecord(_ id: String, day: String = "2026-12-24") -> BoxPurchase {
        BoxPurchase(id: id, at: date(2026, 12, 24, 12), nightKey: NightKey(day)!, price: 0, seed: 7,
                    tableVersion: BoxRules.tableVersion, prize: .coins, payout: 200)
    }

    @Test func aBackupAndASyncKeepGiftsAsGifts() throws {
        let a = device(at: date(2026, 12, 24, 13))
        a.context.insert(BoxRecord(giftRecord("g1"))); try a.context.save()
        let b = device(at: date(2026, 12, 24, 13))
        try b.model.restore(try BackupFile.decode(try a.model.makeBackup().encoded()))
        #expect(b.model.boxes().count == 1 && Boxes.isGift(b.model.boxes()[0]) && b.model.giftsLeft == 1)
        // the same gift on two devices is one gift; a second device's other gift is added
        let c = device(at: date(2026, 12, 24, 13))
        c.context.insert(BoxRecord(giftRecord("g1"))); c.context.insert(BoxRecord(giftRecord("g2"))); try c.context.save()
        #expect(try a.model.mergeSync([c.model.makeSyncFile()]))
        #expect(Set(a.model.boxes().map(\.id)) == ["g1", "g2"] && a.model.boxes().allSatisfy(Boxes.isGift))
        #expect(a.model.giftOffer() == .allOpened)
        // a backup file without boxes restores as before
        var old = a.model.makeBackup(); old.boxes = nil
        try a.model.restore(old)
        #expect(a.model.boxes().isEmpty)
    }

    @Test func theParcelListShowsAGiftAndTheSumsStayRight() {
        let gift = giftRecord("g1")
        let bought = BoxPurchase(id: "b1", at: date(2026, 12, 20, 8), nightKey: NightKey("2026-12-20")!, price: 400, seed: 1,
                                 tableVersion: BoxRules.tableVersion, prize: .coins, payout: 200)
        let list = BoughtParcels([bought, gift])
        #expect(list.newestFirst.first?.id == "g1")
        #expect(list.spent == 400 && list.back == 400)                                 // a gift costs 0 and its coins count as back
        #expect(L("Gift") == "Gift")
        Lang.current = .sk
        #expect(L("Gift") == "Darček" && L("Christmas gift") == "Vianočný darček")
        Lang.current = .cs
        #expect(L("Gift") == "Dárek" && L("Open a gift") == "Otevřít dárek")
        Lang.current = .en
    }

    @Test func theOfferIsObservedAcrossMidnight() {
        let d = device(at: date(2026, 12, 23, 23, 59))
        d.model.refresh()
        let changed = GiftChangeFlag()
        withObservationTracking { _ = d.model.giftOffer() } onChange: { changed.on = true }
        d.clock.now = date(2026, 12, 24, 0, 1); d.model.refresh()
        #expect(changed.on)
        #expect(d.model.giftOffer() == .available(left: 2))
    }

    @Test func aSecondOpeningWhileTheFirstIsShownWritesNothing() {
        let d = device(at: date(2026, 12, 24, 12))
        #expect(d.model.openGift() != nil && d.model.openingParcel != nil)
        #expect(d.model.openGift() == nil && d.model.boxes().count == 1)
        d.model.openingParcel = nil
        #expect(d.model.openGift() != nil && d.model.boxes().count == 2)
    }

    @Test func theEarlyReturnGivesTheSameOfferAsTheCoreEveryDay() {
        for day in [19, 20, 21, 22, 23, 24, 25, 26, 27] {
            let d = device(at: date(2026, 12, day, 12))
            #expect(d.model.giftOffer() == BoxRules.giftOffer(seasonDay: d.model.seasonDay, today: d.model.boxDay, boxes: d.model.boxes()), "day \(day)")
            if day == 24 || day == 25 {
                open(d.model)
                #expect(d.model.giftOffer() == BoxRules.giftOffer(seasonDay: d.model.seasonDay, today: d.model.boxDay, boxes: d.model.boxes()))
            }
        }
        let d = device(at: date(2026, 10, 10, 12))
        #expect(d.model.giftOffer() == BoxRules.giftOffer(seasonDay: d.model.seasonDay, today: d.model.boxDay, boxes: d.model.boxes()))
        #expect(d.model.giftOffer() == .none)
    }

    @Test func theDebugSwitchIsStoredInTheDefaults() {
        let d = device(at: date(2026, 10, 10, 12))
        #expect(!d.model.devGiftDay)
        d.model.devGiftDay = true
        #expect(d.model.devGiftDay && d.model.giftOffer() == .available(left: 2))
        d.model.devGiftDay = false
        #expect(!d.model.devGiftDay && d.model.giftOffer() == .none)
    }

    @Test func aNightEndingOnTheGiftDayBringsTheGiftsBack() {
        let d = device(at: date(2026, 12, 23, 12))
        night(d, morning: 24)
        d.clock.now = date(2026, 12, 24, 9); d.model.refresh()
        #expect(d.model.giftOffer() == .available(left: 2))
    }
}
