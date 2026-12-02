import Foundation

/// The shops of build 14 (owner 2026-11-29 / 2026-12-01): normal buildings of the random draw, each named after a cat
/// in the app. Nothing is stored – the ordinal of a shop is a pure function of the replayed nights.
public enum Shops {
    /// Catalog ids of the shops: retail parks (2×2, L2), long retail parks (2×4, L3), the shopping hall (2×2, L3) and
    /// the shopping centre (4×4, L3).
    public static let ids: [String] = [
        "l2-retail-park-a", "l2-retail-park-b",
        "l3-retail-park-long-a", "l3-retail-park-long-b",
        "l3-shopping-hall", "l3-shopping-centre",
    ]

    public static func isShop(_ catalogId: String) -> Bool { ids.contains(catalogId) }

    /// The ordinal tonight's shop will get = how many shops the town already holds (ruins and unfinished included).
    public static func nextOrdinal(in town: TownSnapshot) -> Int {
        town.buildings.reduce(0) { $0 + (isShop($1.buildingId) ? 1 : 0) }
    }

    /// The app's `BuddyTalkText.catNames` has this many names (= `BuddyLine.catNameCount`).
    public static let catNameCount = BuddyLine.catNameCount

    /// Index into the cat names for the n-th shop: the first shop is name 5 ("Pepper" / Slovak "Felix" – the name the owner
    /// saw on the candidate sign), then in order, wrapping after 12.
    public static func catNameIndex(ordinal: Int) -> Int { (5 + ordinal) % catNameCount }
}
