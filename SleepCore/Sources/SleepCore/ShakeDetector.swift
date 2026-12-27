import Foundation

/// 17a (B48): recognises a deliberate shake in a stream of user-acceleration samples (gravity removed, in g).
///
/// Per axis, with hysteresis: the axis is "high" once its component reaches +`swing`, "low" once it reaches −`swing`;
/// every change high→low or low→high is one reversal. `reversalsNeeded` reversals on ONE axis within `window` seconds,
/// with the largest |a| of those seconds at least `minimumPeak`, is a shake. It reports once, until `reset()`.
public struct ShakeDetector: Sendable {
    /// A component (g) at or beyond ±this puts its axis "high" / "low"; anything smaller changes nothing (hysteresis).
    public static let swing = 0.5
    /// Direction reversals on one axis that make a shake (the owner's real ones have 11–38; everything else at most 1).
    public static let reversalsNeeded = 6
    /// The reversals (and the peak) must be this recent, in seconds.
    public static let window: TimeInterval = 1.5
    /// The largest |a| (g) within the window must reach this.
    public static let minimumPeak = 1.0
    /// A gap between two samples longer than this (seconds), or time going backwards, starts everything over.
    public static let maxGap: TimeInterval = 0.5

    /// What a recognised shake was like – for the diagnostic line.
    public struct Detection: Equatable, Sendable {
        public var axis: ShakeAxis
        public var reversals: Int
        public var peak: Double
        /// From the first counted reversal to the detection, in seconds.
        public var duration: TimeInterval
        public init(axis: ShakeAxis, reversals: Int, peak: Double, duration: TimeInterval) {
            self.axis = axis; self.reversals = reversals; self.peak = peak; self.duration = duration
        }
    }

    private struct Axis: Sendable {
        var side = 0                            // +1 high, -1 low, 0 not yet either
        var reversals: [TimeInterval] = []      // times within the window

        mutating func feed(_ v: Double, at t: TimeInterval) {
            reversals.removeAll { $0 < t - ShakeDetector.window }
            let new = v >= ShakeDetector.swing ? 1 : (v <= -ShakeDetector.swing ? -1 : side)
            if side != 0, new != side { reversals.append(t) }
            side = new
        }
    }

    private var axes = [Axis(), Axis(), Axis()]
    private var magnitudes: [(t: TimeInterval, m: Double)] = []      // within the window
    private var last: TimeInterval?
    private var reported = false

    public init() {}

    /// Re-arms the detector and forgets everything.
    public mutating func reset() { self = ShakeDetector() }

    /// Feeds one sample; returns the detection when this sample completed a shake.
    public mutating func feed(_ s: ShakeSample) -> Detection? {
        if let last, s.t - last > Self.maxGap || s.t < last {
            axes = [Axis(), Axis(), Axis()]
            magnitudes = []
        }
        last = s.t
        guard !reported else { return nil }
        magnitudes.removeAll { $0.t < s.t - Self.window }
        magnitudes.append((s.t, s.magnitude))
        for (i, v) in [s.x, s.y, s.z].enumerated() { axes[i].feed(v, at: s.t) }

        let i = axes.indices.max { axes[$0].reversals.count < axes[$1].reversals.count } ?? 0
        let count = axes[i].reversals.count
        guard count >= Self.reversalsNeeded, let first = axes[i].reversals.first,
              let peak = magnitudes.map(\.m).max(), peak >= Self.minimumPeak else { return nil }
        reported = true
        return Detection(axis: [ShakeAxis.x, .y, .z][i], reversals: count, peak: peak, duration: s.t - first)
    }

    /// The diagnostic line, e.g. `detect axis=x rev=6 peak=2.10 in=0.92` (digits only, no locale).
    public static func line(_ d: Detection) -> String {
        "detect axis=\(d.axis.rawValue) rev=\(d.reversals) peak=\(ShakeBurstSummarizer.number(d.peak, 2)) "
            + "in=\(ShakeBurstSummarizer.number(d.duration, 2))"
    }
}
