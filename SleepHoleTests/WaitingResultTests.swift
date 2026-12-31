import Foundation
import SleepCore
import SwiftData
import Testing
@testable import SleepHole

/// 17b: a night / nap that ends while SleepHole is not in front – the waiting celebration, the result that survives a
/// killed process, and the background task that finishes it.
@MainActor
struct WaitingResultTests {
    let base = SystemAlarmTests()

    func rig(at now: Date? = nil, inFront: Bool = false, keepAlive: any KeepAlive = NoKeepAlive()) async -> SystemAlarmTests.Harness {
        let h = await base.harness(consent: .allowed, at: now ?? base.date(5, 12), keepAlive: keepAlive)
        h.model.rest.appActive = { inFront }
        return h
    }

    func night(_ h: SystemAlarmTests.Harness) async -> NightRecord {
        await base.startTonight(h)
        return h.model.active!
    }

    func at(_ h: SystemAlarmTests.Harness, _ date: Date) {
        h.clock.now = date
        h.model.refresh()
    }

    /// Confirms 10 s after the wake time (no shake sensor needed).
    @discardableResult
    func confirmedNight(_ h: SystemAlarmTests.Harness) async -> NightRecord {
        let rec = await night(h)
        at(h, base.wake + 10)
        #expect(h.model.confirm())
        return rec
    }

    /// A second process on the same store and defaults.
    func relaunch(_ h: SystemAlarmTests.Harness, at date: Date) -> AppModel {
        h.clock.now = date
        return base.model(h, alarm: h.alarm)
    }

    func stored(_ h: SystemAlarmTests.Harness) -> PendingResult? {
        h.defaults.data(forKey: PendingResult.key).flatMap { try? JSONDecoder().decode(PendingResult.self, from: $0) }
    }

    func count(_ ka: FakeKeepAlive, _ name: String) -> Int { ka.names.filter { $0 == name }.count }

    // MARK: in front or not

    @Test func aWindowThatRunsOutWhileClosedWaitsToo() async {
        let h = await rig()
        let rec = await night(h)
        at(h, rec.window.confirmLateUntil + 1)
        #expect(h.model.active == nil && h.model.phase == .result)
        #expect(stored(h)?.recordID == rec.id && h.model.celebrations.isEmpty)
        h.model.appBecameActive()
        #expect(h.model.celebrations.count == 1 && h.model.resultMount == 1 && stored(h) == nil)
    }

    @Test func inFrontNothingIsStoredOrDeferred() async {
        let ka = FakeKeepAlive()
        let h = await rig(inFront: true, keepAlive: ka)
        await confirmedNight(h)
        #expect(stored(h) == nil)
        #expect(h.model.celebrations.count == 1 && h.model.resultMount == 0)
        h.model.appBecameActive()
        #expect(h.model.celebrations.count == 1 && h.model.resultMount == 0)
        #expect(ka.names.isEmpty)
    }

    // MARK: the celebration waits

    @Test func theCelebrationWaitsAndPlaysOnce() async {
        let h = await rig()
        await confirmedNight(h)
        #expect(h.model.phase == .result && h.model.celebrations.isEmpty && h.model.resultMount == 0)
        h.model.refresh()
        #expect(h.model.celebrations.isEmpty)
        h.model.appBecameActive()
        #expect(h.model.celebrations.count == 1 && h.model.resultMount == 1)
        #expect(h.model.celebrations[0].first?.kind == .fx("fx_wow"))
        #expect(h.model.celebrations[0].contains { $0.kind == .say(.buildingDone) })
        h.model.appBecameActive()
        #expect(h.model.celebrations.count == 1 && h.model.resultMount == 1)
    }

    func spoken(_ cues: [CelebrationCue]) -> Bool {
        cues.contains { if case .say = $0.kind { true } else { false } }
    }

    /// Confirms a night / nap in the background and opens the app `hours` after the confirmation.
    func delivered(isNap: Bool, after hours: Double) async -> [CelebrationCue] {
        let h = await rig(at: isNap ? base.date(5, 14) : nil)
        if isNap {
            h.model.refresh()
            h.model.startNap()
            at(h, h.model.active!.wake + 5)
            #expect(h.model.confirm())
        } else {
            await confirmedNight(h)
        }
        h.clock.now += hours * 3600
        h.model.appBecameActive()
        #expect(h.model.celebrations.count == 1 && h.model.resultMount == 1)
        return h.model.celebrations.first ?? []
    }

    @Test func aLateDeliveryLeavesTheVoiceOut() async {
        for isNap in [false, true] {
            let soon = await delivered(isNap: isNap, after: 1)
            let late = await delivered(isNap: isNap, after: 4)
            #expect(soon.contains { $0.kind == .say(isNap ? .napDone : .buildingDone) }, "nap \(isNap)")
            #expect(!spoken(late), "nap \(isNap)")
            #expect(late == soon.filter { !spoken([$0]) }, "nap \(isNap)")
        }
    }

    @Test func aRestoredResultFourHoursLaterHasNoVoice() async {
        let h = await rig()
        await confirmedNight(h)
        let again = relaunch(h, at: h.clock.now + 4 * 3600)
        again.appBecameActive()
        #expect(again.celebrations.count == 1 && !spoken(again.celebrations.first ?? []))
        #expect(again.celebrations.first?.first?.kind == .fx("fx_wow"))
    }

