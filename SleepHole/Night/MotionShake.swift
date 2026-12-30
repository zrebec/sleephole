import CoreMotion
import Foundation
import SleepCore

/// The one CoreMotion reader of the app: the phone's user acceleration at 50 Hz, shared by the shake detector (17a,
/// every build, the open app from the wake time while getting up can be confirmed) and, in Debug builds, the shake
/// recorder and the lab. It never confirms anything itself. The sensor runs while at least one user needs it, and only
/// then. The sample source is injectable so tests run without a sensor.
@MainActor
final class MotionShake {
    /// Starts delivering samples to the handler; returns the function that stops them, or nil when there is no sensor.
    typealias Source = (_ handler: @escaping @MainActor (ShakeSample) -> Void) -> (() -> Void)?

    /// Who needs the samples; each starts and stops on its own.
    enum User { case detector, recorder, lab }

    static let interval: TimeInterval = 1.0 / 50
    private static let manager = CMMotionManager()

    /// nil = the real CoreMotion device motion.
    var source: Source?
    /// The raw samples, for the detector (while `.detector` is started).
    var onSample: ((ShakeSample) -> Void)?
    #if DEBUG
    /// Called with every finished burst (the recorder, 14e1).
    var onBurst: ((ShakeBurst) -> Void)?
    /// The raw samples, for the shake lab (while `.lab` is started).
    var onLabSample: ((ShakeSample) -> Void)?
    private var summarizer = ShakeBurstSummarizer()
    #endif

    private var users: Set<User> = []
    private var stopSource: (() -> Void)?

    var isRunning: Bool { stopSource != nil }
    /// True when there is something to read samples from (an injected source, or a real sensor).
    var isAvailable: Bool { source != nil || Self.manager.isDeviceMotionAvailable }

    /// Returns false when no sensor is available (the simulator).
    @discardableResult
    func start(_ user: User) -> Bool {
        if users.contains(user) { return true }
        if stopSource == nil {
            let handler: @MainActor (ShakeSample) -> Void = { [weak self] s in self?.feed(s) }
            guard let stop = (source ?? Self.coreMotionSource)(handler) else { return false }
            stopSource = stop
        }
        #if DEBUG
        if user == .recorder { summarizer = ShakeBurstSummarizer() }
        #endif
        users.insert(user)
        return true
    }

    /// Stops reading for `user` (the sensor stops with the last one). The recorder's burst in progress is finished and
    /// reported first.
    func stop(_ user: User) {
        guard users.remove(user) != nil else { return }
        if users.isEmpty { stopSource?(); stopSource = nil }
        #if DEBUG
        if user == .recorder, let b = summarizer.finish() { onBurst?(b) }
        #endif
    }

    func feed(_ s: ShakeSample) {
        #if DEBUG
        // the recorder first: the detector may confirm and end the night, and its burst has to include this sample
        if users.contains(.recorder), let b = summarizer.feed(s) { onBurst?(b) }
        if users.contains(.lab) { onLabSample?(s) }
        #endif
        if users.contains(.detector) { onSample?(s) }
    }

    /// CoreMotion device motion: `userAcceleration` (gravity removed), in g. No usage-description key is needed for it.
    static let coreMotionSource: Source = { handler in
        let m = MotionShake.manager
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
