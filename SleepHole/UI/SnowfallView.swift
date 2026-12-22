import SleepCore
import SwiftUI

/// Build 15, step 15e: the gentle snow over the Town tab. A pure function of the time (`Snowfall.flakes`), drawn by a
/// `Canvas` inside a `TimelineView` – no state, no timer, no `Task`, no implicit animation. The timeline is paused whenever
/// the town itself is paused, so a resting or hidden app does no snow work at all (build 13's battery rule, plan B65).
struct SnowfallView: View {
    /// The four inputs of the pause decision, kept as plain values so the decision can be tested.
    let resting: Bool
    let onScreen: Bool
    let scenePhase: ScenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// True when the flakes move; false = the timeline is paused (rest screen, tab not shown, app not active, Reduce Motion).
    static func isAnimating(resting: Bool, onScreen: Bool, scenePhase: ScenePhase, reduceMotion: Bool) -> Bool {
        !resting && onScreen && scenePhase == .active && !reduceMotion
    }

    /// The Town tab holds the snowfall exactly while the snow shows (the Settings switch and the season both feed `snowShown`).
    static func isPresent(snowShown: Bool) -> Bool { snowShown }

    var body: some View {
        let animating = Self.isAnimating(resting: resting, onScreen: onScreen, scenePhase: scenePhase, reduceMotion: reduceMotion)
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !animating)) { ctx in
            // Reduce Motion: the still picture (time 0); otherwise a paused timeline simply keeps its last date
            let t = reduceMotion ? 0 : ctx.date.timeIntervalSinceReferenceDate
            Canvas { gc, size in
                for f in Snowfall.flakes(at: t, width: size.width, height: size.height, pace: Motion.pace) {
                    let r = f.radius
                    let rect = CGRect(x: f.x - r, y: f.y - r, width: 2 * r, height: 2 * r)
                    // over the white town a flake must stay a soft white dot, never a ring: a faint cool shadow UNDER it
                    // (shifted down, not larger on every side), a slightly larger soft white edge, then the white core
                    gc.fill(Path(ellipseIn: rect.offsetBy(dx: 0.3, dy: 1.0)), with: .color(Color(red: 0.5, green: 0.6, blue: 0.78).opacity(f.opacity * 0.25)))
                    gc.fill(Path(ellipseIn: rect.insetBy(dx: -0.6, dy: -0.6)), with: .color(.white.opacity(f.opacity * 0.35)))
                    gc.fill(Path(ellipseIn: rect), with: .color(.white.opacity(f.opacity)))
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