    @Test func inFrontTheVoiceIsThere() async {
        let h = await rig(inFront: true)
        await confirmedNight(h)
        #expect(h.model.celebrations.count == 1 && spoken(h.model.celebrations.first ?? []))
    }

    @Test func aNewNightAWipeOrContinueDropsWhatWaits() async {
        let drops: [(String, (AppModel) -> Void)] = [
            ("continue", { $0.acknowledgeResult() }),
            ("test night", { $0.startTestNight() }),
            ("wipe", { $0.clearNights() }),
        ]
        for (name, drop) in drops {
            let h = await rig()
            await confirmedNight(h)
            drop(h.model)
            #expect(stored(h) == nil, "\(name)")
            h.model.appBecameActive()
            #expect(h.model.celebrations.isEmpty && h.model.resultMount == 0, "\(name)")
        }
    }

    // MARK: a killed process

    @Test func theResultSurvivesAKilledProcess() async {
        let h = await rig()
        let rec = await confirmedNight(h)
        #expect(stored(h)?.recordID == rec.id)
        let again = relaunch(h, at: base.wake + 3600)
        #expect(again.phase == .result && again.shownResult?.id == rec.id)
        #expect(again.lastReward == h.model.lastReward && again.lastReward > 0)
        #expect(again.lastReceipt == h.model.lastReceipt && again.lastReceipt != nil)
        #expect(again.levelUp == h.model.levelUp)
        #expect(again.newAchievements == h.model.newAchievements && !again.newAchievements.isEmpty)
        #expect(again.finishedWeek == h.model.finishedWeek)
        again.refresh()
        #expect(again.shownResult?.id == rec.id && again.celebrations.isEmpty)
        again.appBecameActive()
        #expect(again.celebrations.count == 1 && again.resultMount == 1 && stored(h) == nil)
        #expect(relaunch(h, at: base.wake + 3700).shownResult == nil)          // seen: not shown again
    }

    @Test func afterTwelveHoursItIsNotShown() async {
        let h = await rig()
        await confirmedNight(h)
        #expect(relaunch(h, at: base.wake + PendingResult.maxAge).shownResult != nil)
        #expect(relaunch(h, at: base.wake + 13 * 3600).shownResult == nil)
        #expect(stored(h) == nil)
    }

    @Test func aWakeTimeStillAheadAndAnUnreadableRecordAreDropped() async {
        let h = await rig()
        let rec = await night(h)
        at(h, rec.window.confirmOpens)
        #expect(h.model.confirm())
        #expect(relaunch(h, at: base.wake - 60).shownResult == nil && stored(h) == nil)
        h.defaults.set(Data("x".utf8), forKey: PendingResult.key)
        #expect(relaunch(h, at: base.wake + 60).shownResult == nil)
        #expect(h.defaults.data(forKey: PendingResult.key) == nil)
    }

    @Test func afterContinueItIsNotShown() async {
        let h = await rig()
        await confirmedNight(h)
        h.model.acknowledgeResult()
        #expect(relaunch(h, at: base.wake + 60).shownResult == nil)
    }

    @Test func aQuickNightComesBackWithItsPreview() async {
        let h = await rig()
        h.model.startTestNight(minutes: 4, grace: 20)
        h.model.startNight()
        let wake = h.model.active!.wake
        at(h, wake + 1)
        #expect(h.model.confirm())
        let again = relaunch(h, at: wake + 60)
        #expect(again.shownResult?.isDebug == true && again.lastReward == 0)
        #expect(again.receiptIsPreview && again.lastReceipt == h.model.lastReceipt)
    }

    // MARK: time to finish

    @Test func theFinishTaskEndsWhenTheAlarmCallsAreDone() async {
        let ka = FakeKeepAlive()
        let h = await rig(keepAlive: ka)
        await confirmedNight(h)
        #expect(count(ka, "finish") == 1)
        await h.model.finishWork?.value
        #expect(ka.open == 0 && ka.ended.count == ka.began)
    }

    @Test func anExpiredFinishTaskIsEndedOnce() async {
        let ka = FakeKeepAlive()
        let h = await rig(keepAlive: ka)
        await confirmedNight(h)
        #expect(ka.names.last == "finish")
        ka.expireLast()
        #expect(ka.open == 0)
        await h.model.finishWork?.value
        #expect(ka.ended.count == ka.began)
    }

    @Test func theFinishTaskHasALimit() async throws {
        let ka = FakeKeepAlive()
        let h = await rig(keepAlive: ka)
        let rec = await night(h)
        at(h, rec.window.confirmOpens)
        var release: CheckedContinuation<Void, Never>?
        h.alarm.scheduleGate = { await withCheckedContinuation { release = $0 } }     // the safety alarm hangs
        h.model.finishLimit = .milliseconds(20)
        #expect(h.model.confirm())
        #expect(ka.open == 1)
        try await Task.sleep(for: .milliseconds(300))
        #expect(ka.open == 0 && ka.ended.count == ka.began)
        h.alarm.scheduleGate = nil
        release?.resume()
        await h.model.finishWork?.value
        #expect(ka.ended.count == ka.began)
    }
}
