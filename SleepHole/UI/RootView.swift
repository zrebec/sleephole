import StoreKit
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.requestReview) private var requestReview
    /// `-openTab town|settings` (screenshots)
    @State private var tab: Int = {
        switch DevArgs.value(after: "-openTab") {
        case "town": return 1
        case "stats": return 2
        case "settings": return 3
        case "boxes": return 4
        default: return 0
        }
    }()
    /// Screenshot / agent modes skip the first-run guide.
    private let screenshotMode = DevArgs.list.contains {
        $0 == "-seedNights" || $0 == "-startTestNight" || $0 == "-screenshot"
    }

    /// The tab bar on iOS 18 and below (and wherever UIKit still draws it): an opaque bar (B15).
    private static func solidTabBar() {
        let a = UITabBarAppearance()
        a.configureWithOpaqueBackground()
        a.backgroundColor = .systemBackground
        UITabBar.appearance().standardAppearance = a
        UITabBar.appearance().scrollEdgeAppearance = a
    }

    /// A sheet, cover, alert or dialog is up (or no active window): the rating prompt must not land on it.
    private static var somethingPresented: Bool {
        let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }.flatMap(\.windows).first(where: \.isKeyWindow)
        guard let root = window?.rootViewController else { return true }
        return root.presentedViewController != nil
    }

    var body: some View {
        // `.id(language)`: a language switch rebuilds every screen so all `L(...)` texts are re-read at once
        // (the selected tab survives).
        let lang = model.language
        // 15d: the tabs that draw the town are rebuilt when the look changes (snow on / off), like for a language change;
        // Settings keeps `.id(lang)` so that it does not jump when the switch is tapped
        let look = "\(lang.rawValue)-\(model.snowShown ? "snow" : "summer")"
        TabView(selection: $tab) {
            Tab(L("Today"), systemImage: "moon.stars.fill", value: 0) { TodayView().id(look) }
            Tab(L("Town"), systemImage: "building.2.fill", value: 1) { TownTab().id(look) }
            Tab(L("Parcels"), systemImage: "gift.fill", value: 4) { BoxShopView().id(look) }
                .badge(model.giftsLeft)                                 // 15g: the gifts still to open today (0 = no badge)
            Tab(L("Stats"), systemImage: "chart.bar.fill", value: 2) { StatsView().id(look) }
            Tab(L("Settings"), systemImage: "gearshape.fill", value: 3) { SettingsView().id(lang) }
        }
        .environment(\.locale, lang.locale)
        // the black rest screen (13k) covers the tab bar too; the touch counter watches the whole window
        .overlay {
            if model.rest.resting { RestScreenView().id(lang) }
        }
        .background { RestTouchCatcher(controller: model.rest) }
        // a solid tab bar (B15, owner: no transparency): the iOS 26 glass bar refracted the text scrolled under it
        .toolbarBackground(.visible, for: .tabBar)
        .toolbarBackground(Color(uiColor: .systemBackground), for: .tabBar)
        .onChange(of: model.settingsRequest) { _, _ in tab = 3 }          // "Adjust" on the monthly card
        // the Today island. NOT inside withAnimation: an animated selection change left the TabView half-switched
        // (owner bug 2026-10-03: the sleeping cat of Today stayed on screen over the Town; in the simulator the tab
        // did not switch at all)
        .onChange(of: model.townRequest) { _, _ in tab = 1 }
        .onChange(of: model.notificationsRequest) { _, _ in tab = 3 }     // the warning triangle on Today (no animation!)
        .onAppear { model.settings.theme.apply(); Self.solidTabBar() }
        .onOpenURL { url in if let t = model.tab(for: url) { tab = t } }
        // 1.2.1: after the result screen has gone; if it cannot be shown now, it is not recorded as asked
        .onChange(of: model.reviewRequest) { _, _ in
            guard AppModel.reviewAllowedAtLaunch() else { return }
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                guard model.canShowReviewPrompt, !Self.somethingPresented else { return }
                requestReview()
                model.noteReviewRequested()
            }
        }
        #if DEBUG
        .onChange(of: tab, initial: true) { _, t in model.debugSelectedTab = UIContextNote.tabName(t) }      // B65: for the track at a lock
        #endif
        .task {
            // dev aid (see AppModel.applyLaunchArguments): `-thenTab 1|island|abandon`
            let a = DevArgs.list
            guard let i = a.firstIndex(of: "-thenTab"), a.indices.contains(i + 1) else { return }
            try? await Task.sleep(for: .seconds(4))
            if let t = Int(a[i + 1]) {
                tab = t
            } else if a[i + 1] == "pause" {
                for _ in 0..<120 {                             // wait for the setup of the quick night to end
                    if case .setup? = model.pauseBlock() { try? await Task.sleep(for: .seconds(1)) } else { break }
                }
                model.startPause()
            } else if a[i + 1] == "reroll" {
                model.rerollBuilding()                         // 11b6 screenshots: one draw during the setup
            } else if a[i + 1] == "buybox" {
                let seed = DevArgs.value(after: "-boxSeed", in: a).flatMap(UInt64.init)
                tab = 4
                try? await Task.sleep(for: .seconds(1))
                model.buyBox(seed: seed)                       // 11b4a screenshots: today's box with a chosen draw
            } else if ["gift1", "gift2", "giftopen"].contains(a[i + 1]) {
                tab = 4                                        // 15g screenshots: open the Christmas gifts
                try? await Task.sleep(for: .seconds(1))
                let seed = DevArgs.value(after: "-boxSeed", in: a).flatMap(UInt64.init)
                for n in 1...(a[i + 1] == "gift2" ? 2 : 1) {
                    model.openGift(seed: seed.map { $0 &+ UInt64(n) })
                    if a[i + 1] != "giftopen" { model.openingParcel = nil }
                }
            } else if a[i + 1] == "warning" {
                model.showNotificationSettings()
            } else if a[i + 1] == "abandon" {
                model.abandonNight()
                try? await Task.sleep(for: .seconds(2))
                model.acknowledgeResult()
            } else {
                model.showTown()
            }
        }
        .onChange(of: model.settings.theme) { _, theme in theme.apply() }
        .fullScreenCover(isPresented: Binding(get: { model.needsGuide && !screenshotMode }, set: { _ in })) {
            GuideView().id(lang).environment(\.locale, lang.locale)
                .onAppear { model.guideCoverAppeared() }
        }
        // the guide replayed from Settings (B40): presented here, outside the tabs' `.id(lang)`, so switching the
        // language on its first page rebuilds Settings without closing the sheet
        .sheet(isPresented: Bindable(model).showGuideReplay) {
            GuideView(replay: true).id(lang).environment(\.locale, lang.locale)
        }
    }
}

struct PlaceholderView: View {
    let title: String
    let text: String

    var body: some View {
        NavigationStack {
            ContentUnavailableView(title, systemImage: "hammer.fill", description: Text(text))
                .navigationTitle(title)
        }
    }
}


