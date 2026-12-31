#if DEBUG
import Foundation
import Testing
@testable import SleepHole

/// 17e: the shake lab's journal is permanent and append only.
struct ShakeLabJournalTests {
    func tempFile() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("shake-lab-\(UUID().uuidString).log")
    }

    func text(_ url: URL) throws -> String { try String(contentsOf: url, encoding: .utf8) }

    func date() throws -> Date {
        let c = DateComponents(year: 2026, month: 3, day: 5, hour: 7, minute: 4, second: 9, nanosecond: 250_000_000)
        return try #require(Calendar(identifier: .gregorian).date(from: c))
    }

    @Test func aMissingFileIsCreatedAndTheLineHasTheExactFormat() throws {
        let url = tempFile()
        defer { try? FileManager.default.removeItem(at: url) }
        var journal = ShakeLabJournal(url: url)
        #expect(journal.lineCount == 0)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        journal.add("ios began", at: try date())
        #expect(try text(url) == "2026-03-05 07:04:09.250  ios began\n")
        #expect(journal.lineCount == 1)
    }

    @Test func aSecondInstanceKeepsTheEarlierLinesAndCountsThem() throws {
        let url = tempFile()
        defer { try? FileManager.default.removeItem(at: url) }
        var first = ShakeLabJournal(url: url)
        first.add("one", at: try date())
        first.add("two", at: try date())
        var second = ShakeLabJournal(url: url)
        #expect(second.lineCount == 2)
        second.add("three", at: try date())
        #expect(second.lineCount == 3)
        let lines = try text(url).split(separator: "\n").map { String($0.dropFirst(25)) }
        #expect(lines == ["one", "two", "three"])
        #expect(ShakeLabJournal(url: url).lineCount == 3)
    }

    @Test func oneEntryIsOneLine() throws {
        let url = tempFile()
        defer { try? FileManager.default.removeItem(at: url) }
        var journal = ShakeLabJournal(url: url)
        journal.add("a\nb\r\nc", at: try date())
        #expect(try text(url) == "2026-03-05 07:04:09.250  a b c\n")
        #expect(journal.lineCount == 1)
    }

    @Test func anUnwritablePathDoesNotCrash() {
        let url = tempFile().appendingPathComponent("no-such-folder/shake-lab.log")
        var journal = ShakeLabJournal(url: url)
        journal.add("lost")
        #expect(journal.lineCount == 0)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }
}
#endif
