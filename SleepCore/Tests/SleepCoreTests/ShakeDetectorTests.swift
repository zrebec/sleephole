import Foundation
import Testing
@testable import SleepCore

/// Build 17a (B48): the streaming shake detector, driven by synthetic series.
@Suite struct ShakeDetectorTests {
    /// A sine on one axis (or x + y for a diagonal shake): `hz`, `amp` g, `seconds` long, starting at `t0`.
    func sine(hz: Double, amp: Double, seconds: Double, t0: Double = 0, rate: Double = 50,
              axis: ShakeAxis = .x) -> [ShakeSample] {
        (0..<Int(seconds * rate)).map { i in
            let t = Double(i) / rate
            let v = amp * sin(2 * .pi * hz * t + 0.3)
            return ShakeSample(t: t0 + t, x: axis == .x ? v : 0, y: axis == .y ? v : 0, z: axis == .z ? v : 0)
        }
    }

    /// Alternating lobes of `amp` g on x, one every `every` seconds, each held for one sample.
    func lobes(_ n: Int, every: Double, amp: Double, t0: Double = 0) -> [ShakeSample] {
        var out: [ShakeSample] = []
        let step = 0.02
        for i in 0..<n {
            let t = t0 + Double(i) * every
            out.append(ShakeSample(t: t, x: i % 2 == 0 ? amp : -amp, y: 0, z: 0))
            var q = t + step
            while q < t + every - step / 2 { out.append(ShakeSample(t: q, x: 0, y: 0, z: 0)); q += step }
        }
        return out
    }

    /// The first detection of a series and the time of the sample that made it.
    func run(_ samples: [ShakeSample], _ d: inout ShakeDetector) -> [(Detection: ShakeDetector.Detection, at: Double)] {
        samples.compactMap { s in d.feed(s).map { ($0, s.t) } }
    }

    func detections(_ samples: [ShakeSample]) -> [(Detection: ShakeDetector.Detection, at: Double)] {
        var d = ShakeDetector()
        return run(samples, &d)
    }

    // MARK: recognised

    @Test func aBriskShakeIsRecognisedSoon() {
        let out = detections(sine(hz: 3.3, amp: 1.8, seconds: 3))
        #expect(out.count == 1)
        #expect(out[0].Detection.axis == .x)
        #expect(out[0].Detection.reversals == 6)
        #expect(out[0].Detection.peak > 1.7 && out[0].Detection.peak <= 1.8)
        #expect(out[0].at <= 1.2)
        #expect(out[0].Detection.duration > 0.7 && out[0].Detection.duration < 1.0)
    }

    @Test func aWeakRealOneIsRecognised() {
        #expect(detections(sine(hz: 2.6, amp: 1.3, seconds: 3)).count == 1)
    }

    @Test func everyAxisWorks() {
        for axis in [ShakeAxis.x, .y, .z] {
            let out = detections(sine(hz: 4, amp: 1.5, seconds: 2, axis: axis))
            #expect(out.count == 1, "\(axis)")
            #expect(out.first?.Detection.axis == axis)
        }
    }

    @Test func aDiagonalShakeWorks() {
        let s = (0..<150).map { i -> ShakeSample in
            let t = Double(i) / 50
            let v = 1.0 * sin(2 * .pi * 4 * t + 0.3)
            return ShakeSample(t: t, x: v, y: v, z: 0)
        }
        let out = detections(s)
        #expect(out.count == 1)
        #expect((out.first?.Detection.peak ?? 0) > 1.3)
    }

    @Test func bothSampleRatesWork() {
        for rate in [50.0, 25.0] {
            #expect(detections(sine(hz: 3.3, amp: 1.8, seconds: 3, rate: rate)).count == 1, "\(rate)")
        }
    }

    // MARK: not recognised

    @Test func singleJerksWithOneOrTwoReversalsAreNot() {
        #expect(detections(lobes(2, every: 0.2, amp: 2.8)).isEmpty)       // 1 reversal
        #expect(detections(lobes(3, every: 0.2, amp: 2.8)).isEmpty)       // 2 reversals
    }

    @Test func aSlowSwingIsNot() {
        #expect(detections(sine(hz: 1, amp: 2.0, seconds: 8)).isEmpty)
    }

    @Test func walkingIsNot() {
        #expect(detections(sine(hz: 2, amp: 0.4, seconds: 20)).isEmpty)
    }

    @Test func sixReversalsOverThreeSecondsAreNot() {
        #expect(detections(lobes(7, every: 0.5, amp: 1.8)).isEmpty)
    }

    @Test func manyReversalsWithAWeakPeakAreNot() {
        #expect(detections(sine(hz: 4, amp: 0.9, seconds: 4)).isEmpty)
    }

    @Test func fiveReversalsAreNotAndTheSixthIs() {
        #expect(detections(lobes(6, every: 0.2, amp: 1.5)).isEmpty)
        #expect(detections(lobes(7, every: 0.2, amp: 1.5)).count == 1)
    }

    @Test func thePeakMustBeWithinTheWindow() {
        // one hard jerk, two seconds later six gentle reversals
        let hard = [ShakeSample(t: 0, x: 0, y: 2.5, z: 0)]
        let s = hard + (1..<100).map { ShakeSample(t: Double($0) / 50, x: 0, y: 0, z: 0) }
            + lobes(8, every: 0.2, amp: 0.8, t0: 2.0)
        #expect(detections(s).isEmpty)
    }

    // MARK: gaps, reset, noise

    @Test func aGapStartsOver() {
        let a = lobes(4, every: 0.2, amp: 1.5)                            // 3 reversals
        let b = lobes(4, every: 0.2, amp: 1.5, t0: 1.3)                   // 0.5+ s later
        #expect(detections(a + b).isEmpty)
        let joined = lobes(4, every: 0.2, amp: 1.5) + lobes(4, every: 0.2, amp: 1.5, t0: 0.8)
        #expect(detections(joined).count == 1)
    }

    @Test func timeGoingBackwardsStartsOver() {
        let a = lobes(4, every: 0.2, amp: 1.5, t0: 100)
        let b = lobes(4, every: 0.2, amp: 1.5, t0: 50)
        #expect(detections(a + b).isEmpty)
    }

    @Test func itReportsOnceUntilReset() {
        var d = ShakeDetector()
        #expect(run(sine(hz: 4, amp: 1.5, seconds: 5), &d).count == 1)
        // not re-armed by a gap either
        #expect(run(sine(hz: 4, amp: 1.5, seconds: 2, t0: 10), &d).isEmpty)
        d.reset()
        #expect(run(sine(hz: 4, amp: 1.5, seconds: 2, t0: 20), &d).count == 1)
    }

    @Test func noiseAroundZeroNeitherAddsNorLosesReversals() {
        // 6 lobes (5 reversals) with ±0.45 g noise in every pause: not recognised; the 7th lobe recognises it
        func noisy(_ n: Int) -> [ShakeSample] {
            lobes(n, every: 0.2, amp: 1.5).enumerated().map { i, s in
                s.x == 0 ? ShakeSample(t: s.t, x: i % 2 == 0 ? 0.45 : -0.45, y: 0, z: 0) : s
            }
        }
        #expect(detections(noisy(6)).isEmpty)
        let seven = detections(noisy(7))
        #expect(seven.count == 1 && seven[0].Detection.reversals == 6)
    }

    @Test func theLineFormat() {
        let d = ShakeDetector.Detection(axis: .x, reversals: 6, peak: 2.1, duration: 0.921)
        #expect(ShakeDetector.line(d) == "detect axis=x rev=6 peak=2.10 in=0.92")
    }
}
