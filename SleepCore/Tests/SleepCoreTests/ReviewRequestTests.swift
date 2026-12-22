import Foundation
import Testing
@testable import SleepCore

struct ReviewRequestTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let day: TimeInterval = 86_400

    func ask(_ outcome: Outcome? = .complete, nap: Bool = false, debug: Bool = false, nights: Int = 5,
             version: String = "1.2.1", lastAt: Date? = nil, lastVersion: String? = nil) -> Bool {
        ReviewRequest.shouldAsk(outcome: outcome, isNap: nap, isDebug: debug, completeNights: nights, version: version,
                                lastAt: lastAt, lastVersion: lastVersion, now: now)
    }

    @Test func needsFiveCompleteNights() {
        #expect(!ask(nights: 4))
        #expect(ask(nights: 5))
    }

    @Test(arguments: [Outcome.unfinished, .ruins, .missed, .excused])
    func onlyACompleteNight(_ outcome: Outcome) {
        #expect(!ask(outcome, nights: 20))
    }

    @Test func neverWithoutAnOutcomeForANapOrATestNight() {
        #expect(!ask(nil))
        #expect(!ask(nap: true))
        #expect(!ask(debug: true))
    }

    @Test func oncePerVersion() {
        #expect(!ask(lastAt: now - 400 * day, lastVersion: "1.2.1"))
        #expect(ask(lastAt: now - 400 * day, lastVersion: "1.2"))
    }

    @Test func atLeast120DaysApart() {
        #expect(!ask(lastAt: now - 119 * day, lastVersion: "1.2"))
        #expect(!ask(lastAt: now - 120 * day + 1, lastVersion: "1.2"))
        #expect(ask(lastAt: now - 120 * day, lastVersion: "1.2"))
    }

    @Test func clockMovedBack() {
        #expect(!ask(lastAt: now + 1, lastVersion: "1.2"))
        #expect(!ask(lastAt: now + 200 * day, lastVersion: "1.2"))
    }
}

struct DeepLinkTests {
    @Test(arguments: [("sleephole://town", DeepLink.town), ("sleephole://today", .today),
                      ("SleepHole://Town", .town), ("sleephole://today/", .today)])
    func known(_ text: String, _ link: DeepLink) throws {
        #expect(DeepLink(url: try #require(URL(string: text))) == link)
    }

    @Test(arguments: ["sleephole://settings", "sleephole://", "sleephole:town", "sleephole://town/start",
                      "https://town", "other://today"])
    func ignored(_ text: String) throws {
        #expect(DeepLink(url: try #require(URL(string: text))) == nil)
    }
}
