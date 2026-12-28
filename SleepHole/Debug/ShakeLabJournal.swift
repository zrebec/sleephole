#if DEBUG   // developer screen: not part of Release builds
import Foundation

/// The shake lab's permanent journal (17e): `Documents/shake-lab.log`, one line per entry – local time, two spaces, the
/// text, always English. Append only: nothing is ever rewritten or trimmed, and a failed write is ignored.
struct ShakeLabJournal {
    static let defaultURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("shake-lab.log")

    static let timeFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()

    let url: URL
    /// Lines in the file: counted once when the journal is opened, then kept up to date by `add`.
    private(set) var lineCount: Int

    init(url: URL = ShakeLabJournal.defaultURL) {
        self.url = url
        let data = (try? Data(contentsOf: url)) ?? Data()
        lineCount = data.reduce(0) { $1 == UInt8(ascii: "\n") ? $0 + 1 : $0 }
    }

    mutating func add(_ text: String, at date: Date = Date()) {
        let oneLine = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        let data = Data("\(Self.timeFormat.string(from: date))  \(oneLine)\n".utf8)
        do {
            if !FileManager.default.fileExists(atPath: url.path) {
                try Data().write(to: url, options: .withoutOverwriting)
            }
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: data)
            lineCount += 1
        } catch {
            // the lab keeps working; the line is only missing from the file
        }
    }
}
#endif
