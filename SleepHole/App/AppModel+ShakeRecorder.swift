#if DEBUG   // 14e1 (B48): Debug builds only – Release / TestFlight never start CoreMotion for the recorder
import Foundation
import SleepCore

/// The recorder's bookkeeping for the night / nap being recorded.
@MainActor
final class ShakeRecording {
    /// The sensor and the phone's state are shared with the detector (17a).
    private let listening: ShakeListening
    var motion: MotionShake { listening.motion }
    /// The record being recorded (nil = not recording).
    var recordID: String?
    /// `shake` lines written for it (bursts and UIKit phases; the `rec` lines and `capped` are not counted).
    var lines = 0
    var capNoted = false
    var observers: [NSObjectProtocol] = []
    /// Where the phone is, for the line (tests replace it).
    var context: () -> (app: String, locked: Bool) {
        get { listening.context }
        set { listening.context = newValue }
    }

    init(listening: ShakeListening) { self.listening = listening }
}

extension AppModel {
    /// At most this many burst / UIKit lines per night or nap; then one `capped` line and nothing more.
    static let shakeLineCap = 40

    /// The recorder runs from the moment confirming opens until the night / nap ends (see `refresh` and `finalize`).
    /// It reports only: nothing here confirms a night, and `.deviceDidShake` is still posted by UIKit alone.
    func startShakeRecorderIfDue(_ rec: NightRecord, now: Date) {
        guard shake.recordID == nil, rec.log.confirmedAt == nil, rec.window.canConfirm(at: now),
              servicesEnabled || shake.motion.source != nil, diag.record === rec else { return }
        shake.motion.onBurst = { [weak self] b in self?.noteShakeBurst(b) }
        guard shake.motion.start(.recorder) else {
            diag.note("shake", "rec unavailable")
            shake.recordID = rec.id                  // noted once; no second attempt this night
            return
        }
        let stored = rec.diagLog.entries.filter { $0.k == "shake" }
        // only the recorder's burst and UIKit lines count towards the cap (not `rec`, `capped`, the detector's lines)
        shake.lines = stored.filter { ($0.v ?? "").hasPrefix("dur=") || ($0.v ?? "").hasPrefix("uikit ") }.count
        shake.capNoted = stored.contains { $0.v == "capped" }
        shake.recordID = rec.id
        diag.note("shake", "rec start app=\(shake.context().app)")
    }

    /// Stops the recorder when the night / nap is finalized (confirmed, abandoned or the window ended).
    func stopShakeRecorder(_ rec: NightRecord, now: Date) {
        guard shake.recordID == rec.id else { return }
        shake.motion.stop(.recorder)                 // finishes the burst in progress (reported first)
        let why = rec.log.confirmedAt != nil ? "confirmed" : (now > rec.window.confirmLateUntil ? "window" : "ended")
        diag.note("shake", "rec stop why=\(why)")
        shake.recordID = nil
    }

    private func noteShakeBurst(_ b: ShakeBurst) {
        guard b.matters else { return }
        let c = shake.context()
        noteShakeLine("\(ShakeBurstSummarizer.line(b)) app=\(c.app) rest=\(rest.resting ? 1 : 0) lock=\(c.locked ? 1 : 0)")
    }

    /// UIKit's own shake phases while a night / nap is tracked – logged, never acted on.
    func installShakePhaseObservers() {
        func observe(_ name: Notification.Name, _ phase: String) {
            let t = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.diag.isTracking else { return }
                    let c = self.shake.context()
                    self.noteShakeLine("uikit phase=\(phase) app=\(c.app) rest=\(self.rest.resting ? 1 : 0)")
                }
            }
            shake.observers.append(t)
        }
        observe(.deviceShakeBegan, "began")
        observe(.deviceDidShake, "ended")
        observe(.deviceShakeCancelled, "cancelled")
    }

    private func noteShakeLine(_ line: String) {
        if shake.lines >= Self.shakeLineCap {
            if !shake.capNoted { shake.capNoted = true; diag.note("shake", "capped") }
            return
        }
        shake.lines += 1
        diag.note("shake", line)
    }
}
#endif
