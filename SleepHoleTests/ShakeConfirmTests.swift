import Foundation
import SleepCore
import SwiftData
import Testing
import UIKit
@testable import SleepHole

/// 17a (B48): the app's own shake recognition listens in the open app, from the wake time while getting up can be
/// confirmed (17f, owner 2026-12-30), and confirms through `confirm()`.
@MainActor
struct ShakeConfirmTests {
    let base = SystemAlarmTests()

    final class Feed {
        var handler: (@MainActor (ShakeSample) -> Void)?
        var starts = 0
        var stops = 0
    }

    /// Bedtime 22:30, wake 6:30, a fake system alarm and a fake sensor.
    func rig(at now: Date? = nil, strict: Bool = false, context: (app: String, locked: Bool) = (app: "fg", locked: false))
        async -> (SystemAlarmTests.Harness, Feed) {
        let h = await base.harness(consent: .allowed, at: now ?? base.date(5, 12))
        h.model.settings.strictMode = strict
        let feed = Feed()
        h.model.shakeListening.motion.source = { handler in
            feed.handler = handler; feed.starts += 1
            return { feed.stops += 1 }
        }
        h.model.shakeListening.context = { context }
        return (h, feed)
    }

    func night(_ h: SystemAlarmTests.Harness) async -> NightRecord {
        await base.startTonight(h)
        return h.model.active!
    }

    func at(_ h: SystemAlarmTests.Harness, _ date: Date) {
        h.clock.now = date
        h.model.refresh()
    }

    /// A vigorous shake (4 Hz, 1.8 g, 2 s), or the part of it in `samples`.
    func shake(_ feed: Feed, at t0: Double = 100, samples: Range<Int> = 0..<100) {
        for i in samples {
            let t = Double(i) / 50
            feed.handler?(ShakeSample(t: t0 + t, x: 1.8 * sin(2 * .pi * 4 * t + 0.3), y: 0, z: 0))
        }
    }

    func lines(_ h: SystemAlarmTests.Harness, _ rec: NightRecord) -> [String] {
        (rec.diagLog.entries + h.model.diag.buffer).filter { $0.k == "shake" }.map { $0.v ?? "" }
    }

    /// The detector's lines only (the Debug recorder writes its own next to them).
    func listening(_ h: SystemAlarmTests.Harness, _ rec: NightRecord) -> [String] {
        lines(h, rec).filter { $0.hasPrefix("listen ") || $0.hasPrefix("detect ") }
    }

    func count(_ rec: NightRecord, _ kind: NightEventKind) -> Int { rec.log.events.filter { $0.kind == kind }.count }

    func phone(_ h: SystemAlarmTests.Harness, _ app: String, locked: Bool) {
        h.model.shakeListening.context = { (app: app, locked: locked) }
    }

    /// A running night (or nap), with Strict mode or without.
    func running(isNap: Bool, strict: Bool) async -> (SystemAlarmTests.Harness, Feed, NightRecord) {
        let (h, feed) = await rig(at: isNap ? base.date(5, 14) : nil, strict: strict)
        guard isNap else { return (h, feed, await night(h)) }
        h.model.refresh()
        h.model.startNap()
        return (h, feed, h.model.active!)
    }

    // MARK: never before the wake time

    @Test func nothingListensBeforeTheWakeTime() async {
        let (h, feed) = await rig()
        let rec = await night(h)
        for date in [base.date(5, 23), rec.window.confirmOpens, base.wake - 1] {
            at(h, date)
            #expect(h.model.shakeListening.recordID == nil, "\(date)")
            shake(feed)                                             // the recorder's sensor may run already
            #expect(h.model.active === rec && rec.log.confirmedAt == nil, "\(date)")
        }
        #expect(listening(h, rec).isEmpty)
    }

    @Test func uikitsShakeBeforeTheAlarmStillConfirms() async {
        let (h, _) = await rig()
        let rec = await night(h)
        at(h, rec.window.confirmOpens)
        #expect(h.model.confirm())                                  // what `.onShake` does
        #expect(rec.log.has(.confirmedByShake) && h.model.shownResult?.outcome == .complete)
        #expect(listening(h, rec).isEmpty)
    }

    // MARK: from the wake time

    @Test func aShakeAtTheAlarmConfirmsTheNight() async {
        let (h, feed) = await rig()
        let rec = await night(h)
        at(h, base.wake)
        #expect(h.model.phase == .alarm && h.model.shakeListening.recordID == rec.id)    // with the alarm, not a tick later
        shake(feed)
        #expect(h.model.active == nil && h.model.shownResult?.outcome == .complete)
        #expect(count(rec, .confirmedByShake) == 1 && count(rec, .confirmed) == 1)
        #expect(NightReport(log: rec.log, rules: rec.rules).confirmMethod == .shake)
        let l = listening(h, rec)
        #expect(l.count == 3)
        #expect(l.first == "listen start app=fg lock=0")
        #expect(l[1].hasPrefix("detect axis=x rev=6 peak=1.80 in=") && l[1].hasSuffix(" app=fg lock=0"))
        #expect(l.last == "listen stop why=confirmed")
        #expect(!h.model.shakeListening.motion.isRunning && feed.starts == 1 && feed.stops == 1)
    }

