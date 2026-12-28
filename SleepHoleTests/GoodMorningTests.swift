import Foundation
import SleepCore
import SwiftData
import Testing
@testable import SleepHole

/// 17b: a night / nap confirmed while SleepHole is not in front – the message, the waiting celebration, the result that
/// survives a killed process, and the two background tasks.
@MainActor
struct GoodMorningTests {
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

    func sysalarm(_ h: SystemAlarmTests.Harness, _ rec: NightRecord) -> [String] {
        (rec.diagLog.entries + h.model.diag.buffer).filter { $0.k == "sysalarm" }.compactMap(\.v)
            .filter { $0.hasPrefix("keepalive") }
    }

    func count(_ ka: FakeKeepAlive, _ name: String) -> Int { ka.names.filter { $0 == name }.count }

    // MARK: the message

    @Test func whichTextForWhichOutcome() {
        let complete = Notifications.goodMorningText(outcome: .complete, isNap: false)
        #expect(complete?.title == "☀️ Good morning! Your building is finished")
        #expect(complete?.body == "Getting up is confirmed. Open SleepHole and take a look 🏗️")
        #expect(Notifications.goodMorningText(outcome: .unfinished, isNap: false)?.title == "☀️ Good morning! Your building is unfinished")
        #expect(Notifications.goodMorningText(outcome: .ruins, isNap: false)?.body.hasSuffix("repair the ruin 🛠️") == true)
        #expect(Notifications.goodMorningText(outcome: .complete, isNap: true)?.title == "☀️ Nap complete!")
        for outcome in [Outcome.missed, .excused] {
            #expect(Notifications.goodMorningText(outcome: outcome, isNap: false) == nil)
        }
        for outcome in [Outcome.unfinished, .ruins, .missed, .excused] {
            #expect(Notifications.goodMorningText(outcome: outcome, isNap: true) == nil)
        }
    }

    @Test func goodMorningIsTimeSensitiveAndSurvivesTheEndOfTheNight() {
        #expect(Notifications.goodMorningId == "good-morning")
        #expect(Notifications.isTimeSensitive(Notifications.goodMorningId))
        #expect(!Notifications.nightIds.contains(Notifications.goodMorningId))
        #expect(Notifications.foregroundPresentation(id: Notifications.goodMorningId, hasSound: true) == [])
    }

    @Test func aConfirmationInTheBackgroundSendsItOnceAndTheAppInFrontTakesItAway() async {
        let h = await rig()
        await confirmedNight(h)
        #expect(h.model.goodMorningsSent == 1)
        #expect(h.model.goodMorning == Notifications.goodMorningText(outcome: .complete, isNap: false))
        h.model.appBecameActive()
        #expect(h.model.goodMorning == nil && h.model.goodMorningsSent == 1)
    }

    @Test func noMessageWithoutAConfirmation() async {
        let h = await rig()
        let rec = await night(h)
        at(h, rec.window.confirmLateUntil + 1)
        #expect(h.model.active == nil && h.model.goodMorningsSent == 0)
    }

    @Test func aNapSaysItOnlyWhenComplete() async {
        for complete in [true, false] {
            let h = await rig(at: base.date(5, 14))
            h.model.refresh()
            h.model.startNap()
            let rec = h.model.active!
            if complete {
                at(h, rec.wake + 5)
                #expect(h.model.confirm())
                #expect(h.model.goodMorning?.title == "☀️ Nap complete!")
            } else {
                h.model.abandonNight()
            }
            #expect(h.model.goodMorningsSent == (complete ? 1 : 0))
        }
    }

