import Foundation
import Testing
@testable import SleepCore

/// Build 15, step 15c: the season rules.
@Suite struct SeasonsTests {
    func k(_ y: Int, _ m: Int, _ d: Int) -> NightKey { NightKey(year: y, month: m, day: d) }

    @Test func snowLiesFromDecemberFirstToJanuaryThirtyFirst() {
        for (a, b) in [(2026, 2027), (2027, 2028), (2023, 2024), (2025, 2026)] {   // 2024 and 2028 are leap years
            #expect(!Seasons.snow(on: k(a, 11, 30)))
            #expect(Seasons.snow(on: k(a, 12, 1)))
            #expect(Seasons.snow(on: k(a, 12, 31)))
            #expect(Seasons.snow(on: k(b, 1, 1)))
            #expect(Seasons.snow(on: k(b, 1, 31)))
            #expect(!Seasons.snow(on: k(b, 2, 1)))
        }
        #expect(!Seasons.snow(on: k(2028, 2, 29)) && !Seasons.snow(on: k(2027, 7, 15)))
    }

    @Test func decorationsStandFromTwentiethToSixthOfJanuary() {
        #expect(!Seasons.decorated(on: k(2026, 12, 19)))
        #expect(Seasons.decorated(on: k(2026, 12, 20)))
        #expect(Seasons.decorated(on: k(2026, 12, 31)))
        #expect(Seasons.decorated(on: k(2027, 1, 6)))
        #expect(!Seasons.decorated(on: k(2027, 1, 7)))
        #expect(!Seasons.decorated(on: k(2027, 6, 24)))
    }

    @Test func giftDaysAreTheTwentyFourthAndFifthOfAGiftYear() {
        #expect(!Seasons.giftDay(k(2026, 12, 23)))
        #expect(Seasons.giftDay(k(2026, 12, 24)) && Seasons.giftDay(k(2026, 12, 25)))
        #expect(!Seasons.giftDay(k(2026, 12, 26)))
        #expect(!Seasons.giftDay(k(2025, 12, 24)) && !Seasons.giftDay(k(2027, 12, 24)))
        #expect(!Seasons.giftDay(k(2026, 1, 24)) && !Seasons.giftDay(k(2026, 11, 25)))
        #expect(Seasons.giftYears == [2026] && Seasons.giftsPerDay == 2)
    }

    @Test func giftsAreAnnouncedFromTwentiethToTwentyThird() {
        #expect(!Seasons.giftsAnnounced(on: k(2026, 12, 19)))
        for d in 20...23 { #expect(Seasons.giftsAnnounced(on: k(2026, 12, d))) }
        #expect(!Seasons.giftsAnnounced(on: k(2026, 12, 24)))
        #expect(!Seasons.giftsAnnounced(on: k(2027, 12, 21)) && !Seasons.giftsAnnounced(on: k(2025, 12, 21)))
    }

    @Test func theCatGreetsFromTwentyFourthToTwentySixth() {
        #expect(!Seasons.christmasGreeting(on: k(2026, 12, 23)))
        for d in 24...26 { #expect(Seasons.christmasGreeting(on: k(2026, 12, d))) }
        #expect(!Seasons.christmasGreeting(on: k(2026, 12, 27)))
        #expect(Seasons.christmasGreeting(on: k(2031, 12, 25)))      // every year, gift year or not
    }

    @Test func theDayFollowsTheDeviceCalendar() {
        func cal(_ id: String) -> Calendar {
            var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: id)!; return c
        }
        let iso = ISO8601DateFormatter()
        // One instant: 24 Dec 2026 03:00 UTC = 23 Dec 19:00 in Los Angeles, 24 Dec 12:00 in Tokyo.
        let instant = iso.date(from: "2026-12-24T03:00:00Z")!
        let west = NightKey(date: instant, calendar: cal("America/Los_Angeles"))
        let east = NightKey(date: instant, calendar: cal("Asia/Tokyo"))
        #expect(west == k(2026, 12, 23) && east == k(2026, 12, 24))
        #expect(!Seasons.giftDay(west) && Seasons.giftDay(east))
        #expect(Seasons.giftsAnnounced(on: west) && !Seasons.giftsAnnounced(on: east))
        #expect(!Seasons.christmasGreeting(on: west) && Seasons.christmasGreeting(on: east))
        // And the snow: 30 Nov 2026 12:00 UTC is 1 Dec in Auckland, still 30 Nov in Los Angeles.
        let edge = iso.date(from: "2026-11-30T12:00:00Z")!
        #expect(Seasons.snow(on: NightKey(date: edge, calendar: cal("Pacific/Auckland"))))
        #expect(!Seasons.snow(on: NightKey(date: edge, calendar: cal("America/Los_Angeles"))))
    }
}

/// Step 15i2 (F3): the overload with a prepared Gregorian calendar gives the same day as the per-call one.
@Suite struct SeasonDayPreparedCalendarTests {
    @Test func theSameDayAsTheCalendarOverloadAcrossTheEdgesAndTwoTimeZones() {
        for zone in ["Europe/Bratislava", "Pacific/Auckland", "America/Los_Angeles"] {
            var buddhist = Calendar(identifier: .buddhist); buddhist.timeZone = TimeZone(identifier: zone)!
            var g = Calendar(identifier: .gregorian); g.timeZone = buddhist.timeZone
            for (y, m, d, h) in [(2026, 11, 30, 23), (2026, 12, 1, 0), (2026, 12, 24, 0), (2026, 12, 25, 23), (2026, 12, 31, 23),
                                 (2027, 1, 31, 23), (2027, 2, 1, 0)] {
                let date = g.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: 30))!
                #expect(Seasons.day(of: date, gregorian: g) == Seasons.day(of: date, calendar: buddhist))
                #expect(Seasons.day(of: date, gregorian: g) == NightKey(year: y, month: m, day: d))
            }
        }
    }
}