    // MARK: only in the open app

    /// At the wake time, after our two minutes and half an hour later: nothing listens, nothing is confirmed.
    func expectNothingHeard(app: String, locked: Bool) async {
        for (isNap, strict) in [(false, false), (false, true), (true, false), (true, true)] {
            let (h, feed, rec) = await running(isNap: isNap, strict: strict)
            let what = "app=\(app) locked=\(locked) nap=\(isNap) strict=\(strict)"
            phone(h, app, locked: locked)
            for date in [rec.wake, rec.wake + rec.rules.alarmDuration + 1, rec.wake + 30 * 60] {
                at(h, date)
                #expect(h.model.shakeListening.recordID == nil, "\(what)")
                shake(feed)
                #expect(h.model.active === rec && rec.log.confirmedAt == nil, "\(what)")
            }
            #expect(listening(h, rec).isEmpty, "\(what)")
        }
    }

    @Test func inTheBackgroundAShakeDoesNothing() async {
        await expectNothingHeard(app: "bg", locked: true)
        await expectNothingHeard(app: "bg", locked: false)
    }

    @Test func onALockedPhoneAShakeDoesNothing() async {
        await expectNothingHeard(app: "fg", locked: true)
        await expectNothingHeard(app: "in", locked: true)
    }

    @Test func anInactiveAppOnAnUnlockedPhoneIsOpen() async {
        let (h, feed) = await rig(context: (app: "in", locked: false))
        let rec = await night(h)
        at(h, base.wake)
        shake(feed)
        #expect(h.model.shownResult?.outcome == .complete && rec.log.has(.confirmedByShake))
        #expect(listening(h, rec).first == "listen start app=in lock=0")
    }

    /// Opened while our alarm sounds, or after it is silent (stopped with its button on the lock screen).
    @Test func openingTheAppListensAtOnce() async {
        for (delay, outcome) in [(0.0, Outcome.complete), (121, .complete), (9 * 60, .complete), (30 * 60, .unfinished)] {
            let (h, feed) = await rig(context: (app: "bg", locked: true))
            let rec = await night(h)
            at(h, base.wake + delay)
            shake(feed)                                             // before the unlock: it never counts
            #expect(h.model.shakeListening.recordID == nil, "\(delay)")
            phone(h, "fg", locked: false)
            h.model.appBecameActive()                               // no tick in between
            #expect(h.model.shakeListening.recordID == rec.id, "\(delay)")
            #expect(rec.log.confirmedAt == nil, "\(delay)")
            shake(feed, at: 200)
            #expect(h.model.shownResult?.outcome == outcome && rec.log.has(.confirmedByShake), "\(delay)")
        }
    }

    @Test func halfAShakeBeforeTheLockNeverJoinsOneAfterIt() async {
        for locks in [false, true] {
            let (h, feed) = await rig()
            let rec = await night(h)
            at(h, base.wake)
            shake(feed, samples: 0..<30)
            #expect(rec.log.confirmedAt == nil)
            if locks { phone(h, "fg", locked: true) }
            shake(feed, samples: 30..<31)                           // the lock is seen by the sample, not by the tick
            phone(h, "fg", locked: false)
            shake(feed, samples: 31..<60)
            #expect((rec.log.confirmedAt == nil) == locks, "\(locks)")    // without the lock the same motion is a shake
        }
    }

    @Test func closingTheAppStopsItAndIsWrittenOnce() async {
        let (h, feed) = await rig()
        let rec = await night(h)
        at(h, base.wake)
        phone(h, "bg", locked: true)
        for i in 1...3 { at(h, base.wake + Double(i)) }
        #expect(h.model.shakeListening.recordID == nil)
        #expect(listening(h, rec) == ["listen start app=fg lock=0", "listen stop why=closed"])
        #if DEBUG
        #expect(h.model.shakeListening.motion.isRunning && feed.stops == 0)       // the recorder goes on
        #else
        #expect(!h.model.shakeListening.motion.isRunning && feed.stops == 1)
        #endif
        shake(feed)
        #expect(h.model.active === rec && rec.log.confirmedAt == nil)
        phone(h, "fg", locked: false)
        at(h, base.wake + 4)
        #expect(listening(h, rec).filter { $0.hasPrefix("listen start") }.count == 2)
    }

    @Test func itWorksInStrictMode() async {
        let (h, feed) = await rig(strict: true)
        let rec = await night(h)
        #expect(rec.rules.lockScreenCollapses)
        at(h, base.wake)
        shake(feed)
        #expect(h.model.shownResult?.outcome == .complete && rec.log.has(.confirmedByShake))
    }

    @Test func aNapIsConfirmedToo() async {
        let (h, feed) = await rig(at: base.date(5, 14))
        h.model.refresh()
        h.model.startNap()
        let rec = h.model.active!
        #expect(rec.isNap)
        at(h, rec.wake - 1)
        #expect(h.model.shakeListening.recordID == nil)
        at(h, rec.wake)
        shake(feed)
        #expect(h.model.active == nil && rec.log.has(.confirmedByShake))
    }

