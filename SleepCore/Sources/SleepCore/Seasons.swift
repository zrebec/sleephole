import Foundation

/// The seasons of the Christmas update (build 15, owner 2026-12-17): when snow lies in the town, when it is decorated,
/// when gifts may be opened. Pure functions of a day (`NightKey` made from the device's clock and calendar, like
/// `boxDay`) – nothing is stored. Every date lives in ONE constant so a later change is one line.
public enum Seasons {
    /// Snow lies from 1 December to 31 January, every year.
    static let snowFrom = (month: 12, day: 1), snowTo = (month: 1, day: 31)
    /// Christmas decorations stand from 20 December to 6 January, every year.
    static let decorationsFrom = (month: 12, day: 20), decorationsTo = (month: 1, day: 6)
    /// Gift days: 24 and 25 December of a gift year.
    static let giftFrom = (month: 12, day: 24), giftTo = (month: 12, day: 25)
    /// The Parcels screen announces the gifts from 20 December until the first gift day.
    static let announceFrom = (month: 12, day: 20)
    /// The cat's greeting: 24 – 26 December, every year.
    static let greetingFrom = (month: 12, day: 24), greetingTo = (month: 12, day: 26)

    /// The years with gift days. 2026 only for now – a year is added by hand.
    public static let giftYears: Set<Int> = [2026]
    public static let giftsPerDay = 2

    /// The day the season rules read: the GREGORIAN date of `date` in the calendar's time zone, whatever calendar the
    /// device uses (a Buddhist, Japanese, Islamic ... calendar would give year 2569 / month 7 and miss every date below).
    /// The day a record is stored under (`NightKey(date:calendar:)`, the device calendar) stays a separate input.
    public static func day(of date: Date, calendar: Calendar) -> NightKey {
        var g = Calendar(identifier: .gregorian)
        g.timeZone = calendar.timeZone
        return NightKey(date: date, calendar: g)
    }

    /// The same day with a prepared Gregorian calendar (its time zone is the one to read) – no calendar is built per call.
    public static func day(of date: Date, gregorian: Calendar) -> NightKey {
        NightKey(date: date, calendar: gregorian)
    }

    private static func md(_ day: NightKey) -> Int { day.month * 100 + day.day }
    private static func code(_ p: (month: Int, day: Int)) -> Int { p.month * 100 + p.day }

    /// Inside a range that may wrap over New Year (from December to January).
    private static func within(_ day: NightKey, from: (month: Int, day: Int), to: (month: Int, day: Int)) -> Bool {
        let (d, a, b) = (md(day), code(from), code(to))
        return a <= b ? (a...b).contains(d) : (d >= a || d <= b)
    }

    /// Snow lies in the town from 1 December to 31 January, every year.
    public static func snow(on day: NightKey) -> Bool { within(day, from: snowFrom, to: snowTo) }

    /// Christmas decorations stand in the town from 20 December to 6 January, every year.
    public static func decorated(on day: NightKey) -> Bool { within(day, from: decorationsFrom, to: decorationsTo) }

    /// 24 and 25 December of a gift year.
    public static func giftDay(_ day: NightKey) -> Bool {
        giftYears.contains(day.year) && within(day, from: giftFrom, to: giftTo)
    }

    /// 20 – 23 December of a gift year: the Parcels screen announces the gifts.
    public static func giftsAnnounced(on day: NightKey) -> Bool {
        giftYears.contains(day.year) && md(day) >= code(announceFrom) && md(day) < code(giftFrom)
    }

    /// 24 – 26 December, every year: the cat wishes a merry Christmas.
    public static func christmasGreeting(on day: NightKey) -> Bool { within(day, from: greetingFrom, to: greetingTo) }
}
