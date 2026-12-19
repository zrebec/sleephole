import Foundation
import Testing
@testable import SleepCore

/// Build 15, step 15i (role B): the owner's rule of 2026-12-18 – a gift never counts anywhere: not in the nine a month, not
/// in "Parcel N of 9 this month" (the NEXT parcel's number), not in a price – and the seasonal sprites never reach a list
/// of buildings or collectibles.
@Suite struct GiftNumbersTests {
    func key(_ s: String) -> NightKey { NightKey(s)! }
    func rec(_ id: String, _ night: String, price: Int, payout: Int = 0, at secs: TimeInterval = 0) -> BoxPurchase {
        BoxPurchase(id: id, at: Date(timeIntervalSince1970: 1_800_000_000 + secs), nightKey: key(night), price: price, seed: 1,
                    tableVersion: 1, prize: .coins, payout: payout)
    }
    func number(_ o: BoxOffer) -> Int? {
        switch o { case .available(_, let n), .notEnoughCoins(_, _, let n): n; default: nil }
    }

    /// The owner's real case: one parcel bought on 8 December, two gifts on 24 December -> the label shows "Parcel 2 of 9".
    @Test func oneBoughtParcelAndTwoGiftsShowParcelTwoOfNine() {
        let boxes = [rec("b", "2026-12-08", price: 450), rec("g1", "2026-12-24", price: 0, payout: 120, at: 1),
                     rec("g2", "2026-12-24", price: 0, payout: 40, at: 2)]
        let o = BoxRules.offer(today: key("2026-12-24"), todaysNight: .complete, boxes: boxes, balance: 5_000)
        #expect(number(o) == 2)
        #expect(Boxes.count(inMonthOf: key("2026-12-24"), boxes: boxes) == 1)
        // the ordinary parcel bought that day becomes the 2nd, and the gifts of the 25th still do not move it
        let after = boxes + [rec("b2", "2026-12-24", price: 500, at: 3), rec("g3", "2026-12-25", price: 0, at: 4)]
        #expect(Boxes.count(inMonthOf: key("2026-12-25"), boxes: after) == 2)
        #expect(number(BoxRules.offer(today: key("2026-12-25"), todaysNight: .complete, boxes: after, balance: 5_000)) == 3)
    }

    @Test func nineBoughtParcelsMakeTheMonthFullNoMatterTheGiftsAndEightDoNotEither() {
        let eight = (1...8).map { rec("b\($0)", "2026-12-\(String(format: "%02d", $0))", price: 400, at: TimeInterval($0)) }
        let gifts = [rec("g1", "2026-12-24", price: 0, at: 20), rec("g2", "2026-12-24", price: 0, at: 21),
                     rec("g3", "2026-12-25", price: 0, at: 22), rec("g4", "2026-12-25", price: 0, at: 23)]
        let o8 = BoxRules.offer(today: key("2026-12-26"), todaysNight: .complete, boxes: eight + gifts, balance: 100_000)
        #expect(number(o8) == 9, "eight bought + four gifts is still the 9th parcel, not a full month")
        let nine = eight + [rec("b9", "2026-12-20", price: 400, at: 9)]
        #expect(BoxRules.offer(today: key("2026-12-26"), todaysNight: .complete, boxes: nine + gifts, balance: 100_000) == .monthFull)
    }

    @Test func theGiftsOfDecemberDoNotTouchJanuary() {
        let boxes = [rec("g1", "2026-12-24", price: 0, payout: 300), rec("g2", "2026-12-25", price: 0, payout: 300)]
        let o = BoxRules.offer(today: key("2027-01-03"), todaysNight: .complete, boxes: boxes, balance: 2_000)
        #expect(number(o) == 1)
        #expect(Boxes.giftCoins(inMonthOf: key("2027-01-03"), boxes: boxes) == 0)
    }

    // MARK: the seasonal sprites never reach a list

    @Test func aChristmasSpriteIsNeverABuildingNorACollectible() throws {
        let catalog = try loadRealCatalog()
        let seasonal = Set(catalog.entries.filter { $0.kind == .seasonal }.map(\.id))
        #expect(seasonal.count == 7 && seasonal.allSatisfy { $0.hasPrefix("x-") })
        for level in 0...4 {
            #expect(catalog.buildable(level: level).allSatisfy { !seasonal.contains($0.id) && !$0.id.hasPrefix("x-") }, "level \(level)")
            #expect(BuildingPicker.candidates(level: level, catalog: catalog).allSatisfy { !seasonal.contains($0.id) }, "picker \(level)")
        }
        for kind in [CollectibleKind.postcard, .decoration, .accessory, .sky] {
            #expect(BoxCatalog.ids(kind).allSatisfy { !$0.hasPrefix("x-") && !seasonal.contains($0) })
        }
        // the parcel decorations map to town sprites that are not the seasonal ones
        for id in BoxCatalog.ids(.decoration) {
            let sprite = TownDecorations.spriteId(for: id)
            #expect(sprite != nil && !seasonal.contains(sprite!), "\(id)")
        }
    }
}
