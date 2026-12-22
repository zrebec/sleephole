import Foundation
import Testing
@testable import SleepCore

/// Build 15, step 15d: every catalog sprite (every language variant) has a snowy twin of the same pixel size in
/// `assets/sprites-snow/`, under the same relative path.
private func pngSize(_ url: URL) throws -> (Int, Int) {
    let d = try Data(contentsOf: url)
    #expect(d.count >= 24, "not a PNG: \(url.lastPathComponent)")
    func be(_ i: Int) -> Int { (Int(d[i]) << 24) | (Int(d[i + 1]) << 16) | (Int(d[i + 2]) << 8) | Int(d[i + 3]) }
    return (be(16), be(20))
}

@Test func everySpriteHasASnowyTwinOfTheSameSize() throws {
    let catalog = try loadRealCatalog()
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let summer = root.appendingPathComponent("assets/sprites"), snow = root.appendingPathComponent("assets/sprites-snow")
    var files = Set<String>()
    for e in catalog.entries {
        files.insert(e.file)
        if let f = e.fileEN { files.insert(f) }
        if let f = e.fileCS { files.insert(f) }
    }
    #expect(!files.isEmpty)
    for file in files.sorted() {
        let twin = snow.appendingPathComponent(file)
        #expect(FileManager.default.fileExists(atPath: twin.path), "no snowy twin for \(file)")
        guard FileManager.default.fileExists(atPath: twin.path) else { continue }
        let a = try pngSize(summer.appendingPathComponent(file)), b = try pngSize(twin)
        #expect(a == b, "size differs for \(file): \(a) vs \(b)")
    }
}
