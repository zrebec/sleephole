#if DEBUG
import Foundation
import SleepCore
import SwiftUI
import Testing
import UIKit
@testable import SleepHole

/// A "known function" for the sampler test: the main thread spins in it while another thread samples it.
@inline(never) @_optimize(none)
func b65UniqueBusyLoop(seconds: TimeInterval) -> Double {
    var x = 1.0
    let end = Date().addingTimeInterval(seconds)
    while Date() < end { for i in 1...2000 { x = x * 1.000001 + Double(i) } }
    return x
}

/// Step 15j (bug B65): the app records its own evidence (Debug only) and the night screen does nothing while nobody sees it.
@MainActor @Suite(.serialized) struct B65EvidenceTests {
    let helper = DiagnosticsTests()

    // MARK: the main thread's CPU between two readings

    private func usage(at: Double, main: Double?, other: Double = 0) -> UsageSample {
        var threads: [UInt64: UsageSample.Thread] = [9: .init(name: "AURemoteIO", cpu: other)]
        if let main { threads[1] = .init(name: "main", cpu: main) }
        return UsageSample(at: Date(timeIntervalSinceReferenceDate: at), processCPU: main ?? 0, threads: threads)
    }

    @Test func theMainThreadsCPUBetweenTwoReadings() {
        #expect(PowerHeartbeat.mainThreadCPU(prev: usage(at: 0, main: 10), cur: usage(at: 1800, main: 58)) == 48)
        #expect(PowerHeartbeat.mainThreadCPU(prev: nil, cur: usage(at: 1800, main: 58)) == nil)                  // no previous sample
        #expect(PowerHeartbeat.mainThreadCPU(prev: usage(at: 0, main: 10), cur: usage(at: 1800, main: nil)) == nil)   // main vanished
        #expect(PowerHeartbeat.mainThreadCPU(prev: usage(at: 0, main: nil), cur: usage(at: 1800, main: 5)) == nil)
        #expect(PowerHeartbeat.mainThreadCPU(prev: usage(at: 0, main: 10), cur: usage(at: 1800, main: 4)) == 0)   // never negative
    }

    @Test func aBeatIsBusyAboveFourPercentOfTheTime() {
        #expect(PowerHeartbeat.mainThreadIsBusy(prev: usage(at: 0, main: 0), cur: usage(at: 1800, main: 73)))      // 73 s > 72 s
        #expect(!PowerHeartbeat.mainThreadIsBusy(prev: usage(at: 0, main: 0), cur: usage(at: 1800, main: 72)))
        #expect(!PowerHeartbeat.mainThreadIsBusy(prev: usage(at: 0, main: 0), cur: usage(at: 1800, main: 12)))     // a normal beat
        #expect(!PowerHeartbeat.mainThreadIsBusy(prev: usage(at: 0, main: 0, other: 0), cur: usage(at: 1800, main: 1, other: 900)))   // other threads do not count
        #expect(PowerHeartbeat.mainThreadIsBusy(prev: usage(at: 0, main: 0), cur: usage(at: 60, main: 3)))          // a scaled night
        #expect(!PowerHeartbeat.mainThreadIsBusy(prev: nil, cur: usage(at: 1800, main: 900)))
        #expect(!PowerHeartbeat.mainThreadIsBusy(prev: usage(at: 5, main: 0), cur: usage(at: 5, main: 3)))          // no time passed
    }

    // MARK: the beat takes at most four samples a night

    @Test func aBusyBeatWritesStackLinesACalmOneDoesNotAndTheFifthDoesNot() {
        let r = helper.rig(at: helper.date(5, 22))
        let rec = helper.running(r)
        let d = Diagnostics()
        d.now = { r.clock.now }
        var main = 0.0
        d.readUsage = { at in UsageSample(at: at, processCPU: main, threads: [1: .init(name: "main", cpu: main)]) }
        d.heartbeatContext = { HeartbeatContext(battery: "50", state: "charging", thermal: "nominal", app: "bg") }
        var asked = 0
        d.sampleMainThread = { done in asked += 1; done(["stack own n=40: A×40", "stack top n=40: B×40"]) }
        d.begin(rec)
        func stackLines() -> Int { d.flush(); return rec.diagLog.entries.filter { $0.k == "stack" }.count }

        main += 12; r.clock.now = r.clock.now + 1800; d.heartbeat()                // calm: 12 s of 1800
        #expect(asked == 0 && stackLines() == 0)
        for beat in 1...4 {
            main += 100; r.clock.now = r.clock.now + 1800; d.heartbeat()           // busy
            #expect(asked == beat)
            #expect(stackLines() == 2 * beat)
        }
        main += 100; r.clock.now = r.clock.now + 1800; d.heartbeat()               // the fifth: no more
        #expect(asked == 4 && stackLines() == 8)
        #expect(d.stackSamplesTaken == 4)
        // the beat's own line is still written every time
        d.flush()
        #expect(rec.diagLog.entries.filter { $0.k == "power" && ($0.v ?? "").hasPrefix("hb ") }.count == 6)
        // a relaunch that continues the same night does not start counting again
        d.begin(rec)
        main += 100; r.clock.now = r.clock.now + 1800; d.heartbeat()
        #expect(asked == 4)
        // a new night does
        let next = helper.running(r)
        next.id = rec.id + "-next"
        d.begin(next)
        main += 100; r.clock.now = r.clock.now + 1800; d.heartbeat()
        #expect(asked == 5)
    }

