import Foundation

/// The Christmas decorations of the town (build 15, owner 2026-12-17): seven sprites that stand on the grass BEHIND the
/// town on the decorated days (`Seasons.decorated`). Nothing here is stored – the cells are a pure function of the town,
/// the parcel decorations already placed and the items. The parcel decorations fill the front, these take the back, so the
/// two never compete, and the seasonal items never raise the margin or move a parcel decoration.
public enum TownSeasonal {
    /// The Christmas decorations in the order they are placed. Never reorder, never rename an id; add at the end.
    public static let spriteIds = ["x-tree", "x-snowmen", "x-stall", "x-reindeer", "x-bench", "x-pines", "x-nutcrackers"]

    /// Where `items` stand, given the town and the parcel decorations already placed. An item with no free cell is
    /// skipped (the later ones are still tried). `Placed.collectibleId` is the sprite id (these are not collectibles).
    ///
    /// Rule: on grass outside the town (`TownDecorations.Grass`), inside the area drawn with `decorations.margin`; not on
    /// and not beside a parcel decoration; the BACK first (the smallest col + row, then the nearest to the middle of the
    /// back edge, then the smaller col); no two seasonal items in 8-neighbour cells.
    ///
    /// Not hidden (review of 15f): with `frameOf` (the sprite's frame when standing on a cell) and `occluders` (the frames and
    /// depths of the objects already drawn), an item takes the first cell in that order where less than `hiddenLimit` of its
    /// core is covered by something drawn in front of it; with no such cell it takes the least covered one it saw.
    public static func layout(town: TownLayout, decorations: TownDecorations.Layout, items: [String],
                              occluders: [(frame: SceneRect, z: Double)] = [],
                              frameOf: ((String, Cell) -> SceneRect?)? = nil) -> [TownDecorations.Placed] {
        guard !items.isEmpty else { return [] }
        let grass = TownDecorations.Grass(town: town)
        let margin = decorations.margin
        let (c0, c1, r0, r1) = grass.area(margin: margin)
        let mid = Double((c0 + c1) - (r0 + r1)) / 2                          // the middle of the back edge, as col − row
        func near(_ a: Cell, _ b: Cell) -> Bool { abs(a.col - b.col) <= 1 && abs(a.row - b.row) <= 1 }
        let parcel = decorations.placed.map(\.cell)
        var free = grass.freeCells(margin: margin).filter { f in !parcel.contains { near($0, f) } }
        free.sort {
            let a = ($0.col + $0.row, abs(Double($0.col - $0.row) - mid), $0.col)
            let b = ($1.col + $1.row, abs(Double($1.col - $1.row) - mid), $1.col)
            return a < b
        }
        var placed: [TownDecorations.Placed] = []
        var taken: [Cell] = []
        for item in items where !placed.contains(where: { $0.spriteId == item }) {
            let open = free.filter { f in !taken.contains { near($0, f) } }
            var chosen = open.first
            if let frameOf, !occluders.isEmpty {
                var best = 2.0
                for f in open {
                    let score = hidden(item, f, occluders, frameOf)
                    if score < best { best = score; chosen = f }
                    if score <= hiddenLimit { break }
                }
            }
            guard let cell = chosen else { continue }
            taken.append(cell)
            placed.append(TownDecorations.Placed(collectibleId: item, spriteId: item, cell: cell))
        }
        return placed
    }

    /// The share of an item's core that may be covered by buildings in front of it.
    static let hiddenLimit = 0.15

    /// How much of the item's core (the middle 60 % of its width, its lower 70 %) is covered by the cores (the middle 70 %
    /// of the width, the whole height) of the objects drawn in front of it: 0 – 1, sampled on a 6 × 6 grid.
    static func hidden(_ id: String, _ cell: Cell, _ occluders: [(frame: SceneRect, z: Double)],
                       _ frameOf: (String, Cell) -> SceneRect?) -> Double {
        guard let f = frameOf(id, cell) else { return 0 }
        let z = Double(cell.col + cell.row) * 10
        let core = SceneRect(minX: f.minX + f.width * 0.2, minY: f.minY, maxX: f.maxX - f.width * 0.2, maxY: f.minY + f.height * 0.7)
        let boxes: [SceneRect] = occluders.filter { $0.z > z }.compactMap {
            let o = SceneRect(minX: $0.frame.minX + $0.frame.width * 0.15, minY: $0.frame.minY,
                              maxX: $0.frame.maxX - $0.frame.width * 0.15, maxY: $0.frame.maxY)
            return o.maxX > core.minX && o.minX < core.maxX && o.maxY > core.minY && o.minY < core.maxY ? o : nil
        }
        guard !boxes.isEmpty else { return 0 }
        var covered = 0
        for i in 0..<6 {
            for j in 0..<6 {
                let p = ScenePoint(x: core.minX + core.width * (Double(i) + 0.5) / 6, y: core.minY + core.height * (Double(j) + 0.5) / 6)
                if boxes.contains(where: { $0.contains(p) }) { covered += 1 }
            }
        }
        return Double(covered) / 36
    }
}
