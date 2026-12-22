import Foundation

/// One sentence of the sleep buddy (owner 2026-10-14, phase TALK). The core decides WHICH sentences apply and in
/// which order; the app turns each case into a localized text.
public enum BuddyLine: Hashable, Sendable {
    // tier 1 – last night (the morning after only)
    case movedIn(buildingId: String, people: Int)
    case newSight(buildingId: String)
    /// Build 14 (14c3): a shop was finished last night – in place of `newSight` (shops have no residents).
    case newShop(buildingId: String)
    case waiting(buildingId: String)
    case ruined(buildingId: String, repairsTonight: Bool)
    case streakSafe
    /// Build 15 (15h): gift parcels wait in Parcels (1 or 2 left today) – leads the day.
    case gifts(left: Int)
    // tier 2 – bedtime
    case bedtimeSoon(Date)
    /// Build 15 (15h): 24 – 26 December, every year.
    case merryChristmas
    // tier 3 – streak
    case week
    case streak(Int)
    case newStreak
    // tier 4 – the town and what the residents say
    case size(TownSize, people: Int)
    case nextSize(missing: Int, TownSize)
    case firstNeighbours
    case parks(Int)
    case library
    case museum
    case tallest
    case noFireStation, noHospital, noPolice, noSchool, noTownHall
    case fireStation, hospital
    // tier 4 – step 13d: what the standing buildings and their cats say
    case owned(OwnedPlace, Int)
    case catTale(CatTale, name: Int)
    case newest(buildingId: String, nightKey: NightKey)
    /// Build 14 (14c3): the newest finished shop, mentioned now and then on a later day (one candidate, like `newest`).
    case shopVisit(buildingId: String, nightKey: NightKey)
    // tier 2/4/5 – the real sky (phase and date only, phase 8f)
    case fullMoonTonight, newMoonTonight, longestNight, shortestNight, equinox
    case fullMoonTomorrow, fullMoonSoon(days: Int)
    case moonPhase(MoonQuarter)
    // tier 5 – everyday chatter
    case chatter(Int)
    case tonight
    /// Build 15 (15h): the town is under snow (and the user keeps the snow on).
    case snowyTown

    /// Number of everyday chatter sentences (`chatter(0..<count)`).
    public static let chatterCount = 7

    /// Number of cat names (`catTale`'s name index is in `0..<catNameCount`).
    public static let catNameCount = 12

    public var tier: Int {
        switch self {
        case .movedIn, .newSight, .newShop, .waiting, .ruined, .streakSafe, .gifts: 1
        case .bedtimeSoon, .merryChristmas, .fullMoonTonight, .newMoonTonight, .longestNight, .shortestNight, .equinox: 2
        case .week, .streak, .newStreak: 3
        case .size, .nextSize, .firstNeighbours, .parks, .library, .museum, .tallest,
             .noFireStation, .noHospital, .noPolice, .noSchool, .noTownHall, .fireStation, .hospital,
             .fullMoonTomorrow, .fullMoonSoon, .owned, .newest, .shopVisit: 4
        case let .catTale(tale, _): tale == .doorstepCat ? 5 : 4
        case .chatter, .tonight, .moonPhase, .snowyTown: 5
        }
    }

    /// News (owner 2026-10-15): what last night produced (tier 1) and what is about to happen (tier 2). A news line
    /// may open the bubble, once a day.
    public var isNews: Bool { tier <= 2 }

    /// A stable text key of the line (used to remember which news already led today).
    public var newsKey: String { String(describing: self) }
}

/// A standing building that has sentences of its own (step 13d).
public enum OwnedPlace: Hashable, Sendable, CaseIterable {
    case library, museum, pondPark, fountainPark, statueGarden, fireStation, hospital, police, school, townHall, skyscraper

    /// How many sentences the place has (`owned(place, 0..<variants)`).
    public var variants: Int { self == .museum ? 2 : 1 }

    /// Whether a building of this catalog id is this place.
    func matches(_ id: String) -> Bool {
        switch self {
        case .library: id.hasPrefix("l2-library")
        case .museum: id.hasPrefix("l2-museum")
        case .pondPark: id == "l2-park-pond"
        case .fountainPark: id == "l2-park-fountain"
        case .statueGarden: id == "l2-park-garden"
        case .fireStation: id == "l3-firestation"
        case .hospital: id == "l3-hospital"
        case .police: id == "l3-police"
        case .school: id == "l3-school"
        case .townHall: id == "l3-townhall"
        case .skyscraper: id.hasPrefix("l4-sky-") || id.hasPrefix("l4-tower-")
        }
    }
}

