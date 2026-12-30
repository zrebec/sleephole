import Foundation

/// One sprite from `assets/sprites/catalog.json` (schema: IMPLEMENTATION_PLAN.md §3.2).
public struct CatalogEntry: Codable, Hashable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable {
        case building, park, road, terrain, overlay, vehicle
        /// A town decoration won from a mystery box (build 11b5c): never a night's building, never counted.
        case decoration
        /// A Christmas decoration of the season (build 15): never a night's building, never won from a parcel, never counted.
        case seasonal
        case roadLit = "road-lit"
    }

    public let id: String
    public let level: Int
    public let kind: Kind
    public let nameSK: String
    /// English name; optional so older catalogs still decode.
    public let nameEN: String?
    /// Czech name (build 13b); optional – Czech falls back to the Slovak name.
    public let nameCS: String?
    public let footprint: [Int]
    public let file: String
    /// Variant with an English sign painted on it (e.g. "L3/l3-police.en.png"); nil = no text on the sprite.
    public let fileEN: String?
    /// Variant with a Czech sign (build 13b2), only where the Czech word differs from the Slovak one; nil = use `file`.
    public let fileCS: String?
    public let size: [Int]
    public let anchor: [Double]
    public let connects: String?

    /// The footprint as it appears in overlay ids: "1", "2", "4" for squares, "2x4" / "4x2" otherwise (a missing depth
    /// = the width, so a one-number footprint is square).
    public var footprintKey: String {
        let w = max(1, footprint.first ?? 1)
        return Placement.footprintKey(width: w, depth: max(1, footprint.count > 1 ? footprint[1] : w))
    }

    /// A real skyscraper or high-rise – not every level-4 building is one (castles, the amusement park).
    public static func isSkyscraper(id: String) -> Bool { id.hasPrefix("l4-sky-") || id.hasPrefix("l4-tower-") }
    public var isSkyscraper: Bool { Self.isSkyscraper(id: id) }

    /// Display name for a language code ("sk", "cs", "en", …); Czech falls back to Slovak, unknown languages to English,
    /// then Slovak.
    public func name(_ lang: String) -> String {
        switch lang {
        case "sk": nameSK
        case "cs": nameCS ?? nameSK
        default: nameEN ?? nameSK
        }
    }

    /// Sprite file for a language: the signs painted on the sprites are Slovak for "sk", Czech for "cs" (the Slovak
    /// file where the Czech word is the same), English for every other language, if there is a variant.
    public func file(_ lang: String) -> String {
        switch lang {
        case "sk": file
        case "cs": fileCS ?? file
        default: fileEN ?? file
        }
    }
}

/// The whole sprite catalog, with lookups used by the app and the domain logic.
public struct Catalog: Sendable {
    public let entries: [CatalogEntry]
    private let byId: [String: CatalogEntry]

    public init(entries: [CatalogEntry]) {
        self.entries = entries
        self.byId = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })
    }

    public init(jsonData: Data) throws {
        self.init(entries: try JSONDecoder().decode([CatalogEntry].self, from: jsonData))
    }

    public subscript(id: String) -> CatalogEntry? { byId[id] }

    /// The overlay sprite id for a footprint key: `o-site-4`, `o-scaffold-2x4`, … If an older catalog lacks that overlay,
    /// the "2" variant is used (never a missing sprite); "1" is always taken as it is.
    public func overlayId(_ base: String, footprintKey key: String) -> String {
        let id = "\(base)-\(key)"
        return key == "1" || self[id] != nil ? id : "\(base)-2"
    }

    /// Entries that can be built at night (levels 1…4).
    public func buildable(level: Int) -> [CatalogEntry] {
        entries.filter { $0.level == level && $0.kind != .terrain && $0.kind != .overlay
            && $0.kind != .vehicle && $0.kind != .decoration && $0.kind != .seasonal }
    }
}
