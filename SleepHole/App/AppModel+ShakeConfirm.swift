import Foundation
import SleepCore
import UIKit

/// 17a (B48): the app's own shake recognition. UIKit's `motionShake` is strict and never fires on a locked phone, so
/// while the alarm rings – and only then (owner's rule) – CoreMotion is read and `ShakeDetector` decides.
@MainActor
final class ShakeListening {
    let motion = MotionShake()
    var detector = ShakeDetector()
    /// The record being listened for (nil = not listening).
    var recordID: String?
    /// The record for which a missing sensor was noted (no second attempt).
    var unavailableID: String?
    /// Where the phone is, for the diagnostic lines: the app in front or not, the phone locked or not (tests replace it).
    var context: () -> (app: String, locked: Bool) = {
        (UIApplication.shared.applicationState == .active ? "fg" : "bg", !UIApplication.shared.isProtectedDataAvailable)
    }
}

extension AppModel {
    /// Called from `refresh` for the running night / nap: listens from the wake time while something rings – our own
    /// alarm's minutes, or the system alarm after them.
    func updateShakeListening(_ rec: NightRecord, now: Date) {
        guard now >= rec.window.wake, rec.window.canConfirm(at: now), rec.log.confirmedAt == nil,
              // the system alarm is asked only after our own minutes: it is an IPC call
              now < rec.wake + rec.rules.alarmDuration || systemAlarm.isRinging else {
            stopShakeListening(rec, why: "quiet")
            return
        }
        let listening = shakeListening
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

    /// `why`: confirmed, ended (abandoned / the window) or quiet (nothing rings any more).
    func stopShakeListening(_ rec: NightRecord, why: String) {
        guard shakeListening.recordID == rec.id else { return }
        shakeListening.recordID = nil
        shakeListening.motion.stop(.detector)
        diag.note("shake", "listen stop why=\(why)")
    }

    private func hearShakeSample(_ s: ShakeSample) {
        guard let id = shakeListening.recordID, active?.id == id,
              let found = shakeListening.detector.feed(s) else { return }
        diag.note("shake", "\(ShakeDetector.line(found)) \(shakeContext())")
        confirm()                                   // UIKit's shake may come too: the second one finds no night
    }

    private func shakeContext() -> String {
        let c = shakeListening.context()
        return "app=\(c.app) lock=\(c.locked ? 1 : 0)"
    }
}
