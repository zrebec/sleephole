import Foundation
import Testing
@testable import SleepCore

/// Build 15, step 15c: the Christmas gifts – an ordinary `BoxPurchase` with `price == 0`.
@Suite struct GiftTests {
    func key(_ s: String) -> NightKey { NightKey(s)! }

    func bought(_ id: String, _ night: String, price: Int = 400, prize: BoxPrize = .coins, payout: Int = 0,
                at secs: TimeInterval = 0) -> BoxPurchase {
        BoxPurchase(id: id, at: Date(timeIntervalSince1970: 1_800_000_000 + secs), nightKey: key(night), price: price,
                    seed: 1, tableVersion: 1, prize: prize, payout: payout)
    }

    func gift(_ id: String, _ day: String, prize: BoxPrize = .coins, payout: Int = 0, at secs: TimeInterval = 0) -> BoxPurchase {
        bought(id, day, price: 0, prize: prize, payout: payout, at: secs)
    }

    func giftDraw(_ seed: UInt64, boxes: [BoxPurchase] = [], uses: [JokerUse] = [], day: String = "2026-12-24") -> BoxPurchase {
        BoxRules.giftPurchase(id: "g\(seed)", at: Date(timeIntervalSince1970: 1_800_000_000), nightKey: key(day), seed: seed,
                              boxes: boxes, uses: uses, calendar: bratislava)
    }

    func seed(for wanted: (BoxRoll) -> Bool, boxes: [BoxPurchase] = []) -> UInt64 {
        (0..<100_000).map(UInt64.init).first {
            wanted(BoxRules.draw(seed: $0, price: 400, nightKey: key("2026-12-24"), boxes: boxes, uses: [], calendar: bratislava).roll)
        }!
    }

    // MARK: the offer