    @Test func inFrontNothingIsSentStoredOrDeferred() async {
        let ka = FakeKeepAlive()
        let h = await rig(inFront: true, keepAlive: ka)
        await confirmedNight(h)
        #expect(h.model.goodMorningsSent == 0 && stored(h) == nil)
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

    @Test func aNewNightTakesTheMessageAway() async {
        let h = await rig()
        await confirmedNight(h)
        h.model.acknowledgeResult()
        #expect(h.model.goodMorning != nil)
        h.clock.now = base.date(6, 22, 25)
        h.model.refresh()
        h.model.startNight()
        #expect(h.model.active != nil && h.model.goodMorning == nil)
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

    // MARK: the system alarm's task (B28)

    /// Without services our sound never "starts", so the armed time stays at wake + 30 s.
    func systemRig(keepAlive ka: FakeKeepAlive, inFront: Bool = false) async -> (SystemAlarmTests.Harness, NightRecord) {
        let h = await rig(inFront: inFront, keepAlive: ka)
        let rec = await night(h)
        at(h, base.wake)
        at(h, base.wake + 26)
        #expect(count(ka, "system-alarm") == 0)
        at(h, base.wake + 27)
        at(h, base.wake + 28)
        return (h, rec)
    }

    @Test func itBeginsThreeSecondsBeforeAndEndsWithTheConfirmation() async {
        let ka = FakeKeepAlive()
        let (h, rec) = await systemRig(keepAlive: ka)
        #expect(count(ka, "system-alarm") == 1 && ka.open == 1)
        #expect(h.model.confirm())
        await h.model.finishWork?.value
        #expect(count(ka, "system-alarm") == 1 && ka.open == 0 && ka.ended.count == ka.began)
        #expect(sysalarm(h, rec) == ["keepalive begin", "keepalive end why=confirmed"])
    }

    @Test func anExpiredSystemAlarmTaskIsEndedOnceAndNotBegunAgain() async {
        let ka = FakeKeepAlive()
        let (h, rec) = await systemRig(keepAlive: ka)
        ka.expireLast()
        at(h, base.wake + 40)
        #expect(count(ka, "system-alarm") == 1 && ka.open == 0 && ka.ended.count == 1)
        #expect(sysalarm(h, rec) == ["keepalive begin", "keepalive expired"])
    }

    @Test func itEndsWhenTheAlarmIsStoppedByHand() async {
        let ka = FakeKeepAlive()
        let (h, rec) = await systemRig(keepAlive: ka)
        h.alarm.backupRinging = true
        at(h, base.wake + rec.rules.alarmDuration + 1)
        #expect(ka.open == 1)
        h.alarm.backupRinging = false
        at(h, base.wake + rec.rules.alarmDuration + 2)
        #expect(ka.open == 0 && count(ka, "system-alarm") == 1)
        #expect(sysalarm(h, rec).last == "keepalive end why=quiet")
    }

    @Test func theAppInFrontEndsIt() async {
        let ka = FakeKeepAlive()
        let (h, rec) = await systemRig(keepAlive: ka)
        h.model.appBecameActive()
        #expect(ka.open == 0)
        at(h, base.wake + 29)
        #expect(count(ka, "system-alarm") == 1 && ka.ended.count == 1)
        #expect(sysalarm(h, rec) == ["keepalive begin", "keepalive end why=active"])
    }

    @Test func noneWhileTheAppIsInFront() async {
        let ka = FakeKeepAlive()
        let (_, _) = await systemRig(keepAlive: ka, inFront: true)
        #expect(ka.began == 0)
    }

    @Test func atVolumeZeroItBeginsAtTheWakeTime() async {
        let ka = FakeKeepAlive()
        let h = await rig(keepAlive: ka)
        let rec = await night(h)
        h.model.setMediaVolume(0)
        at(h, base.wake)
        #expect(h.model.systemAlarmAt.map { $0 < base.wake + 30 } == true)
        #expect(count(ka, "system-alarm") == 1 && ka.open == 1)
        at(h, base.wake + 1)
        #expect(count(ka, "system-alarm") == 1)
        h.model.abandonNight()
        await h.model.finishWork?.value
        #expect(ka.open == 0 && ka.ended.count == ka.began)
        #expect(sysalarm(h, rec) == ["keepalive begin", "keepalive end why=ended"])
    }

    @Test func aNapGetsOneTooAndTheWindowsEndClosesIt() async {
        let ka = FakeKeepAlive()
        let h = await rig(at: base.date(5, 14), keepAlive: ka)
        h.model.refresh()
        h.model.startNap()
        await h.model.systemAlarmIdle()
        let rec = h.model.active!
        at(h, rec.wake + 27)
        #expect(count(ka, "system-alarm") == 1 && ka.open == 1)
        at(h, rec.window.confirmLateUntil + 1)
        await h.model.finishWork?.value
        #expect(h.model.active == nil && ka.open == 0 && ka.ended.count == ka.began)
    }
}
