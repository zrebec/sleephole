import Foundation
import SleepCore
import UIKit

/// 17a (B48): the app's own shake recognition. UIKit's `motionShake` is strict and misses gentler shakes, so in the open
/// app, from the wake time while getting up can be confirmed (owner 2026-12-30), CoreMotion is read and `ShakeDetector`
/// decides. A shake on a locked or closed phone does nothing.
@MainActor
final class ShakeListening {
    let motion = MotionShake()
    var detector = ShakeDetector()
    /// The record being listened for (nil = not listening).
    var recordID: String?
    /// The record for which a missing sensor was noted (no second attempt).
    var unavailableID: String?
    /// Where the phone is: the app `fg` (active), `in` (inactive) or `bg` (background), the phone locked or not. Read by
    /// `isOpen` and written into the diagnostic lines (tests replace it).
    var context: () -> (app: String, locked: Bool) = {
        let app = switch UIApplication.shared.applicationState {
        case .active: "fg"
        case .inactive: "in"
        default: "bg"
        }
        return (app, !UIApplication.shared.isProtectedDataAvailable)
    }

    /// SleepHole is on screen on an unlocked phone. Inactive counts on purpose: Control Center or the system alarm's
    /// banner lies over an app that is still open.
    var isOpen: Bool {
        let c = context()
        return c.app != "bg" && !c.locked
    }
}

extension AppModel {
    /// Called from `refresh` (and at once from `appBecameActive`) for the running night / nap: listens in the open app,
    /// from the wake time while getting up can be confirmed (owner 2026-12-30) – also when no alarm sounds any more.
    func updateShakeListening(_ rec: NightRecord, now: Date) {
        guard now >= rec.window.wake, rec.window.canConfirm(at: now), rec.log.confirmedAt == nil else {
            return stopShakeListening(rec, why: "quiet")
        }
        let listening = shakeListening
        guard listening.isOpen else { return stopShakeListening(rec, why: "closed") }
        guard listening.recordID == nil, listening.unavailableID != rec.id,
              servicesEnabled || listening.motion.source != nil else { return }
        listening.detector.reset()
        listening.motion.onSample = { [weak self] s in self?.hearShakeSample(s) }
        guard listening.motion.start(.detector) else {
            listening.unavailableID = rec.id
            diag.note("shake", "listen unavailable")
            return
        }
        listening.recordID = rec.id
        diag.note("shake", "listen start \(shakeContext())")
    }

    /// `why`: confirmed, ended (abandoned / the window), closed (SleepHole is not open) or quiet
    /// (before the wake time, or confirming is over).
    func stopShakeListening(_ rec: NightRecord, why: String) {
        guard shakeListening.recordID == rec.id else { return }
        shakeListening.recordID = nil
        shakeListening.motion.stop(.detector)
        diag.note("shake", "listen stop why=\(why)")
    }

    private func hearShakeSample(_ s: ShakeSample) {
        guard let id = shakeListening.recordID, active?.id == id else { return }
        // every sample: the tick comes only once a second and the phone may be locked in between. Half a shake from
        // before the lock is forgotten, so it never joins one from after the unlock.
        guard shakeListening.isOpen else { return shakeListening.detector.reset() }
        guard let found = shakeListening.detector.feed(s) else { return }
        diag.note("shake", "\(ShakeDetector.line(found)) \(shakeContext())")
        confirm()                                   // UIKit's shake may come too: the second one finds no night
    }

    private func shakeContext() -> String {
        let c = shakeListening.context()
        return "app=\(c.app) lock=\(c.locked ? 1 : 0)"
    }
}
