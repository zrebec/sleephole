import Foundation
import SleepCore
import SpriteKit
import Testing
import UIKit
@testable import SleepHole

@MainActor
struct SupportTests {
    let sprites = SpriteLibrary.loadFromBundle()

    @Test func spriteLibraryLoadsAndCaches() throws {
        let catalog = try #require(sprites.catalog)
        #expect(catalog.entries.count == 243)   // + the 20 new buildings of build 18
        let a = try #require(sprites.image(for: "l3-police"))
        #expect(sprites.image(for: "l3-police") === a)
        #expect(sprites.image(for: "nope") == nil)
        #expect(SpriteLibrary.loadFromBundle(Bundle(for: BundleToken.self)).catalog == nil)
    }

    @Test func privacyPolicyLinkIsPinned() {
        #expect(AppLinks.privacyPolicy.absoluteString == "https://zrebec.github.io/sleephole/privacy.html")
        #expect(AppLinks.privacyPolicy.scheme == "https")
    }

    @Test func everyAlarmSoundShipsInTheBundle() {
        for s in AppSettings.AlarmSound.allCases {
            #expect(Bundle.main.url(forResource: s.fileName, withExtension: nil) != nil, "\(s)")
            #expect(!s.title.isEmpty && !s.detail.isEmpty && s.rampSeconds >= 0 && s.id == s.rawValue)
        }
        #expect(AppSettings().alarmSound == .gentle)                          // owner's default
    }

