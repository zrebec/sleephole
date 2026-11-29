import Foundation
import Testing
@testable import SleepCore

/// 14e1 (B48): the shake recorder's summarizer, driven by synthetic 50 Hz series.
@Suite struct ShakeBurstTests {
    /// A sine on the x axis: `hz`, `amp` g, `seconds` long, starting at `t0`.
    func sine(hz: Double, amp: Double, seconds: Double, t0: Double = 0, rate: Double = 50) -> [ShakeSample] {
        (0..<Int(seconds * rate)).map { i in
            let t = Double(i) / rate
            return ShakeSample(t: t0 + t, x: amp * sin(2 * .pi * hz * t + 0.3), y: 0, z: 0)
        }
    }
    func quiet(from t0: Double, seconds: Double, rate: Double = 50) -> [ShakeSample] {
        (0..<Int(seconds * rate)).map { ShakeSample(t: t0 + Double($0) / rate, x: 0, y: 0, z: 0) }
    }

    @Test func aVigorousShakeHasManyHighReversals() {
        let b = ShakeBurstSummarizer.bursts(in: sine(hz: 5, amp: 1.5, seconds: 1) + quiet(from: 1, seconds: 1))
        #expect(b.count == 1)
        let x = b[0]
        #expect(x.axis == .x && x.peak > 1.4 && x.peak <= 1.5)
        #expect(x.reversalsLow == x.reversalsMid && x.reversalsMid == x.reversalsHigh)
        #expect(x.reversalsLow >= 8 && x.reversalsLow <= 10)
        #expect(x.reversalRate > 7.5 && x.reversalRate < 11)
        #expect(x.matters)
    }

    @Test func aGentleShakeKeepsOnlyTheLowCount() {
        let b = ShakeBurstSummarizer.bursts(in: sine(hz: 4, amp: 0.6, seconds: 1.2) + quiet(from: 1.2, seconds: 1))
        #expect(b.count == 1)
        #expect(b[0].reversalsLow >= 7)
        #expect(b[0].reversalsMid == 0 && b[0].reversalsHigh == 0)
        #expect(b[0].peak < 0.61)
    }

    @Test func aVeryLongViolentShakeIsOneBurst() {
        let b = ShakeBurstSummarizer.bursts(in: sine(hz: 5, amp: 2.0, seconds: 5))
        #expect(b.count == 1)
        #expect(b[0].duration > 4.9 && b[0].duration < 5.0)
        #expect(b[0].reversalsHigh >= 45)
    }

    @Test func pickingThePhoneUpSlowlyIsOneHumpWithNoReversal() {
        let hump = (0..<60).map { i -> ShakeSample in
            let t = Double(i) / 50
            return ShakeSample(t: t, x: 0, y: 0.55 * sin(.pi * t / 1.2), z: 0)
        }
        let b = ShakeBurstSummarizer.bursts(in: hump + quiet(from: 1.2, seconds: 1))
        #expect(b.count == 1)
        #expect(b[0].axis == .y)
        #expect(b[0].reversalsLow == 0 && b[0].reversalsMid == 0 && b[0].reversalsHigh == 0)
    }

    @Test func walkingIsBelowTheStartThreshold() {
        #expect(ShakeBurstSummarizer.bursts(in: sine(hz: 1.8, amp: 0.25, seconds: 10)).isEmpty)
    }

    @Test func aSingleBumpIsOneBurstWithoutReversals() {
        let bump = [ShakeSample(t: 1.00, x: 0, y: 0, z: 0), ShakeSample(t: 1.02, x: 0.9, y: 0, z: 0),
                    ShakeSample(t: 1.04, x: 1.1, y: 0, z: 0), ShakeSample(t: 1.06, x: 0.4, y: 0, z: 0)]
        let b = ShakeBurstSummarizer.bursts(in: bump + quiet(from: 1.08, seconds: 1))
        #expect(b.count == 1)
        #expect(b[0].samples == 3 && b[0].reversalsLow == 0)
        #expect(abs(b[0].peak - 1.1) < 1e-9)
        #expect(b[0].matters)                                   // peak >= 0.4 g
    }

    @Test func aSampleGapEndsABurst() {
        let a = sine(hz: 5, amp: 1.0, seconds: 0.6)
        let b2 = sine(hz: 5, amp: 1.0, seconds: 0.6, t0: 2.0)      // 1.4 s later, no samples in between
        let out = ShakeBurstSummarizer.bursts(in: a + b2)
        #expect(out.count == 2)
        #expect(out[0].start == 0.0 || out[0].start < 0.1)
        #expect(out[1].start >= 2.0)
    }

    @Test func aQuietBelowFourTenthsOfASecondKeepsTheBurstTogether() {
        let a = sine(hz: 5, amp: 1.0, seconds: 0.5)
        let pause = quiet(from: 0.5, seconds: 0.3)
        let c = sine(hz: 5, amp: 1.0, seconds: 0.5, t0: 0.8)
        #expect(ShakeBurstSummarizer.bursts(in: a + pause + c).count == 1)
        let longPause = quiet(from: 0.5, seconds: 0.6)
        let d = sine(hz: 5, amp: 1.0, seconds: 0.5, t0: 1.1)
        #expect(ShakeBurstSummarizer.bursts(in: a + longPause + d).count == 2)
    }

    @Test func aTinyWobbleDoesNotMatter() {
        let wobble = (0..<20).map { ShakeSample(t: Double($0) / 50, x: $0 % 2 == 0 ? 0.31 : -0.31, y: 0, z: 0) }
        let b = ShakeBurstSummarizer.bursts(in: wobble)
        #expect(b.count == 1 && b[0].reversalsLow == 0 && !b[0].matters)
    }

    @Test func theLineFormat() {
        let b = ShakeBurst(start: 3, duration: 1.2, samples: 60, peak: 1.84, axis: .x,
                           reversalsLow: 7, reversalsMid: 5, reversalsHigh: 2, reversalRate: 5.8333)
        #expect(ShakeBurstSummarizer.line(b) == "dur=1.20 n=60 peak=1.84 axis=x rev=7/5/2 hz=5.8")
        let c = ShakeBurst(start: 0, duration: 0.05, samples: 3, peak: 0.405, axis: .z,
                           reversalsLow: 0, reversalsMid: 0, reversalsHigh: 0, reversalRate: 0)
        #expect(ShakeBurstSummarizer.line(c) == "dur=0.05 n=3 peak=0.41 axis=z rev=0/0/0 hz=0.0")
    }

    @Test func pinnedNumbersOfTheSyntheticSeries() {
        let v = ShakeBurstSummarizer.bursts(in: sine(hz: 5, amp: 1.5, seconds: 1) + quiet(from: 1, seconds: 1))[0]
        #expect(ShakeBurstSummarizer.line(v) == "dur=0.98 n=50 peak=1.50 axis=x rev=9/9/9 hz=9.2")
        let g = ShakeBurstSummarizer.bursts(in: sine(hz: 4, amp: 0.6, seconds: 1.2) + quiet(from: 1.2, seconds: 1))[0]
        let l = ShakeBurstSummarizer.bursts(in: sine(hz: 5, amp: 2.0, seconds: 5))[0]
        #expect(ShakeBurstSummarizer.line(g) == "dur=1.16 n=59 peak=0.60 axis=x rev=9/0/0 hz=7.8")
        #expect(ShakeBurstSummarizer.line(l) == "dur=4.98 n=250 peak=2.00 axis=x rev=49/49/49 hz=9.8")
    }
}
