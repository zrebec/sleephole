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
    public static func layout(town: TownLayout, decorations: TownDecorations.Layout, items: [String]) -> [TownDecorations.Placed] {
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
            guard let cell = free.first(where: { f in !taken.contains { near($0, f) } }) else { continue }
            taken.append(cell)
            placed.append(TownDecorations.Placed(collectibleId: item, spriteId: item, cell: cell))
        }
        return placed
    }
}
