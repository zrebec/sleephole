import Foundation

/// One snowflake at one moment (points, origin top-left).
public struct Snowflake: Equatable, Sendable {
    public let x, y: Double
    /// 0.8 … 2.2 pt.
    public let radius: Double
    /// 0.45 … 0.9.
    public let opacity: Double
}

/// The gentle snow over the Town tab (build 15, owner 2026-12-17: "always gently"). The motion is a pure function of time,
/// like the night sky's effects – no state, no random generator at run time: each flake's column, depth, speed, sway and
/// phase come from a fixed hash of its index.
public enum Snowfall {
    /// About one flake per 5 000 pt², at least 40, at most 110.
    public static func count(width: Double, height: Double) -> Int {
        let area = max(width, 0) * max(height, 0) / 5_000
        guard area.isFinite else { return area > 0 ? 110 : 40 }          // infinite → the most, NaN → the least
        return Int(min(110, max(40, area.rounded())))
    }

    /// A flake leaves below the bottom edge and comes back above the top edge, this far outside the visible area.
    static let margin = 12.0
    /// The largest sideways sway, in points.
    static let maxSway = 6.0

    /// splitmix64 – a fixed, platform-independent hash; `salt` gives each property its own number.
    private static func unit(_ index: Int, _ salt: UInt64) -> Double {
        var z = UInt64(truncatingIfNeeded: index) &* 0x9E37_79B9_7F4A_7C15 &+ salt &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z ^= z >> 31
        return Double(z >> 11) / Double(1 << 53)
    }

    /// Every flake at `time` seconds; `pace` slows everything (the app passes `Motion.pace`: 2 = half the speed).
    /// At `time = 0` the flakes are already spread over the whole area (the still picture for Reduce Motion).
    public static func flakes(at time: Double, width: Double, height: Double, pace: Double = 1) -> [Snowflake] {
        let n = count(width: width, height: height)
        let t = time / max(pace, 0.001)
        let span = max(height, 1) + 2 * margin
        return (0..<n).map { i in
            let depth = min(2, Int(unit(i, 1) * 3))                       // 0 far … 2 near
            let k = unit(i, 2)                                            // position inside the depth's range
            let radius = [0.8, 1.3, 1.8][depth] + k * 0.4
            let opacity = [0.45, 0.6, 0.75][depth] + unit(i, 3) * 0.15
            let speed = [18.0, 28, 38][depth] + k * [8.0, 8, 7][depth]    // 18 … 45 pt/s
            let sway = 2 + unit(i, 4) * (maxSway - 2)
            let swayRate = 0.3 + unit(i, 5) * 0.5                         // rad/s
            let phase = unit(i, 6) * 2 * Double.pi
            // golden-ratio spacing keeps the start heights evenly spread whatever the count
            var start = (Double(i) * 0.618_033_988_749_895 + unit(i, 7) * 0.05).truncatingRemainder(dividingBy: 1)
            if start < 0 { start += 1 }
            var along = (start * span + speed * t).truncatingRemainder(dividingBy: span)
            if along < 0 { along += span }
            let x = unit(i, 8) * width + sway * sin(swayRate * t + phase)
            return Snowflake(x: x, y: along - margin, radius: radius, opacity: opacity)
        }
    }
}
