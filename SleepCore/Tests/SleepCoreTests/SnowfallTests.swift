import Foundation
import Testing
@testable import SleepCore

/// Build 15, step 15c: the snowflakes' motion.
@Suite struct SnowfallTests {
    let w = 402.0
    let h = 874.0

    @Test func theCountFollowsTheArea() {
        let n = Snowfall.count(width: w, height: h)
        #expect((65...75).contains(n), "\(n)")
        #expect(Snowfall.count(width: 50, height: 50) == 40)
        #expect(Snowfall.count(width: 0, height: 0) == 40)
        #expect(Snowfall.count(width: 2_000, height: 2_000) == 110)
        #expect(Snowfall.flakes(at: 3, width: w, height: h).count == n)
    }

    @Test func theSameArgumentsGiveTheSameFlakes() {
        #expect(Snowfall.flakes(at: 12.5, width: w, height: h) == Snowfall.flakes(at: 12.5, width: w, height: h))
        #expect(Snowfall.flakes(at: 12.5, width: w, height: h) != Snowfall.flakes(at: 13, width: w, height: h))
    }

    @Test func flakesStayInTheirColumnAndRanges() {
        for t in stride(from: 0.0, through: 600, by: 7.3) {
            for f in Snowfall.flakes(at: t, width: w, height: h) {
                #expect(f.x >= -f.radius - Snowfall.maxSway && f.x <= w + f.radius + Snowfall.maxSway)
                #expect((0.8...2.2).contains(f.radius) && (0.45...0.9).contains(f.opacity))
                #expect(f.y >= -Snowfall.margin - 0.001 && f.y <= h + Snowfall.margin + 0.001)
            }
        }
    }

    @Test func aFlakeMovesGentlyAndWrapsOnlyOutsideTheScreen() {
        for t in stride(from: 0.0, through: 200, by: 1.7) {
            let a = Snowfall.flakes(at: t, width: w, height: h), b = Snowfall.flakes(at: t + 0.05, width: w, height: h)
            for (p, q) in zip(a, b) {
                if q.y >= p.y {
                    #expect(q.y - p.y < 3 && abs(q.x - p.x) < 1, "moved \(q.y - p.y)")
                } else {                                      // wrapped: from below the bottom to above the top
                    #expect(p.y > h && q.y < 0)
                }
            }
        }
    }

    @Test func atTimeZeroTheFlakesAreSpreadOverTheWholeArea() {
        for (width, height) in [(w, h), (390.0, 844.0), (820.0, 1_180.0), (100.0, 100.0)] {
            let f = Snowfall.flakes(at: 0, width: width, height: height)
            for third in 0..<3 {
                let inside = f.filter { $0.y >= height * Double(third) / 3 && $0.y < height * Double(third + 1) / 3 }.count
                #expect(inside * 5 >= f.count, "third \(third) of \(f.count) in \(width)x\(height): \(inside)")
            }
        }
    }

    @Test func aDoubledPaceHalvesTheDistanceFallen() {
        let a = Snowfall.flakes(at: 10, width: w, height: h, pace: 1), b = Snowfall.flakes(at: 10.5, width: w, height: h, pace: 1)
        let c = Snowfall.flakes(at: 10, width: w, height: h, pace: 2), d = Snowfall.flakes(at: 10.5, width: w, height: h, pace: 2)
        for i in a.indices where b[i].y > a[i].y && d[i].y > c[i].y {
            #expect(abs((d[i].y - c[i].y) * 2 - (b[i].y - a[i].y)) < 0.001)
        }
        // pace 1.6 (the app's) at time t equals pace 1 at t / 1.6
        #expect(Snowfall.flakes(at: 16, width: w, height: h, pace: 1.6) == Snowfall.flakes(at: 10, width: w, height: h))
    }

    @Test func thereAreSeveralDepths() {
        let f = Snowfall.flakes(at: 0, width: w, height: h)
        #expect(Set(f.map { Int(($0.radius - 0.8) / 0.5) }).count >= 3)
        // the bigger the flake the more opaque: three size buckets, each clearly more opaque than the one before
        let buckets = [f.filter { $0.radius < 1.25 }, f.filter { $0.radius >= 1.25 && $0.radius < 1.75 }, f.filter { $0.radius >= 1.75 }]
        let means = buckets.map { b in b.map(\.opacity).reduce(0, +) / Double(max(b.count, 1)) }
        #expect(buckets.allSatisfy { !$0.isEmpty })
        #expect(means[1] - means[0] >= 0.05 && means[2] - means[1] >= 0.05, "\(means)")
    }

    @Test func everyFlakeSwaysSidewaysByAFewPoints() {
        // a few points: 1 … 15 pt of total range over more than the longest sway period (2π / 0.3 ≈ 21 s)
        let times = Array(stride(from: 0.0, through: 30, by: 0.1))
        let frames = times.map { Snowfall.flakes(at: $0, width: w, height: h) }
        for i in frames[0].indices {
            let xs = frames.map { $0[i].x }
            let range = xs.max()! - xs.min()!
            #expect(range >= 1 && range <= 15, "flake \(i) swayed \(range) pt")
        }
    }

    @Test func theBiggerTheFasterAndEverySpeedIsInRange() {
        let a = Snowfall.flakes(at: 3, width: w, height: h), b = Snowfall.flakes(at: 3.1, width: w, height: h)
        var bySize: [Int: [Double]] = [:]
        for i in a.indices where b[i].y > a[i].y {
            let v = (b[i].y - a[i].y) / 0.1
            #expect((18...45).contains(v.rounded(.down)) || (17.9...45.1).contains(v), "\(v)")
            bySize[min(2, Int((a[i].radius - 0.8) / 0.5)), default: []].append(v)
        }
        let mean = { (xs: [Double]) in xs.reduce(0, +) / Double(xs.count) }
        #expect(bySize.count == 3)
        #expect(mean(bySize[0]!) < mean(bySize[1]!) && mean(bySize[1]!) < mean(bySize[2]!))
    }

    @Test func aFlakeKeepsItsLookOverTime() {
        let a = Snowfall.flakes(at: 0, width: w, height: h)
        for t in [1.0, 77.7, 5_000] {
            let b = Snowfall.flakes(at: t, width: w, height: h)
            #expect(b.map(\.radius) == a.map(\.radius) && b.map(\.opacity) == a.map(\.opacity))
        }
    }

    @Test func aNonFiniteAreaDoesNotTrap() {
        #expect(Snowfall.count(width: .infinity, height: 100) == 110)
        #expect(Snowfall.count(width: .nan, height: 100) == 40)
    }

    @Test func aHugeFiniteAreaDoesNotTrap() {
        #expect(Snowfall.count(width: 1e150, height: 1e150) == 110)
        #expect(Snowfall.count(width: .greatestFiniteMagnitude, height: 2) == 110)
    }
}