/// A sentence about a named cat of the town (step 13d). `doorstepCat` needs no building.
public enum CatTale: Hashable, Sendable, CaseIterable {
    case libraryCat, benchCat, treeCat, lostCat, classCat, clerkCat, liftCat, doorstepCat

    func isAvailable(standing ids: [String]) -> Bool {
        func has(_ test: (String) -> Bool) -> Bool { ids.contains(where: test) }
        switch self {
        case .libraryCat: return has { OwnedPlace.library.matches($0) }
        case .benchCat: return has { $0 == "l2-park-small" }
        case .treeCat: return has { OwnedPlace.fireStation.matches($0) }
        case .lostCat: return has { OwnedPlace.police.matches($0) }
        case .classCat: return has { OwnedPlace.school.matches($0) }
        case .clerkCat: return has { OwnedPlace.townHall.matches($0) }
        case .liftCat: return has { OwnedPlace.skyscraper.matches($0) }
        case .doorstepCat: return true
        }
    }

    /// The cat's name index for a day: looks random, is the same for the whole day (a pure integer mix, never
    /// `hashValue`), and differs between tales on one day (the tale only shifts the day's base by a step coprime to 12).
    public func nameIndex(day: NightKey) -> Int {
        var z = UInt64(day.year * 10_000 + day.month * 100 + day.day) &+ 0x9E37_79B9_7F4A_7C15
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z ^= z >> 31
        let base = Int(z % UInt64(BuddyLine.catNameCount))
        let k = CatTale.allCases.firstIndex(of: self) ?? 0
        return (base + k * 5) % BuddyLine.catNameCount
    }
}

extension TownSize {
    /// Fewest residents of this size (inverse of `TownSize.of(residents:)`).
    public var minResidents: Int {
        switch self {
        case .hamlet: 0
        case .village: 100
        case .smallTown: 1_000
        case .town: 5_000
        case .city: 20_000
        case .bigCity: 100_000
        case .metropolis: 500_000
        }
    }

    /// The next bigger size, nil for the biggest.
    public var next: TownSize? {
        let all = TownSize.allCases
        guard let i = all.firstIndex(of: self), i + 1 < all.count else { return nil }
        return all[i + 1]
    }
}

/// The six everyday moon phases of the buddy's sky sentence (bands in `BuddySky`).
public enum MoonQuarter: Hashable, Sendable, CaseIterable {
    case waxingCrescent, firstQuarter, waxingGibbous, waningGibbous, lastQuarter, waningCrescent
}

public struct BuddyTalkInput: Sendable {
    /// The last finalized REAL night (no debug night, no nap) with what it produced.
    public struct LastNight: Sendable {
        public let key: NightKey
        public let outcome: Outcome
        public let buildingId: String?
        public let residents: Int
        public init(key: NightKey, outcome: Outcome, buildingId: String?, residents: Int) {
            self.key = key; self.outcome = outcome; self.buildingId = buildingId; self.residents = residents
        }
    }

    public var now: Date
    public var calendar: Calendar
    public var town: TownSnapshot
    public var lastNight: LastNight?
    public var streak: Int
    public var bestStreak: Int
    public var builtNights: Int
    public var unlockedMaxLevel: Int
    public var nextBedtime: Date?
    /// The user's hemisphere (a city's latitude < 0, else the region) – decides which solstice is the longest night.
    public var southernHemisphere: Bool
    /// Build 15 (15h): gifts still to open today (0, 1 or 2) and whether the snow shows – both come from the app
    /// (the user may have switched the snow off; a gift may already be opened).
    public var giftsLeft: Int
    public var snowShown: Bool

    public init(now: Date, calendar: Calendar, town: TownSnapshot, lastNight: LastNight?, streak: Int,
                bestStreak: Int, builtNights: Int, unlockedMaxLevel: Int, nextBedtime: Date?,
                southernHemisphere: Bool = false, giftsLeft: Int = 0, snowShown: Bool = false) {
        self.southernHemisphere = southernHemisphere
        self.giftsLeft = giftsLeft; self.snowShown = snowShown
        self.now = now; self.calendar = calendar; self.town = town; self.lastNight = lastNight
        self.streak = streak; self.bestStreak = bestStreak; self.builtNights = builtNights
        self.unlockedMaxLevel = unlockedMaxLevel; self.nextBedtime = nextBedtime
    }
}

