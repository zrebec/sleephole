#if DEBUG   // developer screen: not part of Release builds
import SleepCore
import SwiftUI

/// Settings → Developer → Shake lab (14e1, B48): shows live what the phone feels while you shake it – every burst with
/// its numbers – next to what UIKit's own shake gesture does (began / ended / cancelled). In the foreground only, in
/// memory only, and it never confirms anything, even during a night.
struct ShakeLabView: View {
    private struct Row: Identifiable {
        let id = UUID()
        let at: Date
        let text: String
    }

    @State private var motion = MotionShake()
    @State private var running = false
    @State private var unavailable = false
    @State private var rows: [Row] = []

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
                if unavailable {
                    Text(L("Motion is not available on this device.")).foregroundStyle(.orange)
                }
            } footer: {
                Text(L("Shake the phone the way you would to confirm getting up. Each burst of motion is listed with its length, samples, peak (g), main axis, direction reversals at 0.5 / 0.8 / 1.2 g and reversals per second – and what iOS itself made of the shake. Nothing is stored and nothing is confirmed."))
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
        .onDisappear { stop() }
        .onReceive(NotificationCenter.default.publisher(for: .deviceShakeBegan)) { _ in add(L("iOS shake: began")) }
        .onReceive(NotificationCenter.default.publisher(for: .deviceDidShake)) { _ in add(L("iOS shake: ended (a shake)")) }
        .onReceive(NotificationCenter.default.publisher(for: .deviceShakeCancelled)) { _ in add(L("iOS shake: cancelled")) }
    }

    private func start() {
        motion.onBurst = { b in add(ShakeBurstSummarizer.line(b)) }
        unavailable = !motion.start()
        running = motion.isRunning
    }

    private func stop() {
        motion.stop()
        running = false
    }

    private func add(_ text: String) {
        rows.insert(Row(at: Date(), text: text), at: 0)
        if rows.count > 200 { rows.removeLast(rows.count - 200) }
    }
}
#endif
