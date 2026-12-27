import Foundation

/// 14e1 (B48): the shake RECORDER's pure core. It cuts a stream of user-acceleration samples into bursts and summarizes
/// each one, so the owner's real shakes (and the ones UIKit misses) can be read from the diagnostic track. It decides
/// nothing – no night is ever confirmed from it; `ShakeDetector` is the detector built from the recordings.
public struct ShakeSample: Equatable, Sendable {
    public var t: TimeInterval
    public var x: Double
    public var y: Double
    public var z: Double
    public init(t: TimeInterval, x: Double, y: Double, z: Double) {
        self.t = t; self.x = x; self.y = y; self.z = z
    }
    /// |a| in g.
    public var magnitude: Double { (x * x + y * y + z * z).squareRoot() }
}

public enum ShakeAxis: String, Equatable, Sendable { case x, y, z }

/// One finished burst of motion.
public struct ShakeBurst: Equatable, Sendable {
    /// Time of the first sample at or above the start threshold.
    public var start: TimeInterval
    /// From the first to the last sample at or above the start threshold, in seconds.
    public var duration: TimeInterval
    /// Samples from the first to the last one at or above the start threshold.
    public var samples: Int
    /// The largest |a| in g.
    public var peak: Double
    /// The axis with the largest summed |component|.
    public var axis: ShakeAxis
    /// Direction reversals on the dominant axis whose peaks on BOTH sides reach the low / mid / high threshold.
    public var reversalsLow: Int
    public var reversalsMid: Int
    public var reversalsHigh: Int
    /// Reversals per second at the low threshold.
    public var reversalRate: Double

    /// Whether the burst is worth a diagnostic line: a clear peak or at least one real reversal.
    public var matters: Bool { peak >= ShakeBurstSummarizer.lineMinimumPeak || reversalsLow >= 1 }
}

public struct ShakeBurstSummarizer: Sendable {
    /// STARTING POINT, to be tuned from the owner's recordings: |a| (g) at or above which a burst starts and goes on.
    public static let startThreshold = 0.3
    /// STARTING POINT: seconds below the start threshold that end a burst.
    public static let quietToEnd: TimeInterval = 0.4
    /// STARTING POINT: a gap between two samples longer than this (seconds) ends a burst at once.
    public static let maxGap: TimeInterval = 0.5
    /// STARTING POINTS: a reversal counts at a level when the peaks on both sides reach it (g): low / mid / high.
    public static let reversalThresholds: [Double] = [0.5, 0.8, 1.2]
    /// STARTING POINT: bursts below this peak (g) with no reversal are not written to the track.
    public static let lineMinimumPeak = 0.4

    private var burst: [ShakeSample] = []
    private var lastAbove = 0           // index in `burst` of the last sample at or above the start threshold

    public init() {}

    public var isInBurst: Bool { !burst.isEmpty }

    /// Feeds one sample; returns a burst when this sample finished one.
    public mutating func feed(_ s: ShakeSample) -> ShakeBurst? {
        var finished: ShakeBurst?
        if let last = burst.last, s.t - last.t > Self.maxGap || s.t < last.t {
            finished = close()
        }
        if burst.isEmpty {
            if s.magnitude >= Self.startThreshold { burst = [s]; lastAbove = 0 }
            return finished
        }
        burst.append(s)
        if s.magnitude >= Self.startThreshold {
            lastAbove = burst.count - 1
        } else if s.t - burst[lastAbove].t > Self.quietToEnd {
            return close()
        }
        return finished
    }

    /// Ends the stream (the recorder stops): the burst in progress, if any.
    public mutating func finish() -> ShakeBurst? { close() }

    /// All bursts of a recorded series.
    public static func bursts(in samples: [ShakeSample]) -> [ShakeBurst] {
        var me = ShakeBurstSummarizer()
        var out = samples.compactMap { me.feed($0) }
        if let b = me.finish() { out.append(b) }
        return out
    }

    private mutating func close() -> ShakeBurst? {
        defer { burst = []; lastAbove = 0 }
        guard !burst.isEmpty else { return nil }
        let s = Array(burst[0...lastAbove])
        return Self.summarize(s)
    }

    static func summarize(_ s: [ShakeSample]) -> ShakeBurst {
        let sums = (s.reduce(0) { $0 + abs($1.x) }, s.reduce(0) { $0 + abs($1.y) }, s.reduce(0) { $0 + abs($1.z) })
        let axis: ShakeAxis = sums.0 >= sums.1 && sums.0 >= sums.2 ? .x : (sums.1 >= sums.2 ? .y : .z)
        let values: [Double] = s.map { axis == .x ? $0.x : (axis == .y ? $0.y : $0.z) }
        // lobes: runs of one sign on the dominant axis, each with its peak |value|
        var peaks: [Double] = []
        var sign = 0
        for v in values where v != 0 {
            let sg = v > 0 ? 1 : -1
            if sg != sign { peaks.append(0); sign = sg }
            peaks[peaks.count - 1] = max(peaks[peaks.count - 1], abs(v))
        }
        func reversals(_ level: Double) -> Int {
            guard peaks.count >= 2 else { return 0 }
            return (1..<peaks.count).filter { peaks[$0 - 1] >= level && peaks[$0] >= level }.count
        }
        let low = reversals(reversalThresholds[0])
        let duration = (s.last?.t ?? 0) - (s.first?.t ?? 0)
        return ShakeBurst(start: s.first?.t ?? 0, duration: duration, samples: s.count,
                          peak: s.map(\.magnitude).max() ?? 0, axis: axis,
                          reversalsLow: low, reversalsMid: reversals(reversalThresholds[1]),
                          reversalsHigh: reversals(reversalThresholds[2]),
                          reversalRate: duration > 0 ? Double(low) / duration : 0)
    }

    /// A number with `d` decimals, digits only (no locale), for the diagnostic lines.
    static func number(_ v: Double, _ d: Int) -> String {
        let m = pow(10.0, Double(d))
        let r = (v * m).rounded() / m
        let whole = Int(r)
        let frac = Int(((r - Double(whole)) * m).rounded())
        return d == 0 ? "\(whole)" : "\(whole).\(String(frac).leftPad(d))"
    }

    /// The diagnostic line of a burst, e.g. `dur=1.20 n=60 peak=1.84 axis=x rev=7/5/2 hz=5.8` (digits only, no locale).
    public static func line(_ b: ShakeBurst) -> String {
        return "dur=\(number(b.duration, 2)) n=\(b.samples) peak=\(number(b.peak, 2)) axis=\(b.axis.rawValue) "
            + "rev=\(b.reversalsLow)/\(b.reversalsMid)/\(b.reversalsHigh) hz=\(number(b.reversalRate, 1))"
    }
}

private extension String {
    func leftPad(_ n: Int) -> String { String(repeating: "0", count: max(0, n - count)) + self }
}