    // MARK: after our alarm

    @Test func afterOurTwoMinutesItStillListens() async {
        for (delay, outcome) in [(120.0, Outcome.complete), (9 * 60, .complete), (30 * 60, .unfinished)] {
            let (h, feed) = await rig()
            let rec = await night(h)
            at(h, base.wake)
            at(h, base.wake + delay)
            #expect(delay >= rec.rules.alarmDuration)
            #expect(h.model.shakeListening.recordID == rec.id, "\(delay)")
            #expect(listening(h, rec) == ["listen start app=fg lock=0"], "\(delay)")
            shake(feed)
            #expect(h.model.shownResult?.outcome == outcome && rec.log.has(.confirmedByShake), "\(delay)")
        }
    }

    @Test func nothingListensWhileThePreAlarmAndTheWarningRing() async {
        let (h, feed) = await rig()
        let rec = await night(h)
        _ = await h.alarm.schedulePreAlarm(at: base.wake - PreAlarmPlan.lead)
        _ = await h.alarm.ringWarning(soundFile: base.alarmFile, seconds: 15)
        for date in [base.wake - PreAlarmPlan.lead + 1, base.wake - 1] {
            at(h, date)
            #expect(h.model.shakeListening.recordID == nil, "\(date)")
            shake(feed)
            #expect(h.model.active === rec && rec.log.confirmedAt == nil, "\(date)")
        }
        #expect(listening(h, rec).isEmpty)
    }

    // MARK: once, and every way of ending

    @Test func uikitsShakeAndOursAtOnceConfirmOnce() async {
        for uikitFirst in [true, false] {
            let (h, feed) = await rig()
            let rec = await night(h)
            at(h, base.wake)
            if uikitFirst { #expect(h.model.confirm()) }
            shake(feed)
            if !uikitFirst { #expect(!h.model.confirm()) }
            #expect(count(rec, .confirmedByShake) == 1 && count(rec, .confirmed) == 1, "uikitFirst=\(uikitFirst)")
            #expect(h.model.records().count == 1)
            #expect(listening(h, rec).filter { $0.hasPrefix("listen stop") } == ["listen stop why=confirmed"])
            #expect(rec.diagLog.entries.filter { $0.k == "end" }.count == 1)    // one finalize
        }
    }

    @Test func theCodeStopsIt() async {
        let (h, feed) = await rig()
        let rec = await night(h)
        at(h, base.wake)
        #expect(h.model.confirm(code: "1234"))
        #expect(listening(h, rec).last == "listen stop why=confirmed")
        #expect(!h.model.shakeListening.motion.isRunning && feed.stops == 1)
    }

    @Test func abandoningStopsIt() async {
        let (h, feed) = await rig()
        let rec = await night(h)
        at(h, base.wake)
        h.model.abandonNight()
        #expect(listening(h, rec).last == "listen stop why=ended")
        #expect(!h.model.shakeListening.motion.isRunning && feed.stops == 1)
    }

    @Test func theWindowEndingStopsIt() async {
        let (h, feed) = await rig()
        let rec = await night(h)
        at(h, base.wake)
        at(h, rec.window.confirmLateUntil)
        #expect(h.model.shakeListening.recordID == rec.id)
        at(h, rec.window.confirmLateUntil + 1)
        #expect(h.model.active == nil)
        #expect(listening(h, rec).last == "listen stop why=ended")
        #expect(!h.model.shakeListening.motion.isRunning && feed.stops == 1)
    }

    #if DEBUG
    @Test func theRecorderKeepsRunningNextToIt() async {
        let (h, feed) = await rig()
        let rec = await night(h)
        at(h, rec.window.confirmOpens)
        #expect(feed.starts == 1)
        at(h, base.wake)
        phone(h, "bg", locked: true)
        at(h, base.wake + 1)                                        // the detector stops, the recorder goes on
        #expect(h.model.shakeListening.motion.isRunning && feed.starts == 1 && feed.stops == 0)
        shake(feed)
        for i in 0..<50 { feed.handler?(ShakeSample(t: 102 + Double(i) / 50, x: 0, y: 0, z: 0)) }
        #expect(lines(h, rec).contains { $0.hasPrefix("dur=") })
        #expect(rec.log.confirmedAt == nil)
    }
    #endif

    @Test func aMissingSensorIsNotedOnce() async {
        let (h, _) = await rig()
        var asked = 0
        h.model.shakeListening.motion.source = { _ in asked += 1; return nil }
        let rec = await night(h)
        at(h, base.wake)
        let afterFirst = asked                                      // the listener once (in Debug the recorder once too)
        at(h, base.wake + 1)
        at(h, base.wake + 2)
        #expect(afterFirst >= 1 && asked == afterFirst)
        #expect(listening(h, rec) == ["listen unavailable"])
        #expect(h.model.active === rec)
    }
}
