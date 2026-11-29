#if DEBUG
import Foundation
import SleepCore
import SwiftData
import Testing
@testable import SleepHole

/// 14e1 (B48): the shake recorder only RECORDS – it starts when confirming opens, stops with the night, is capped at 40
/// lines, and never confirms anything or posts `.deviceDidShake`.
@MainActor
struct ShakeRecorderTests {
    let diagTests = DiagnosticsTests()

    final class Feed {
        var handler: (@MainActor (ShakeSample) -> Void)?
        var starts = 0
        var stops = 0
    }

    func rig(at now: Date) -> (DiagnosticsTests.Rig, Feed) {
        let r = diagTests.rig(at: now)
        let feed = Feed()
        r.model.shake.motion.source = { h in
            feed.handler = h; feed.starts += 1
            return { feed.stops += 1 }
        }
        r.model.shake.context = { (app: "fg", locked: false) }
        return (r, feed)
    }

    func lines(_ r: DiagnosticsTests.Rig) -> [String] {
        let rec = r.model.active ?? r.model.shownResult
        let all = (rec?.diagLog.entries ?? []) + r.model.diag.buffer
        return all.filter { $0.k == "shake" }.map { $0.v ?? "" }
    }

    /// A vigorous burst starting at `t0` (5 Hz, 1.5 g, 1 s) followed by a quiet second.
    func burst(_ feed: Feed, at t0: Double) {
        for i in 0..<100 {
            let t = Double(i) / 50
            let a = t < 1 ? 1.5 * sin(2 * .pi * 5 * t + 0.3) : 0
            feed.handler?(ShakeSample(t: t0 + t, x: a, y: 0, z: 0))
        }
    }

    // MARK: start / stop

    @Test func aNightStartsTheRecorderExactlyWhenConfirmingOpens() {
        let (r, feed) = rig(at: diagTests.date(5, 12))
        let rec = diagTests.running(r)
        #expect(feed.starts == 0 && lines(r).isEmpty)
        r.clock.now = rec.window.confirmOpens - 1; r.model.refresh()
        #expect(feed.starts == 0)
        r.clock.now = rec.window.confirmOpens; r.model.refresh()
        #expect(feed.starts == 1 && r.model.shake.motion.isRunning)
        #expect(lines(r) == ["rec start app=fg"])
        r.clock.now += 60; r.model.refresh()
        #expect(feed.starts == 1)                                   // once
    }

    @Test func aNapStartsItAtItsConfirmWindowNeverBefore() {
        let (r, feed) = rig(at: diagTests.date(5, 14, 0))
        r.model.startNap()
        let rec = r.model.active!
        #expect(rec.isNap && feed.starts == 0)
        r.clock.now = rec.window.confirmOpens - 1; r.model.refresh()
        #expect(feed.starts == 0)
        r.clock.now = rec.window.confirmOpens; r.model.refresh()
        #expect(feed.starts == 1)
        #expect(lines(r) == ["rec start app=fg"])
    }

    @Test func confirmingStopsItAndTheStopLineIsKept() {
        let (r, feed) = rig(at: diagTests.date(5, 12))
        let rec = diagTests.running(r)
        r.clock.now = rec.window.confirmOpens + 5; r.model.refresh()
        #expect(r.model.confirm(code: "1234"))
        #expect(feed.stops == 1 && !r.model.shake.motion.isRunning)
        #expect(lines(r) == ["rec start app=fg", "rec stop why=confirmed"])
    }

    @Test func abandoningStopsIt() {
        let (r, feed) = rig(at: diagTests.date(5, 12))
        let rec = diagTests.running(r)
        r.clock.now = rec.window.confirmOpens + 5; r.model.refresh()
        r.model.abandonNight()
        #expect(feed.stops == 1)
        #expect(lines(r) == ["rec start app=fg", "rec stop why=ended"])
    }

    @Test func theWindowEndingStopsIt() {
        let (r, feed) = rig(at: diagTests.date(5, 12))
        let rec = diagTests.running(r)
        r.clock.now = rec.window.confirmOpens + 5; r.model.refresh()
        r.clock.now = rec.window.confirmLateUntil + 1; r.model.refresh()
        #expect(feed.stops == 1 && r.model.active == nil)
        #expect(lines(r) == ["rec start app=fg", "rec stop why=window"])
    }

    @Test func aNightWithNoConfirmWindowOpenNeverStartsIt() {
        let (r, feed) = rig(at: diagTests.date(5, 12))
        _ = diagTests.running(r)
        r.clock.now += 3600; r.model.refresh()
        #expect(feed.starts == 0)
    }

    // MARK: lines

    @Test func aBurstIsLoggedWithItsContextAndNeverConfirms() {
        let (r, feed) = rig(at: diagTests.date(5, 12))
        let rec = diagTests.running(r)
        r.clock.now = rec.window.confirmOpens + 5; r.model.refresh()
        var posted = 0
        let token = NotificationCenter.default.addObserver(forName: .deviceDidShake, object: nil, queue: nil) { _ in posted += 1 }
        defer { NotificationCenter.default.removeObserver(token) }
        burst(feed, at: 100)
        let l = lines(r)
        #expect(l.count == 2)
        #expect(l[1] == "dur=0.98 n=50 peak=1.50 axis=x rev=9/9/9 hz=9.2 app=fg rest=0 lock=0")
        #expect(posted == 0)
        #expect(r.model.active === rec && rec.log.confirmedAt == nil)
    }

    @Test func aTinyBurstIsNotLogged() {
        let (r, feed) = rig(at: diagTests.date(5, 12))
        let rec = diagTests.running(r)
        r.clock.now = rec.window.confirmOpens + 5; r.model.refresh()
        for i in 0..<20 { feed.handler?(ShakeSample(t: 50 + Double(i) / 50, x: 0.33, y: 0, z: 0)) }
        feed.handler?(ShakeSample(t: 52, x: 0, y: 0, z: 0))
        #expect(lines(r) == ["rec start app=fg"])
    }

    @Test func uikitPhasesAreLoggedAndNeverConfirm() {
        let (r, _) = rig(at: diagTests.date(5, 12))
        let rec = diagTests.running(r)
        r.clock.now = rec.window.confirmOpens + 5; r.model.refresh()
        NotificationCenter.default.post(name: .deviceShakeBegan, object: nil)
        NotificationCenter.default.post(name: .deviceShakeCancelled, object: nil)
        let l = lines(r)
        #expect(l.contains("uikit phase=began app=fg rest=0"))
        #expect(l.contains("uikit phase=cancelled app=fg rest=0"))
        #expect(r.model.active === rec && rec.log.confirmedAt == nil)
    }

    @Test func capsAtFortyLinesThenOneCappedLine() {
        let (r, feed) = rig(at: diagTests.date(5, 12))
        let rec = diagTests.running(r)
        r.clock.now = rec.window.confirmOpens + 5; r.model.refresh()
        for i in 0..<45 { burst(feed, at: Double(i) * 10) }
        let l = lines(r)
        #expect(l.filter { $0.hasPrefix("dur=") }.count == 40)
        #expect(l.filter { $0 == "capped" }.count == 1)
        #expect(l.last == "capped")
        NotificationCenter.default.post(name: .deviceShakeBegan, object: nil)    // nothing more after the cap
        #expect(lines(r).last == "capped" && lines(r).count == l.count)
    }

    @Test func noTrackingMeansNoUikitLines() {
        let (r, _) = rig(at: diagTests.date(5, 12))
        NotificationCenter.default.post(name: .deviceShakeBegan, object: nil)
        #expect(lines(r).isEmpty)
    }
}
#endif