    @Test func theOfferFollowsTheDayAndTheGiftsOpened() {
        func offer(_ day: String, _ boxes: [BoxPurchase] = []) -> BoxRules.GiftOffer {
            BoxRules.giftOffer(seasonDay: key(day), today: key(day), boxes: boxes)
        }
        #expect(offer("2026-12-19") == .none)
        for d in 20...23 { #expect(offer("2026-12-\(d)") == .announced) }
        #expect(offer("2026-12-24") == .available(left: 2))
        #expect(offer("2026-12-24", [gift("a", "2026-12-24")]) == .available(left: 1))
        #expect(offer("2026-12-24", [gift("a", "2026-12-24"), gift("b", "2026-12-24", at: 1)]) == .allOpened)
        // "today two, tomorrow two": the 24th's gifts do not count on the 25th
        let two = [gift("a", "2026-12-24"), gift("b", "2026-12-24", at: 1)]
        #expect(offer("2026-12-25", two) == .available(left: 2))
        #expect(offer("2026-12-25", two + [gift("c", "2026-12-25", at: 2)]) == .available(left: 1))
        #expect(offer("2026-12-26", two) == .none)
        #expect(offer("2027-12-24") == .none && offer("2025-12-24") == .none && offer("2027-12-22") == .none)
        // bought parcels never count as gifts
        #expect(offer("2026-12-24", [bought("x", "2026-12-24")]) == .available(left: 2))
        // gifts of other years and months in the list never count
        #expect(offer("2026-12-24", [gift("o1", "2025-12-24"), gift("o2", "2027-12-24"), gift("o3", "2026-11-24")]) == .available(left: 2))
        // never negative, even with a stray third gift
        #expect(offer("2026-12-24", two + [gift("z", "2026-12-24", at: 3)]) == .allOpened)
    }

    // MARK: the draw

    @Test func aGiftIsDrawnLikeA400ParcelAndStoredWithPriceZero() {
        for roll in [BoxRoll.coins(tenths: 5), .coins(tenths: 10), .coins(tenths: 20), .coins(tenths: 30), .luckyNight,
                     .collectible(.postcard), .joker(.bronze)] {
            let s = seed { $0 == roll }
            let g = giftDraw(s)
            let d = BoxRules.draw(seed: s, price: 400, nightKey: key("2026-12-24"), boxes: [], uses: [], calendar: bratislava)
            #expect(g.price == 0 && Boxes.isGift(g) && g.seed == s && g.nightKey == key("2026-12-24"))
            #expect(g.prize == d.prize && g.payout == d.payout && g.tableVersion == BoxRules.tableVersion)
            #expect(g.id == "g\(s)")
        }
        // the four coin prizes pay 200 / 400 / 800 / 1 200
        let coins = [(5, 200), (10, 400), (20, 800), (30, 1_200)].map { t, pay in
            (giftDraw(seed { $0 == .coins(tenths: t) }).payout, pay)
        }
        for (got, want) in coins { #expect(got == want) }
        #expect(BoxRules.giftNotionalPrice == 400 && BoxRules.giftNotionalPrice == BoxRules.floorPrice)
        #expect(!Boxes.isGift(bought("p", "2026-12-24")))
    }

    @Test func aDuplicateCollectibleAndAHeldJokerPayAHundred() {
        // a complete collection: every postcard owned → a duplicate pays 100
        let owned = BoxCatalog.ids(.postcard).enumerated().map {
            bought("p\($0.offset)", "2026-11-0\(1 + $0.offset % 9)", prize: .collectible(.postcard, id: $0.element), at: Double($0.offset))
        }
        let sp = seed(for: { $0 == .collectible(.postcard) }, boxes: owned)
        let dup = giftDraw(sp, boxes: owned)
        #expect(dup.payout == 100 && dup.price == 0)
        // a bronze joker already held → the gift's own joker converts into 100
        let heldBronze = bought("j", "2026-12-10", prize: .joker(.bronze))
        let sb = seed(for: { $0 == .joker(.bronze) }, boxes: [heldBronze])
        let conv = giftDraw(sb, boxes: [heldBronze])
        #expect(conv.prize == .joker(.bronze) && conv.payout == 100)
        #expect(Boxes.wonJoker(conv) == nil)
    }

    @Test func aGiftAddsExactlyItsPayoutToTheBalance() {
        let b = [bought("a", "2026-12-02", payout: 100)]
        let g = giftDraw(seed { $0 == .coins(tenths: 10) })
        #expect(g.payout == 400)
        #expect(Boxes.coinDelta(b + [g]) == Boxes.coinDelta(b) + 400)
        let item = giftDraw(seed { $0 == .collectible(.sky) })
        #expect(Boxes.coinDelta(b + [item]) == Boxes.coinDelta(b))
    }

    @Test func aPrizeSurvivesTheStoredForm() {
        for s in [UInt64(1), 7, 99, 12_345] {
            let g = giftDraw(s)
            #expect(BoxPrize(stored: g.prize.encoded) == g.prize)
        }
    }

    // MARK: a gift never touches the ordinary shop

    @Test(arguments: [0, 3, 8])
    func giftsLeaveTheShopAsItWas(boughtThisMonth: Int) {
        let real = (0..<boughtThisMonth).map { bought("b\($0)", "2026-12-\(String(format: "%02d", 2 + $0))", at: Double($0)) }
        let gifts2 = [gift("g1", "2026-12-24", at: 100), gift("g2", "2026-12-24", at: 101)]
        let gifts4 = gifts2 + [gift("g3", "2026-12-25", at: 102), gift("g4", "2026-12-25", at: 103)]
        let today = key("2026-12-25")
        for g in [gifts2, gifts4] {
            #expect(Boxes.count(inMonthOf: today, boxes: real + g) == boughtThisMonth)
            for balance in [0, 500, 2_000, 5_000] {
                #expect(BoxRules.offer(today: today, todaysNight: .complete, boxes: real + g, balance: balance)
                        == BoxRules.offer(today: today, todaysNight: .complete, boxes: real, balance: balance), "\(balance)")
            }
        }
        #expect(!Boxes.bought(on: key("2026-12-24"), boxes: gifts2) && !Boxes.bought(on: key("2026-12-25"), boxes: gifts4))
        #expect(Boxes.gifts(on: key("2026-12-24"), boxes: gifts4) == 2 && Boxes.gifts(on: key("2026-12-25"), boxes: gifts4) == 2)
        #expect(Boxes.gifts(on: key("2026-12-26"), boxes: gifts4) == 0)
        // an ordinary parcel the same day still counts as bought, with gifts around it
        #expect(Boxes.bought(on: today, boxes: gifts4 + [bought("x", "2026-12-25")]))
    }

    @Test func aGiftNeverBlocksTheDaysOrdinaryParcel() {
        let two = [gift("g1", "2026-12-25"), gift("g2", "2026-12-25", at: 1)]
        let o = BoxRules.offer(today: key("2026-12-25"), todaysNight: .complete, boxes: two, balance: 1_000)
        if case .available(let price, let n) = o { #expect(price == 400 && n == 1) } else { Issue.record("\(o)") }
    }

    @Test func onlyGiftsKeepTheFirstEverExemption() {
        // balance 400: the first-ever parcel (price 400) is affordable without the reserve; a later one is not
        let gifts = [gift("g1", "2026-12-24"), gift("g2", "2026-12-24", at: 1)]
        let withGifts = BoxRules.offer(today: key("2026-12-26"), todaysNight: .complete, boxes: gifts, balance: 400)
        #expect(withGifts == .available(price: 400, boxNumber: 1))
        let withBought = BoxRules.offer(today: key("2026-12-26"), todaysNight: .complete,
                                        boxes: [bought("b", "2026-12-20")], balance: 400)
        if case .notEnoughCoins = withBought {} else { Issue.record("\(withBought)") }
        // once a parcel was really bought, gifts before it change nothing
        let both = BoxRules.offer(today: key("2026-12-26"), todaysNight: .complete,
                                  boxes: gifts + [bought("b", "2026-12-20")], balance: 400)
        #expect(both == withBought)
    }

    // MARK: what a gift gives

    @Test func aJokerFromAGiftIsValidToTheEndOfJanuary() {
        let g = gift("j", "2026-12-24", prize: .joker(.bronze))
        #expect(Boxes.wonJoker(g) == .bronze)
        #expect(Boxes.expiry(of: g, calendar: bratislava) == key("2027-01-31"))
        #expect(Boxes.heldJokers(boxes: [g], uses: [], at: key("2026-12-25"), calendar: bratislava)[.bronze]?.id == "j")
        #expect(Boxes.heldJokers(boxes: [g], uses: [], at: key("2027-01-31"), calendar: bratislava)[.bronze]?.id == "j")
        #expect(Boxes.heldJokers(boxes: [g], uses: [], at: key("2027-02-01"), calendar: bratislava).isEmpty)
        #expect(Boxes.heldJokers(boxes: [g], uses: [], at: key("2026-12-24"), calendar: bratislava).isEmpty)
    }

    @Test func aLuckyNightFromAGiftDoublesTheNextCompleteNightInOrder() {
        let n = (0..<5).map {
            NightResult(key: key("2026-12-23").adding(days: $0, calendar: bratislava), outcome: .complete, buildingId: "x",
                        pauses: 0, calmHours: 2, calmHoursTotal: 2)
        }
        let plain = Economy.ledger(n, calendar: bratislava)
        let lucky = gift("L", "2026-12-24", prize: .luckyNight)
        let boughtLucky = bought("B", "2026-12-24", prize: .luckyNight, at: 5)
        let l = Economy.ledger(n, calendar: bratislava, boxes: [lucky])
        #expect(l[1].luckyBonus == 0 && l[2].luckyBonus == plain[2].coins && l[3].luckyBonus == 0)
        // first in first out with a bought one: the gift (earlier) doubles the 25th, the bought one the 26th
        let two = Economy.ledger(n, calendar: bratislava, boxes: [boughtLucky, lucky])
        #expect(two[2].luckyBonus == plain[2].coins && two[3].luckyBonus == plain[3].coins && two[4].luckyBonus == 0)
    }

    @Test func theSeasonDayAndTheRecordDayAreSeparate() {
        var buddhist = Calendar(identifier: .buddhist); buddhist.timeZone = TimeZone(identifier: "UTC")!
        let noon = ISO8601DateFormatter().date(from: "2026-12-24T12:00:00Z")!
        let season = Seasons.day(of: noon, calendar: buddhist)
        let record = NightKey(date: noon, calendar: buddhist)
        #expect(season == NightKey(year: 2026, month: 12, day: 24) && record.year == 2569)
        #expect(BoxRules.giftOffer(seasonDay: season, today: record, boxes: []) == .available(left: 2))
        let one = BoxPurchase(id: "a", at: noon, nightKey: record, price: 0, seed: 1, tableVersion: BoxRules.tableVersion,
                              prize: .coins, payout: 0)
        #expect(BoxRules.giftOffer(seasonDay: season, today: record, boxes: [one]) == .available(left: 1))
        for id in [Calendar.Identifier.japanese, .islamicUmmAlQura, .persian, .hebrew, .republicOfChina] {
            var c = Calendar(identifier: id); c.timeZone = TimeZone(identifier: "UTC")!
            #expect(Seasons.day(of: noon, calendar: c) == NightKey(year: 2026, month: 12, day: 24))
        }
    }
}
