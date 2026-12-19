#if DEBUG   // B65 (15j): evidence for the owner and Opus – never part of Release / TestFlight builds
import SwiftUI

/// What was in front when the phone locked (plan B65): the selected tab, the scene, the rest screen and a presented sheet.
/// One short line for the night's track: "tab=town scene=active rest=0 sheet=none". Names are code labels only.
enum UIContextNote {
    /// The tab's name for the `RootView` selection value (0 Today, 1 Town, 4 Parcels, 2 Stats, 3 Settings).
    static func tabName(_ tag: Int) -> String {
        switch tag {
        case 0: "today"
        case 1: "town"
        case 4: "parcels"
        case 2: "stats"
        case 3: "settings"
        default: "tab\(tag)"
        }
    }

    static func sceneName(_ state: UIApplication.State) -> String {
        switch state {
        case .active: "active"
        case .inactive: "inactive"
        default: "background"
        }
    }

    static func text(tab: String, scene: String, rest: Bool, sheet: String?) -> String {
        "tab=\(tab) scene=\(scene) rest=\(rest ? 1 : 0) sheet=\(sheet ?? "none")"
    }
}

extension AppModel {
    /// The presented sheet / cover the model itself tracks (everything else reads "none").
    var debugSheetName: String? {
        if needsGuide { return "guide" }
        if showGuideReplay { return "guideReplay" }
        if openingParcel != nil { return "parcelOpening" }
        return nil
    }

    /// The `ui` line of the track at a lock.
    @MainActor func uiContextText() -> String {
        UIContextNote.text(tab: debugSelectedTab, scene: UIContextNote.sceneName(UIApplication.shared.applicationState),
                           rest: rest.resting, sheet: debugSheetName)
    }
}

/// Settings → Developer: "Sample the main thread now" – one run of the sampler, its summary shown as read-only text.
struct MainThreadSampleRow: View {
    @State private var lines: [String]?
    @State private var running = false

    private func run() {
        guard !running else { return }
        running = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = MainThreadSampler.sample()
            DispatchQueue.main.async { lines = result ?? ["–"]; running = false }
        }
    }

    var body: some View {
        Button(L("Sample the main thread now"), action: run)
            .disabled(running)
            .onAppear { if DevArgs.list.contains("-runSampler") { run() } }       // screenshots
        if let lines {
            Text(verbatim: lines.joined(separator: "\n")).font(.caption.monospaced()).foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
    }
}
#endif