    @Test func aSamplerThatCannotRunWritesNothing() {
        let r = helper.rig(at: helper.date(5, 22))
        let rec = helper.running(r)
        let d = Diagnostics()
        d.now = { r.clock.now }
        var main = 0.0
        d.readUsage = { at in UsageSample(at: at, processCPU: main, threads: [1: .init(name: "main", cpu: main)]) }
        d.heartbeatContext = { HeartbeatContext(battery: "50", state: "charging", thermal: "nominal", app: "bg") }
        d.sampleMainThread = { done in done(nil) }
        d.begin(rec)
        main += 500; r.clock.now = r.clock.now + 1800; d.heartbeat()
        d.flush()
        #expect(rec.diagLog.entries.filter { $0.k == "stack" }.isEmpty)
    }

    // MARK: the summary

    @Test func theSummaryCountsOurOwnSymbolsAndEveryFrame() {
        typealias F = MainThreadSampler.Frame
        let own = F(image: "SleepHole.debug.dylib", symbol: "NightView.body.getter")
        let other = F(image: "SleepHole.debug.dylib", symbol: "refit()")
        let ui = F(image: "SwiftUI", symbol: "ViewGraph.update")
        let samples = [[own, ui, ui], [own, other, ui], [ui]]
        let lines = MainThreadSampler.summarize(samples)
        #expect(lines.count == 2)
        #expect(lines[0] == "stack own n=3: NightView.body.getter×2, refit()×1")
        #expect(lines[1].hasPrefix("stack top n=3: SwiftUI!ViewGraph.update×3"))     // once per sample, not per frame
        #expect(MainThreadSampler.summarize([]) == ["stack n=0"])
    }

    @Test func theTopLineShowsTheInnermostFramesNotTheRunLoopBase() {
        typealias F = MainThreadSampler.Frame
        let base = (0..<9).map { F(image: "CoreFoundation", symbol: "runLoopFrame\($0)") }
        let hot = F(image: "SwiftUI", symbol: "AG.graphUpdate")
        let lines = MainThreadSampler.summarize([[hot] + base, [hot] + base, [hot] + base])
        #expect(lines[1].contains("SwiftUI!AG.graphUpdate×3"))
        #expect(!lines[1].contains("runLoopFrame8"))
    }

    @Test func aLongSymbolKeepsItsTailWhereTheOwnerIs() {
        let long = "closure #1 (SwiftUI.TimelineView<A, B>.Context) -> B in (extension in SwiftUI):" + String(repeating: "x", count: 60) + "NightView.body"
        let s = MainThreadSampler.shorten(long)
        #expect(s.hasSuffix("NightView.body") && s.hasPrefix("…"))
    }

    @Test func aLongSummarySplitsIntoLinesThatFitTheTrack() {
        let frames = (0..<30).map { MainThreadSampler.Frame(image: "SleepHole", symbol: "someQuiteLongSymbolName\($0)(with:arguments:)") }
        let lines = MainThreadSampler.summarize([frames])
        #expect(lines.count > 2)
        #expect(lines.allSatisfy { $0.count <= DiagLog.maxValueLength })
        #expect(lines.filter { $0.hasPrefix("stack own") }.joined().contains("someQuiteLongSymbolName0"))
    }

    // MARK: the sampler itself

    @Test func theSamplerSeesTheFunctionTheMainThreadIsBusyIn() async throws {
        #if arch(arm64)
        MainThreadSampler.captureMainThread()
        #expect(MainThreadSampler.isCaptured)
        #expect(MainThreadSampler.collect(count: 3, gap: 0) == nil, "sampling the main thread FROM the main thread is refused")
        let sampling = Task.detached { MainThreadSampler.collect(count: 25, gap: 0.01) }
        let t0 = Date()
        _ = b65UniqueBusyLoop(seconds: 0.9)                       // the main thread is busy here, synchronously
        #expect(Date().timeIntervalSince(t0) < 3, "the main thread was resumed after every sample")
        let stacks = try #require(await sampling.value)
        #expect(stacks.count >= 5)
        let names = stacks.flatMap { $0.map { MainThreadSampler.symbolicate($0).symbol } }
        #expect(names.contains { $0.contains("b65UniqueBusyLoop") })
        // and the whole path ends in lines for the track
        let lines = try #require(await Task.detached { MainThreadSampler.sample(count: 5, gap: 0.01) }.value)
        #expect(lines.first?.hasPrefix("stack own n=") == true)
        #else
        #expect(MainThreadSampler.sample() == nil)
        #endif
    }

