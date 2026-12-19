import Foundation
import SleepCore
import SwiftUI
import Testing
import UIKit
@testable import SleepHole

/// Build 15, step 15i2: the fixes of the final review (the island's crane, the season calendar, the stale snowy cache).
@MainActor @Suite(.serialized) struct ReviewFixes15i2Tests {
    let helper = WinterTownTests()

    // F2: tonight's crane on the Today island is the summer picture in winter
    @Test func theIslandsCraneIsTheSummerPictureInWinter() {
        let sprites = SpriteLibrary.loadFromBundle()
        defer { sprites.snow = false }
        sprites.snow = true
        var differing = 0
        for frame in 0..<ConstructionSite.frames {
            let id = String(format: "o-crane-%02d", frame)
            let summer = sprites.image(for: id, language: .en, snow: false)?.pngData()
            let snowy = sprites.image(for: id, language: .en, snow: true)?.pngData()
            #expect(summer != nil)
            #expect(TownIslandView.craneImage(sprites, id)?.pngData() == summer)
            if snowy != summer { differing += 1; #expect(TownIslandView.craneImage(sprites, id)?.pngData() != snowy) }
        }
        #expect(differing >= 1, "at least one crane frame has a snowy twin that differs")
    }

    // F3: one prepared Gregorian calendar gives the same day as the per-call one, in two time zones, at the season edges
    @Test func theModelsSeasonDayMatchesTheCoreAcrossTheEdgesAndTimeZones() {
        for zone in ["Europe/Bratislava", "Pacific/Auckland"] {
            var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: zone)!
            let d = helper.device(at: Date(), calendar: cal)
            var g = Calendar(identifier: .gregorian); g.timeZone = cal.timeZone
            for (y, mo, day, h, mi) in [(2026, 11, 30, 23, 59), (2026, 12, 1, 0, 0), (2026, 12, 24, 0, 1), (2026, 12, 26, 23, 59),
                                        (2027, 1, 31, 23, 59), (2027, 2, 1, 0, 0), (2026, 12, 31, 23, 59), (2027, 1, 1, 0, 0)] {
                let now = cal.date(from: DateComponents(year: y, month: mo, day: day, hour: h, minute: mi))!
                d.clock.now = now
                #expect(d.model.seasonDay == Seasons.day(of: now, calendar: cal))
                #expect(Seasons.day(of: now, gregorian: g) == Seasons.day(of: now, calendar: cal))
                #expect(d.model.seasonDay == NightKey(year: y, month: mo, day: day))
            }
        }
    }

    // F4: a prepare that started before the season flipped must not put the old set back
    @Test func aPrepareThatStartedBeforeTheFlipLeavesNothingOfTheOldSetInMemory() async {
        let f = helper.bundleFolders
        let lib = SpriteLibrary(catalog: SpriteLibrary.loadFromBundle().catalog, folder: f.summer, loadError: nil, snowFolder: f.snow)
        let ids = (lib.catalog?.entries.map(\.id) ?? [])
        lib.snow = true
        let work = Task.detached { lib.prepare(ids: ids, language: .en, snow: true) }
        try? await Task.sleep(for: .milliseconds(5))
        lib.snow = false                              // the flip while the detached prepare may still run
        await work.value
        #expect(lib.cachedCount(snow: true) == (0, 0))
        // and the ordinary order still works: prepare, then flip to the same set
        lib.prepare(ids: Array(ids.prefix(3)), language: .en, snow: false)
        #expect(lib.cachedCount(snow: false).textures == 3)
    }
}