public enum BuddyTalk {
    /// "Bedtime is soon" window.
    public static let bedtimeLead: TimeInterval = 2 * 3600

    /// The sentences that are AVAILABLE now (by the town, the residents, the buildings, the level, the sky), in a
    /// fixed order by tier. The order means nothing: the bubble draws from them at random (`BuddyBag`).
    public static func lines(_ input: BuddyTalkInput) -> [BuddyLine] {
        let today = NightKey(date: input.now, calendar: input.calendar)
        let candidates = candidateLines(input, today: today)
        return (1...5).flatMap { tier in candidates.filter { $0.tier == tier } }
    }

    static func candidateLines(_ i: BuddyTalkInput, today: NightKey) -> [BuddyLine] {
        var c: [BuddyLine] = []
        let standing = i.town.buildings.filter { $0.state != .ruins }
        let people = Population.total(i.town)

        // tier 1 – only on the morning after the last real night
        if let n = i.lastNight, n.key == today {
            switch n.outcome {
            case .complete:
                if let id = n.buildingId {
                    if n.residents > 0 { c.append(.movedIn(buildingId: id, people: n.residents)) }
                    else { c.append(Shops.isShop(id) ? .newShop(buildingId: id) : .newSight(buildingId: id)) }
                }
            case .unfinished:
                if let id = n.buildingId { c.append(.waiting(buildingId: id)) }
            case .ruins:
                // Name the collapsed building and tell the truth about its repair (the same rule as the town's).
                if let idx = i.town.buildings.firstIndex(where: { $0.nightKey == n.key && $0.state == .ruins }) {
                    let b = i.town.buildings[idx]
                    if b.placement.catalogId == b.buildingId {
                        let tonight = today.adding(days: 1, calendar: i.calendar)
                        let helped = TownBuilder.helpedByCompleteNight(in: i.town, before: tonight)
                        c.append(.ruined(buildingId: b.buildingId, repairsTonight: helped == idx))
                    }
                }
            case .excused: c.append(.streakSafe)
            case .missed: break
            }
        }
        if i.giftsLeft > 0 { c.append(.gifts(left: min(i.giftsLeft, 2))) }
        // tier 2
        if Seasons.christmasGreeting(on: Seasons.day(of: i.now, calendar: i.calendar)) { c.append(.merryChristmas) }
        if let b = i.nextBedtime, b > i.now, b.timeIntervalSince(i.now) <= bedtimeLead { c.append(.bedtimeSoon(b)) }
        // the real sky: tiers 2, 4 and 5
        c += BuddySky.lines(day: today, calendar: i.calendar, southernHemisphere: i.southernHemisphere)
        // tier 3
        if i.streak >= 7, i.streak % 7 == 0 { c.append(.week) }
        if i.streak >= 2 { c.append(.streak(i.streak)) }
        if i.streak == 0, i.bestStreak > 0 { c.append(.newStreak) }
        // tier 4
        if people > 0 {
            let size = TownSize.of(residents: people)
            c.append(.size(size, people: people))
            if let nxt = size.next { c.append(.nextSize(missing: nxt.minResidents - people, nxt)) }
        }
        if i.builtNights <= 5 { c.append(.firstNeighbours) }
        let parks = standing.filter { $0.buildingId.hasPrefix("l2-park") }.count
        if parks >= 1 { c.append(.parks(parks)) }
        if standing.contains(where: { $0.buildingId.hasPrefix("l2-library") }) { c.append(.library) }
        if standing.contains(where: { $0.buildingId.hasPrefix("l2-museum") }) { c.append(.museum) }
        if standing.contains(where: { $0.buildingId.hasPrefix("l4-") }) { c.append(.tallest) }
        let has = { (id: String) in standing.contains { $0.buildingId == id } }
        if i.unlockedMaxLevel >= 3 {
            if !has("l3-firestation") { c.append(.noFireStation) } else { c.append(.fireStation) }
            if !has("l3-hospital") { c.append(.noHospital) } else { c.append(.hospital) }
            if !has("l3-police") { c.append(.noPolice) }
            if !has("l3-school") { c.append(.noSchool) }
            if !has("l3-townhall") { c.append(.noTownHall) }
        } else {
            // present services are mentioned whatever the level (they can only stand once built)
            if has("l3-firestation") { c.append(.fireStation) }
            if has("l3-hospital") { c.append(.hospital) }
        }
        // step 13d – the standing buildings and their cats
        for place in OwnedPlace.allCases where standing.contains(where: { place.matches($0.buildingId) }) {
            for v in 0..<place.variants { c.append(.owned(place, v)) }
        }
        let standingIds = standing.map(\.buildingId)
        for tale in CatTale.allCases where tale.isAvailable(standing: standingIds) {
            c.append(.catTale(tale, name: tale.nameIndex(day: today)))
        }
        // build 14 (14c3): one line about the newest finished shop – never on the morning it was built (`newShop` says it)
        if let shop = standing.filter({ $0.state == .complete && Shops.isShop($0.buildingId) && $0.nightKey != today })
            .max(by: { $0.nightKey < $1.nightKey }) {
            c.append(.shopVisit(buildingId: shop.buildingId, nightKey: shop.nightKey))
        }
        if i.town.buildings.count >= 2, let newest = standing.max(by: { $0.nightKey < $1.nightKey }),
           newest.nightKey != today {
            c.append(.newest(buildingId: newest.buildingId, nightKey: newest.nightKey))
        }
        // tier 5
        for k in 0..<BuddyLine.chatterCount { c.append(.chatter(k)) }
        let soon = i.nextBedtime.map { $0 > i.now && $0.timeIntervalSince(i.now) <= bedtimeLead } ?? false
        if !soon { c.append(.tonight) }
        if i.snowShown { c.append(.snowyTown) }
        return c
    }
}