    // MARK: the screen in front at a lock

    @Test func aLockNotesTheTabTheSceneTheRestScreenAndTheSheet() {
        let r = helper.rig(at: helper.date(5, 22))
        _ = helper.running(r)
        r.model.debugSelectedTab = UIContextNote.tabName(1)
        r.model.diagFromMonitor("life", "data=locked")
        r.model.diag.flush()
        let ui = r.model.active!.diagLog.entries.filter { $0.k == "ui" }
        #expect(ui.count == 1)
        let v = ui[0].v ?? ""
        #expect(v.hasPrefix("tab=town scene="))
        #expect(v.contains(" rest=0 sheet="))           // the sheet is "guide" for a model that never finished the first-run guide
        // other life lines write no ui line
        r.model.diagFromMonitor("life", "data=unlocked")
        r.model.diag.flush()
        #expect(r.model.active!.diagLog.entries.filter { $0.k == "ui" }.count == 1)
    }

    @Test func theUIContextLineIsMadeOfCodeNamesOnly() {
        #expect(UIContextNote.tabName(0) == "today" && UIContextNote.tabName(1) == "town" && UIContextNote.tabName(4) == "parcels")
        #expect(UIContextNote.tabName(2) == "stats" && UIContextNote.tabName(3) == "settings")
        #expect(UIContextNote.text(tab: "stats", scene: "inactive", rest: true, sheet: "guide") == "tab=stats scene=inactive rest=1 sheet=guide")
        #expect(UIContextNote.sceneName(.active) == "active" && UIContextNote.sceneName(.inactive) == "inactive"
                && UIContextNote.sceneName(.background) == "background")
    }

    // MARK: Part B – nothing runs while nobody can see the night screen

    @Test func theNightClockTicksOnlyWhileRunning() {
        let start = Date(timeIntervalSinceReferenceDate: 1000)
        let ticks = Array(NightClock(running: true).entries(from: start, mode: .normal).prefix(4))
        #expect(ticks == (0..<4).map { start.addingTimeInterval(Double($0)) })
        #expect(Array(NightClock(running: false).entries(from: start, mode: .normal)) == [start])        // one entry: now
    }

    /// Counts the evaluations of a `TimelineView(NightClock)` body.
    @MainActor final class Count { var n = 0 }
    struct Probe: View {
        let running: Bool
        let count: Count
        var body: some View {
            TimelineView(NightClock(running: running)) { ctx in
                let _ = count.n += 1
                Text(ctx.date.description)
            }
        }
    }
    @Test func aHostedNightClockEvaluatesOncePerSecondOnlyWhileVisible() async {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let w = scene.map { UIWindow(windowScene: $0) } ?? UIWindow()
        w.frame = CGRect(x: 0, y: 0, width: 200, height: 100)
        func spin(_ s: TimeInterval) async {
            let end = Date().addingTimeInterval(s)
            while Date() < end {
                try? await Task.sleep(for: .milliseconds(30))
                w.rootViewController?.view.setNeedsLayout(); w.rootViewController?.view.layoutIfNeeded()
            }
        }
        let count = Count()
        let probe = Count()
        let model = FlipModel()
        let h = UIHostingController(rootView: FlipHost(model: model, count: count, probe: probe))
        w.rootViewController = h
        w.makeKeyAndVisible()
        defer { w.isHidden = true }
        model.running = true
        await spin(3.8)
        let ticking = count.n
        // an independent probe in the same window (a plain periodic timeline): if it ticks the window hosts, and the
        // checks below are real expectations – a broken `NightClock` then fails them instead of becoming a known issue
        let canHost = probe.n >= 15      // the 0.2 s probe ticks ~19× in the 3.8 s spin: hosting must have lasted nearly all of it
        func checks() async {
            #expect(ticking >= 3, "visible: it ticks once a second")
            model.running = false
            await spin(0.4)
            let atPause = count.n
            await spin(2.2)
            #expect(count.n == atPause, "not visible: no evaluation in 2 s")
            model.running = true
            await spin(0.5)
            #expect(count.n > atPause, "visible again: it evaluates at once")
        }
        if canHost { await checks() } else {
            await withKnownIssue("the hosted window draws nothing in this process", isIntermittent: true) { await checks() }
        }
    }

    @Observable final class FlipModel { var running = true }
    struct FlipHost: View {
        let model: FlipModel
        let count: Count
        let probe: Count
        var body: some View {
            VStack {
                Probe(running: model.running, count: count)
                TimelineView(.periodic(from: .now, by: 0.2)) { ctx in
                    let _ = probe.n += 1
                    Text(ctx.date.description)
                }
            }
        }
    }
}
#endif
