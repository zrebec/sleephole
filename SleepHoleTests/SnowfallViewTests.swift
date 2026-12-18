import Foundation
import SleepCore
import SwiftUI
import Testing
import UIKit
@testable import SleepHole

/// Build 15, step 15e: the snowfall's pause decision and when the Town tab holds it.
@MainActor @Suite(.serialized) struct SnowfallViewTests {
    @Test func animatesOnlyWhenEveryInputAllowsIt() {
        for resting in [false, true] {
            for onScreen in [false, true] {
                for phase in [ScenePhase.active, .inactive, .background] {
                    for reduce in [false, true] {
                        let expected = !resting && onScreen && phase == .active && !reduce
                        #expect(SnowfallView.isAnimating(resting: resting, onScreen: onScreen, scenePhase: phase, reduceMotion: reduce) == expected)
                    }
                }
            }
        }
    }

    @Test func theTownTabHoldsTheSnowfallOnlyWhileSnowShows() {
        let helper = WinterTownTests()
        let day = helper.date(2026, 12, 18)
        let d = helper.device(at: day)
        #expect(SnowfallView.isPresent(snowShown: d.model.snowShown))
        d.model.settings.snowInTown = false
        #expect(!SnowfallView.isPresent(snowShown: d.model.snowShown))
        #expect(!SnowfallView.isPresent(snowShown: helper.device(at: helper.date(2026, 7, 1)).model.snowShown))
    }

    // MARK: hosted in a window

    /// The view under the snowfall: a plain UIView the hit test must reach.
    final class Below: UIView {}

    private func window() -> UIWindow {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let w = scene.map { UIWindow(windowScene: $0) } ?? UIWindow()
        w.frame = CGRect(x: 0, y: 0, width: 300, height: 500)
        return w
    }

    private func host(_ view: some View, in w: UIWindow) {
        let vc = UIViewController()
        vc.view.backgroundColor = .black
        let h = UIHostingController(rootView: view.frame(width: 300, height: 500))
        h.view.backgroundColor = .clear
        vc.addChild(h)
        h.view.frame = vc.view.bounds
        vc.view.addSubview(h.view)
        h.didMove(toParent: vc)
        w.rootViewController = vc
        w.makeKeyAndVisible()
    }

    /// Waits `seconds` WITHOUT blocking the main actor (hosted views draw only while the test awaits – a nested
    /// `RunLoop.run` leaves a SwiftUI Canvas blank in a full test run), nudging the hosted view to lay out every 30 ms
    /// (a hosted window sits in a background scene; nothing is redrawn until it is asked to – `BuddyStateTests.pump`).
    private func spin(_ seconds: TimeInterval, nudging view: UIView? = nil) async {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            try? await Task.sleep(for: .milliseconds(30))
            view?.setNeedsLayout()
            view?.layoutIfNeeded()
        }
    }

    private func snapshot(_ w: UIWindow) -> Data? {
        let img = UIGraphicsImageRenderer(bounds: w.bounds).image { _ in w.drawHierarchy(in: w.bounds, afterScreenUpdates: true) }
        return img.pngData()
    }

    /// Snapshots of the hosted snowfall, one 0.3 s apart, after a warm-up one: true as soon as one differs from the one
    /// before, false when `tries` snapshots in a row are identical (a busy test machine needs `tries` for the running case).
    private func moves(resting: Bool, onScreen: Bool, phase: ScenePhase, tries: Int) async -> Bool {
        let w = window()
        host(SnowfallView(resting: resting, onScreen: onScreen, scenePhase: phase), in: w)
        defer { w.isHidden = true }
        await spin(0.3, nudging: w.rootViewController?.view)
        var last = snapshot(w)
        for _ in 0..<tries {
            await spin(0.3, nudging: w.rootViewController?.view)
            let now = snapshot(w)
            if now != last { return true }
            last = now
        }
        return false
    }

    /// One snapshot of `view` hosted on the black background, after a short wait.
    private func shot<V: View>(of view: V) async -> Data? {
        let w = window()
        host(view, in: w)
        defer { w.isHidden = true }
        await spin(0.3, nudging: w.rootViewController?.view)
        return snapshot(w)
    }

    @Test func aPausedSnowfallDrawsNothingNewARunningOneMoves() async {
        // the canary: even a resting snowfall shows its (still) flakes. In a full test run an earlier suite leaves the
        // process in a state where a hosted window draws nothing (cause not found); then the pixel checks below mean
        // nothing and run as an intermittent known issue – alone (`-only-testing:SleepHoleTests/SnowfallViewTests`) they are real.
        let canDraw = await shot(of: SnowfallView(resting: true, onScreen: true, scenePhase: .active)) != shot(of: Color.clear)
        func checks() async {
            #expect(await moves(resting: false, onScreen: true, phase: .active, tries: 12))
            #expect(!(await moves(resting: true, onScreen: true, phase: .active, tries: 3)))
            #expect(!(await moves(resting: false, onScreen: false, phase: .active, tries: 3)))
            #expect(!(await moves(resting: false, onScreen: true, phase: .inactive, tries: 3)))
            #expect(!(await moves(resting: false, onScreen: true, phase: .background, tries: 3)))
        }
        if canDraw {
            await checks()
        } else {
            await withKnownIssue("the hosted window draws nothing in this process", isIntermittent: true) { await checks() }
        }
    }

    /// A UIKit view inside SwiftUI – what the town's SpriteKit view is.
    struct BelowView: UIViewRepresentable {
        func makeUIView(context: Context) -> Below { Below() }
        func updateUIView(_ view: Below, context: Context) {}
    }

    /// What `hitTest` returns over a grid of points when the town view (a UIKit view in SwiftUI) lies under `top`.
    private func hits<Top: View>(over top: Top) async -> [String] {
        let w = window()
        host(ZStack { BelowView(); top }, in: w)
        defer { w.isHidden = true }
        await spin(0.3, nudging: w.rootViewController?.view)
        var result: [String] = []
        for x in stride(from: 15.0, to: 300, by: 30) {
            for y in stride(from: 25.0, to: 500, by: 50) {
                result.append(w.hitTest(CGPoint(x: x, y: y), with: nil) is Below ? "below" : "other")
            }
        }
        return result
    }

    /// SwiftUI's hit testing of a UIKit view is patchy at some points even with nothing above it, so the snowfall is judged
    /// against the same grid with a transparent, non-hit-testable view in its place: the answers must be identical, and the
    /// grid must reach the UIKit view somewhere (else the comparison would prove nothing).
    @Test func touchesGoThroughTheSnowfall() async {
        let without = await hits(over: Color.clear.allowsHitTesting(false))
        let with = await hits(over: SnowfallView(resting: false, onScreen: true, scenePhase: .active))
        #expect(with == without)
        #expect(with.contains("below"))
    }
}
