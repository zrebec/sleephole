#if DEBUG   // 14e1 (B48): the shake RECORDER runs in Debug builds only – Release / TestFlight never start CoreMotion for it
import CoreMotion
import Foundation
import SleepCore

/// Reads the phone's user acceleration at 50 Hz and cuts it into bursts with `ShakeBurstSummarizer`. It only REPORTS: it
/// never confirms a night and never posts `.deviceDidShake` (step 14e2 builds the real detector from the recordings).
/// The sample source is injectable so tests run without a sensor.
@MainActor
final class MotionShake {
    /// Starts delivering samples to the handler; returns the function that stops them, or nil when there is no sensor.
    typealias Source = (_ handler: @escaping @MainActor (ShakeSample) -> Void) -> (() -> Void)?

    static let interval: TimeInterval = 1.0 / 50

    /// nil = the real CoreMotion device motion.
    var source: Source?
    /// Called with every finished burst.
    var onBurst: ((ShakeBurst) -> Void)?

    private(set) var isRunning = false
    private var summarizer = ShakeBurstSummarizer()
    private var stopSource: (() -> Void)?

    /// True when there is something to read samples from (an injected source, or a real sensor).
    var isAvailable: Bool { source != nil || CMMotionManager().isDeviceMotionAvailable }

    /// Returns false when no sensor is available (the simulator).
    @discardableResult
    func start() -> Bool {
        guard !isRunning else { return true }
        summarizer = ShakeBurstSummarizer()
        let handler: @MainActor (ShakeSample) -> Void = { [weak self] s in self?.feed(s) }
        guard let stop = (source ?? Self.coreMotionSource)(handler) else { return false }
        stopSource = stop
        isRunning = true
        return true
    }

    /// Stops reading; the burst in progress is finished and reported first.
    func stop() {
        guard isRunning else { return }
        stopSource?(); stopSource = nil
        isRunning = false
        if let b = summarizer.finish() { onBurst?(b) }
    }

    func feed(_ s: ShakeSample) {
        guard isRunning else { return }
        if let b = summarizer.feed(s) { onBurst?(b) }
    }

    /// CoreMotion device motion: `userAcceleration` (gravity removed), in g. No usage-description key is needed for it.
    static let coreMotionSource: Source = { handler in
        let m = CMMotionManager()
        guard m.isDeviceMotionAvailable else { return nil }
        m.deviceMotionUpdateInterval = interval
        m.startDeviceMotionUpdates(to: .main) { d, _ in
            guard let d else { return }
            let s = ShakeSample(t: d.timestamp, x: d.userAcceleration.x, y: d.userAcceleration.y, z: d.userAcceleration.z)
            MainActor.assumeIsolated { handler(s) }
        }
        return { m.stopDeviceMotionUpdates() }
    }
}
#endif
