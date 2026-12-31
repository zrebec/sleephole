import Foundation

/// Achievements (owner 2026-09-30, idea S). Like coins and the town they are not stored: they are replayed from
/// the finalized real nights, so old nights count too. Each one pays a small coin bonus once.
public enum Achievement: String, CaseIterable, Codable, Sendable, Identifiable {
    case firstBuilding
    case streak3, streak7, streak30
    case built10, built50, built100
    case firstLevel2, firstLevel3, firstSkyscraper
    // one per kind of big building (owner 2026-12-31, step 18b2); `Achievements.kind(of:)` maps the buildings
    case firstLandmark, firstFun, firstStadium, firstSports, firstShopping, firstTravel, firstSafety, firstCivic, firstStars
    case firstNap
    case firstRepair

    public var id: String { rawValue }

    /// The big ones pay more; a first big building of a kind pays the most.
    public var reward: Int {
        switch self {
        case .firstSkyscraper, .firstLandmark, .firstFun, .firstStadium, .firstSports, .firstShopping, .firstTravel,
             .firstSafety, .firstCivic, .firstStars: 500
        case .streak30, .built100: 200
        default: 50
        }
    }
}

public enum Achievements {
    public struct Unlocked: Equatable, Sendable {
        public let achievement: Achievement
        /// The night (or nap day) that earned it.
        public let key: NightKey
    }

    /// Building id prefixes of each kind of big building. Level 1 and 2 buildings belong to none.
    private static let kindPrefixes: [(Achievement, [String])] = [
        (.firstLandmark, ["l4-castle-"]),
        (.firstFun, ["l4-amusement-park", "l3-cinema-"]),
        (.firstStadium, ["l3-stadium-"]),
        (.firstSports, ["l3-sports-hall-", "l3-pool-"]),
        (.firstShopping, ["l3-shopping-centre", "l3-shopping-hall", "l3-retail-park-long-"]),
        (.firstTravel, ["l3-station-", "l3-hotel-"]),
        (.firstSafety, ["l3-police", "l3-firestation", "l3-hospital"]),
        (.firstCivic, ["l3-townhall", "l3-school", "l3-post-office-"]),
        (.firstStars, ["l3-church-", "l3-observatory"]),
    ]

    /// The kind achievement a building counts for, the skyscraper included; nil = it belongs to no kind.
    public static func kind(of buildingId: String) -> Achievement? {
        if CatalogEntry.isSkyscraper(id: buildingId) { return .firstSkyscraper }
        return kindPrefixes.first { $0.1.contains { buildingId.hasPrefix($0) } }?.0
    }

    /// - Parameters:
    ///   - results: finalized REAL nights (no naps, no debug nights), any order
    ///   - naps: finalized real naps (their key = the nap's day)
    ///   - repairs: nights that repaired a ruin (`TownSnapshot.repairs`)
    /// - Returns: every unlocked achievement with the night that earned it, oldest first.
    public static func unlocked(results: [NightResult], naps: [NightResult] = [], repairs: [NightKey] = [],
                                catalog: Catalog?, calendar: Calendar, breaks: [NightKey] = []) -> [Unlocked] {
        var found: [Achievement: NightKey] = [:]
        func unlock(_ a: Achievement, _ key: NightKey) { if found[a] == nil { found[a] = key } }

        // streak semantics exactly as the coin ledger: complete +1, unfinished neutral, ruins/missed/gaps break
        var run = 0, built = 0
        var prev: NightKey?
        for r in results.sorted(by: { $0.key < $1.key }) {
            if let p = prev, r.key != p, r.key != p.adding(days: 1, calendar: calendar) { run = 0 }
            if let p = prev, breaks.contains(where: { p < $0 && $0 <= r.key }) { run = 0 }
            prev = r.key
            switch r.outcome {
            case .complete: run += 1
            case .unfinished, .excused: break
            case .ruins, .missed: run = 0
            }
            for (n, a) in [(3, Achievement.streak3), (7, .streak7), (30, .streak30)] where run >= n { unlock(a, r.key) }
            guard r.outcome.isBuildNight else { continue }
            built += 1
            unlock(.firstBuilding, r.key)
            for (n, a) in [(10, Achievement.built10), (50, .built50), (100, .built100)] where built >= n {
                unlock(a, r.key)
            }
            if let entry = r.buildingId.flatMap({ catalog?[$0] }), entry.kind != .roadLit {
                switch entry.level {
                case 2: unlock(.firstLevel2, r.key)
                case 3: unlock(.firstLevel3, r.key)
                default: break
                }
                if let a = kind(of: entry.id) { unlock(a, r.key) }
            }
        }
        if let nap = naps.filter({ $0.outcome == .complete }).map(\.key).min() { unlock(.firstNap, nap) }
        if let repair = repairs.min() { unlock(.firstRepair, repair) }
        return found.map { Unlocked(achievement: $0.key, key: $0.value) }
            .sorted { ($0.key, Achievement.allCases.firstIndex(of: $0.achievement)!)
                    < ($1.key, Achievement.allCases.firstIndex(of: $1.achievement)!) }
    }

    /// Coins from all unlocked achievements.
    public static func coins(_ unlocked: [Unlocked]) -> Int { unlocked.reduce(0) { $0 + $1.achievement.reward } }
}