    @Test func settingsRoundTripAndWakeCode() throws {
        var s = AppSettings()
        s.ambience = .silence
        s.schedule = Schedule(bedtime: TimeOfDay(21, 0), wake: TimeOfDay(4, 30))
        let back = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s))
        #expect(back == s)
        let code = AppSettings.randomCode()
        #expect(code.count == 4 && code.allSatisfy(\.isNumber))
    }

    @Test func ambienceIdsAndLegacyValues() throws {
        let dec = JSONDecoder()
        #expect(try dec.decode(AudioKeeper.Ambience.self, from: Data("\"Hnedý šum\"".utf8)) == .brownNoise)
        #expect(try dec.decode(AudioKeeper.Ambience.self, from: Data("\"Ticho\"".utf8)) == .silence)
        #expect(try dec.decode(AudioKeeper.Ambience.self, from: Data("\"rain\"".utf8)) == .rainTent)
        #expect(try dec.decode(AudioKeeper.Ambience.self, from: Data("\"???\"".utf8)) == .brownNoise)
        for a in AudioKeeper.Ambience.allCases { #expect(!a.title.isEmpty && !a.detail.isEmpty && a.id == a.rawValue) }
        // settings saved by an older build (no timer, Slovak ambience) still load
        let old = #"{"alarmSound":"alarm_ode","wakeCode":"0000","volume":0.16,"ambience":"Ticho","schedule":{"bedtime":{"hour":21,"minute":0},"wake":{"hour":4,"minute":30},"reminderOffsets":[30]}}"#
        let s = try dec.decode(AppSettings.self, from: Data(old.utf8))
        #expect(s.ambience == .silence && s.ambienceMinutes == nil && s.alarmSound == .ode)
        #expect(s.napPlan == nil && s.nap == .default)                   // no nap in old settings → default
        var withNap = s
        withNap.nap.minutes = 60
        #expect(try dec.decode(AppSettings.self, from: JSONEncoder().encode(withNap)).nap.minutes == 60)
        #expect(AppSettings.ambienceTimerOptions.contains(nil) && AppSettings.ambienceTimerOptions.contains(1))
        // appearance + sounds (phase UI-2): old settings → system theme, effects and voice on
        #expect(s.theme == .system && s.soundEffects && s.voice)
        var styled = s
        styled.theme = .dark
        styled.soundEffects = false
        styled.voice = false
        let back = try dec.decode(AppSettings.self, from: JSONEncoder().encode(styled))
        #expect(back.theme == .dark && !back.soundEffects && !back.voice)
        styled.voice = true
        #expect(styled.voiceOff == nil)                                  // "on" is stored as nothing
        #expect(AppTheme.dark.style == .dark && AppTheme.system.style == .unspecified && AppTheme.light.style == .light)
        for t in AppTheme.allCases { #expect(!t.title.isEmpty) }
    }

    @Test func nightRecordKeepsItsLog() {
        let w = Schedule().window(containing: Date(), calendar: .current)
        let r = NightRecord(window: w, buildingId: "l1-house-a-0", isDebug: false, setupGrace: 300)
        #expect(r.id == w.key.description && r.result == nil && !r.isFinalized)
        r.append(.started, at: w.bedtime)
        r.append(.confirmed, at: w.wake)
        #expect(r.log.events.count == 2 && r.startedAt == w.bedtime && r.confirmedAt == w.wake)
        #expect(r.rules.setupGrace == 300 && r.window == w)
        r.outcomeRaw = Outcome.complete.rawValue
        #expect(r.result?.outcome == .complete)
        let d = NightRecord(window: w, buildingId: "x", isDebug: true, setupGrace: 20)
        #expect(d.id.hasPrefix("debug-"))
        let b = NightRecord(window: w, buildingId: "x", isDebug: false, setupGrace: 300, idPrefix: "bonus")
        #expect(b.id.hasPrefix("bonus-"))
        let n = NightRecord(window: w, buildingId: "", isDebug: false, setupGrace: 120, isNap: true)
        #expect(n.id == "nap-\(w.key)" && n.window.earlyConfirmOverride == NapPlan.confirmLead(forLength: w.duration) && n.backup.isNap == true)
        #expect(NightRecord(backup: n.backup).isNap)
    }

    @Test func populationCountsHomesNotRuins() throws {
        let catalog = try #require(sprites.catalog)
        let k = NightKey("2026-10-01")!
        let town = TownBuilder.build(results: [
            NightResult(key: k, outcome: .complete, buildingId: "l1-house-a-0"),
            NightResult(key: k.adding(days: 1, calendar: .current), outcome: .ruins, buildingId: "l1-block-a-0"),
            NightResult(key: k.adding(days: 2, calendar: .current), outcome: .unfinished, buildingId: "l4-sky-a-0"),
        ], catalog: catalog)
        let people = TownStats.population(town)
        #expect(people == Population.total(town) && people >= 2 + 750 && people <= 14 + 2_000)   // house + half a sky tower, no ruin
        #expect([1, 2][safe: 5] == nil && [1, 2][safe: 1] == 2)
    }

    @Test func alphaLookup() throws {
        let img = try #require(sprites.image(for: "t-grass-a"))
        let cg = try #require(img.cgImage)
        #expect(img.alpha(atX: cg.width / 2, y: cg.height / 2) > 0.9)       // tile centre
        #expect(img.alpha(atX: 1, y: 1) < 0.1)                               // transparent corner
        #expect(img.alpha(atX: -1, y: 0) == 0)
    }

    @Test func probeLogPersistsAndExports() {
        let log = ProbeLog()
        log.clear()
        log.add("hello")
        #expect(ProbeLog().entries.last?.text == "hello")
        #expect(log.exportText.contains("hello"))
        log.clear()
        #expect(ProbeLog().entries.isEmpty)
    }

    @Test func alarmVolumeSettingsLoadFromOldFilesAndAreClamped() throws {
        let dec = JSONDecoder()
        // 13v: settings saved before the fields existed → 30 / 100 / by the melody
        let old = #"{"alarmSound":"alarm_gentle","wakeCode":"0000","volume":0.16,"ambience":"Ticho","schedule":{"bedtime":{"hour":21,"minute":0},"wake":{"hour":4,"minute":30},"reminderOffsets":[30]}}"#
        var s = try dec.decode(AppSettings.self, from: Data(old.utf8))
        #expect(s.alarmStartPercent == 30 && s.alarmEndPercent == 100 && s.alarmRiseSeconds == nil)
        #expect(s.effectiveRiseSeconds == AppSettings.AlarmSound.gentle.rampSeconds)      // 60: today's behaviour
        s.alarmSound = .digital
        #expect(s.effectiveRiseSeconds == 0)
        #expect(abs(s.alarmStartLevel - 0.3) < 1e-9 && s.alarmEndLevel == 1)
        // values off the grid read as the nearest allowed one; a rise time off the list reads as "by the melody"
        s.alarmStartPercentRaw = 35; s.alarmEndPercentRaw = 77; s.alarmRiseSecondsRaw = 20
        #expect(s.alarmStartPercent == 40 && s.alarmEndPercent == 80 && s.alarmRiseSeconds == nil)
        s.alarmRiseSeconds = 120
        #expect(s.alarmRiseSeconds == 120 && s.effectiveRiseSeconds == 120)
        s.alarmRiseSeconds = 90
        #expect(s.effectiveRiseSeconds == 90)
        // the end never goes below the start, either way round
        s.alarmEndPercentRaw = 20; s.alarmStartPercentRaw = 60
        #expect(s.alarmStartPercent == 20)
        s.alarmStartPercent = 50
        #expect(s.alarmEndPercent == 50)
        s.alarmEndPercent = 10
        #expect(s.alarmStartPercent == 10)
        // they survive a save / load round trip
        s.alarmStartPercent = 20; s.alarmEndPercent = 70
        let back = try dec.decode(AppSettings.self, from: JSONEncoder().encode(s))
        #expect(back.alarmStartPercent == 20 && back.alarmEndPercent == 70 && back.alarmRiseSeconds == 90)
        #expect(Fmt.percent(30).hasSuffix("%"))
    }
}

private final class BundleToken {}