/// The state of the buddy's bubble (owner 2026-10-15): the news of the day first, then a random sentence without
/// repeats – a shuffle bag. A round ends when every available sentence has been heard; the next one starts at once
/// (never with the sentence on screen). The set of available sentences may change at any moment: sentences that
/// disappear are never shown, new ones join the round, and the sentence on screen never changes by itself.
public struct BuddyBag: Sendable {
    /// The sentence on screen.
    public private(set) var current: BuddyLine?
    /// What this round has shown already.
    private var heard: Set<BuddyLine> = []

    public init() {}

    /// A fresh start (Today appears / the app returns): a news line that has not led today leads (tier 1 before
    /// tier 2, random among equals; unled gift news (build 15) lead before every other news line), otherwise a random available sentence. `ledToday` holds the `newsKey`s that led.
    @discardableResult
    public mutating func open<G: RandomNumberGenerator>(available: [BuddyLine], ledToday: Set<String>,
                                                       using g: inout G) -> BuddyLine? {
        heard = []
        let news = available.filter { $0.isNews && !ledToday.contains($0.newsKey) }
        var pool: [BuddyLine]
        if let tier = news.map(\.tier).min() { pool = news.filter { $0.tier == tier } } else { pool = available }
        // build 15 (15h): the day's gifts lead among equal tier-1 news – "it must lead the day"
        let giftNews = news.filter { if case .gifts = $0 { true } else { false } }
        if !giftNews.isEmpty { pool = giftNews }
        return show(pool.randomElement(using: &g))
    }

    /// A tap: a random available sentence not yet heard in this round and not the one on screen.
    @discardableResult
    public mutating func next<G: RandomNumberGenerator>(available: [BuddyLine], using g: inout G) -> BuddyLine? {
        let avail = Set(available)
        heard = heard.intersection(avail)      // gone sentences are forgotten, new ones are simply not heard yet
        var pool = available.filter { !heard.contains($0) && $0 != current }
        if pool.isEmpty {                      // the round is over: a new one, never starting with the line on screen
            heard = current.map { [$0] } ?? []
            pool = available.filter { $0 != current }
        }
        guard let pick = pool.randomElement(using: &g) else { return current }   // only one sentence exists
        return show(pick)
    }

    /// Shows a given sentence (the Debug `-buddyLine` aid).
    @discardableResult
    public mutating func force(_ line: BuddyLine) -> BuddyLine? { show(line) }

    private mutating func show(_ line: BuddyLine?) -> BuddyLine? {
        current = line
        if let line { heard.insert(line) }
        return line
    }
}
