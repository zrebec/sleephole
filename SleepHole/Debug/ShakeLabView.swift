#if DEBUG   // developer screen: not part of Release builds
import SleepCore
import SwiftUI

/// Settings → Developer → Shake lab (14e1, B48): shows live what the phone feels while you shake it – every burst with
/// its numbers – next to what UIKit's own shake gesture does (began / ended / cancelled). In the foreground only. It only
/// records: every row also goes into `ShakeLabJournal` (17e), and it never confirms anything, even during a night.
struct ShakeLabView: View {
    private struct Row: Identifiable {
        let id = UUID()
        let at: Date
        let text: String
    }

    /// The lab's own sums: the sensor itself is the app's one reader.
    private final class Lab {
        var summarizer = ShakeBurstSummarizer()
        var detector = ShakeDetector()
        var recognisedAt: TimeInterval?
    }

    /// After a recognised shake the detector is re-armed this much later, so the next try counts too.
    private static let rearmAfter: TimeInterval = 1.5

    @Environment(AppModel.self) private var model
    @State private var lab = Lab()
    @State private var running = false
    @State private var unavailable = false
    @State private var rows: [Row] = []
    /// Opened when the screen appears, so the file is counted once.
    @State private var journal: ShakeLabJournal?

    var body: some View {
        List {
            Section {
                if running {
                    Button(L("Stop")) { stop() }
                } else {
                    Button(L("Start")) { start() }
                }
                Button(L("Clear")) { rows = [] }
                    .disabled(rows.isEmpty)
                LabeledContent(L("Lines in the journal"), value: String(journal?.lineCount ?? 0))
                if unavailable {
                    Text(L("Motion is not available on this device.")).foregroundStyle(.orange)
                }
            } footer: {
                Text(L("Shake the phone the way you would to confirm getting up. Each burst of motion is listed with its length, samples, peak (g), main axis, direction reversals at 0.5 / 0.8 / 1.2 g and reversals per second – and what iOS itself made of the shake. The lab only records: it stops no alarm and confirms nothing. Every line stays in the lab's journal, also after Clear."))
            }
            Section(L("Newest first")) {
                if rows.isEmpty {
                    Text(L("Nothing yet")).foregroundStyle(.secondary)
                }
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.at, format: .dateTime.hour().minute().second()).font(.caption).foregroundStyle(.secondary)
                        Text(verbatim: row.text).font(.system(.footnote, design: .monospaced))
                    }
                }
            }
        }
        .navigationTitle(L("Shake lab"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if journal == nil { journal = ShakeLabJournal() } }
        .onDisappear { stop() }
        .onReceive(NotificationCenter.default.publisher(for: .deviceShakeBegan)) { _ in add(L("iOS shake: began"), file: "ios began") }
        .onReceive(NotificationCenter.default.publisher(for: .deviceDidShake)) { _ in add(L("iOS shake: ended (a shake)"), file: "ios ended") }
        .onReceive(NotificationCenter.default.publisher(for: .deviceShakeCancelled)) { _ in add(L("iOS shake: cancelled"), file: "ios cancelled") }
    }

    private var motion: MotionShake { model.shakeListening.motion }

    private func start() {
        lab.summarizer = ShakeBurstSummarizer()
        lab.detector.reset()
        lab.recognisedAt = nil
        motion.onLabSample = { s in hear(s) }
        unavailable = !motion.start(.lab)
        running = !unavailable
        if running { note("lab start v=\(DeviceReading.appVersionText()) ios=\(UIDevice.current.systemVersion)") }
    }

    private func stop() {
        guard running else { return }
        motion.stop(.lab)
        motion.onLabSample = nil
        running = false
        if let b = lab.summarizer.finish() { add(ShakeBurstSummarizer.line(b)) }
        note("lab stop")
    }

    private func hear(_ s: ShakeSample) {
        if let b = lab.summarizer.feed(s) { add(ShakeBurstSummarizer.line(b)) }
        if let at = lab.recognisedAt, s.t - at > Self.rearmAfter {
            lab.detector.reset()
            lab.recognisedAt = nil
        }
        if let found = lab.detector.feed(s) {
            lab.recognisedAt = s.t
            add(L("SleepHole: shake recognised") + " · " + ShakeDetector.line(found),
                file: "recognised " + ShakeDetector.line(found))
        }
    }

    /// One row on the screen and one line in the journal, with the same time. `file` is the journal's English text where
    /// the screen's is localized.
    private func add(_ text: String, file: String? = nil) {
        let at = Date()
        note(file ?? text, at: at)
        rows.insert(Row(at: at, text: text), at: 0)
        if rows.count > 200 { rows.removeLast(rows.count - 200) }
    }

    private func note(_ text: String, at date: Date = Date()) {
        if journal == nil { journal = ShakeLabJournal() }
        journal?.add(text, at: date)
    }
}
#endif
