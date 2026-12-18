import SleepCore
import SpriteKit
import SwiftUI

/// SKView wrapper with UIKit gestures (smooth pan with inertia, pinch around the fingers, taps).
struct TownSpriteView: UIViewRepresentable {
    let model: TownRenderModel
    let focus: ScenePoint?
    let newest: String?
    let version: Int
    let imageProvider: (String) -> UIImage?
    var textureProvider: ((String) -> SKTexture?)?     // 13p: textures prepared in the background
    var accessibilityEntries: [TownAccessibility.Entry] = []     // 13e3: the buildings for VoiceOver
    var accessibilitySummary = ""
    var winter = false                       // 15d: the island's winter palette
    var paused = false                       // 13k: the rest screen stops the town's drawing
    let onTap: (Int?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onTap: onTap) }

    func makeUIView(context: Context) -> SKView {
        let view = TownSKView()
        view.entries = accessibilityEntries
        view.summary = accessibilitySummary
        view.onActivate = { [weak coordinator = context.coordinator] in coordinator?.onTap($0) }
        view.allowsTransparency = true          // the living sky shows around the floating town
        view.backgroundColor = .clear
        view.ignoresSiblingOrder = false
        view.preferredFramesPerSecond = 60
        let scene = TownScene(size: CGSize(width: 400, height: 800))
        scene.imageProvider = imageProvider
        scene.textureProvider = textureProvider
        scene.winter = winter
        view.presentScene(scene)
        context.coordinator.scene = scene
        context.coordinator.view = view

        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan(_:)))
        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pinch(_:)))
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap(_:)))
        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.doubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        tap.require(toFail: doubleTap)
        [pan, pinch, tap, doubleTap].forEach { view.addGestureRecognizer($0) }
        pan.delegate = context.coordinator
        pinch.delegate = context.coordinator
        scene.show(model, focus: focus, newest: newest)
        context.coordinator.shownVersion = version
        return view
    }

    static func dismantleUIView(_ view: SKView, coordinator: Coordinator) { coordinator.scene?.saveCamera() }

    func updateUIView(_ view: SKView, context: Context) {
        context.coordinator.onTap = onTap
        context.coordinator.scene?.suspended = paused
        if let town = view as? TownSKView {
            town.entries = accessibilityEntries
            town.summary = accessibilitySummary
        }
        guard context.coordinator.shownVersion != version else { return }
        context.coordinator.shownVersion = version
        context.coordinator.scene?.show(model, focus: focus, newest: newest)
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        weak var scene: TownScene?
        weak var view: SKView?
        var onTap: (Int?) -> Void
        var shownVersion = -1

        init(onTap: @escaping (Int?) -> Void) { self.onTap = onTap }

        @objc func pan(_ g: UIPanGestureRecognizer) {
            guard let view else { return }
            let t = g.translation(in: view)
            scene?.pan(by: t)
            g.setTranslation(.zero, in: view)
            if g.state == .ended { scene?.fling(velocity: g.velocity(in: view)) }
        }

        @objc func pinch(_ g: UIPinchGestureRecognizer) {
            guard let view else { return }
            scene?.zoom(by: g.scale, at: g.location(in: view), in: view)
            g.scale = 1
            if g.state == .ended || g.state == .cancelled { scene?.saveCamera() }
        }

        @objc func tap(_ g: UITapGestureRecognizer) {
            guard let view else { return }
            onTap(scene?.building(atView: g.location(in: view)))
        }

        @objc func doubleTap(_ g: UITapGestureRecognizer) {
            guard let view else { return }
            scene?.animateZoom(in: g.location(in: view), view: view)
        }

        func gestureRecognizer(_ g: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
}

/// "Mesto" tab.
struct TownTab: View {
    @Environment(AppModel.self) private var model
    @Environment(SpriteLibrary.self) private var sprites
    /// The open building sheet, by the building's night (not its index: a rebuilt town can shift the indices – L3).
    @State private var selected: NightKey?
    @State private var renaming = false
    @State private var showNumbers = false
    /// L7 (13p): the town is not drawn while its tab is not on screen or the app is not active.
    @State private var onScreen = true
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let snapshot = model.townSnapshot
        let render = model.townRender
        NavigationStack {
            ZStack(alignment: .top) {
                LivingSky(nightSky: model.nightSky)
                if let render {
                    TownSpriteView(model: render, focus: model.townFocus, newest: model.townNewest, version: model.townVersion,
                                   imageProvider: { sprites.image(for: $0) },
                                   textureProvider: { sprites.texture(for: $0) },
                                   accessibilityEntries: snapshot.map { s in
                                       TownAccessibility.entries(s, name: { b in model.catalog?[b.buildingId]?.instanceName(shopOrdinal: b.shopOrdinal) }, level: { model.catalog?[$0]?.level }) } ?? [],
                                   accessibilitySummary: TownAccessibility.summary(buildings: snapshot?.buildings.count ?? 0),
                                   winter: model.snowShown,
                                   paused: model.rest.resting || !onScreen || scenePhase != .active,
                                   onTap: { selected = $0.flatMap { snapshot?.buildings[safe: $0]?.nightKey } })
                        .ignoresSafeArea(edges: [.horizontal, .bottom])
                }
                if SnowfallView.isPresent(snowShown: model.snowShown) {          // 15e: above the town, below the header
                    SnowfallView(resting: model.rest.resting, onScreen: onScreen, scenePhase: scenePhase)
                }
                header(snapshot)
            }
            .navigationTitle(L("Town"))
            .toolbar(.hidden, for: .navigationBar)          // the header card already names the town
            .renameTownAlert(isPresented: $renaming)
            .onAppear {
                onScreen = true
                if DevArgs.list.contains("-openTownNumbers") { showNumbers = true }          // screenshots
                #if DEBUG
                // screenshots: `-openShopSheet` opens the sheet of the newest shop of the town
                if DevArgs.list.contains("-openShopSheet"),
                   let b = snapshot?.buildings.last(where: { Shops.isShop($0.buildingId) }) { selected = b.nightKey }
                #endif
            }
            .onDisappear { onScreen = false }
            .sheet(isPresented: $showNumbers) {
                if let snapshot { TownNumbersSheet(town: snapshot) }
            }
            .sheet(item: Binding(get: { selected.map(SelectedBuilding.init) }, set: { selected = $0?.key })) { sel in
                if let b = snapshot?.building(forNight: sel.key) {
                    BuildingSheet(building: b)
                        .presentationDetents(typeSize.isAccessibilitySize ? [.fraction(0.42), .large] : [.fraction(0.42)])
                }
            }
        }
    }

    @ViewBuilder
    private func header(_ snapshot: TownSnapshot?) -> some View {
        let count = snapshot?.buildings.filter { $0.state == .complete }.count ?? 0
        let people = snapshot.map { TownStats.population($0) } ?? 0
        VStack(spacing: 2) {
            Button {
                renaming = true
            } label: {
                Label { Text(verbatim: model.townName) } icon: { Image(systemName: "pencil").font(.caption) }
                    .font(.headline)
                    .labelStyle(TrailingIconLabelStyle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("Town name: \(model.townName)"))
            .accessibilityHint(L("Rename the town"))
            Text(TownStats.sizeName(residents: people)).font(.caption).foregroundStyle(.secondary)
            Button {
                showNumbers = true
            } label: {
                // the numbers never break across lines; at accessibility sizes the three items are stacked (13e2)
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 14))
                layout {
                    Label { Text(verbatim: "\(count)").lineLimit(1).fixedSize(horizontal: true, vertical: false) }
                        icon: { Image(systemName: "building.2.fill") }
                    Label { Text(verbatim: "\(people)").lineLimit(1).fixedSize(horizontal: true, vertical: false) }
                        icon: { Image(systemName: "person.2.fill") }
                    Text(verbatim: "🪙 \(model.coins)").lineLimit(1).fixedSize(horizontal: true, vertical: false)
                }
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: "\(L("Complete buildings")): \(count), \(L("Residents")): \(people), \(L("Coins")): \(model.coins)"))
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(L("The town in numbers"))
            if (snapshot?.buildings.isEmpty ?? true) {
                Text(L("Your first building appears after your first night 🌙")).font(.caption)
            }
        }
        .font(.subheadline.bold())
        .padding(.horizontal, 14).padding(.vertical, 8)
        .glassCard(cornerRadius: 18)
        .padding(.top, 8)
    }
}

/// "My Town ✎" – the pencil after the text.
struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) { configuration.title; configuration.icon.cardCaption() }
    }
}

private struct SelectedBuilding: Identifiable {
    let key: NightKey
    var id: NightKey { key }
}

extension TownSnapshot {
    /// The building of a night – the stable handle for a selection, whatever a rebuild did to the order (L3).
    func building(forNight key: NightKey) -> TownBuilding? { buildings.first { $0.nightKey == key } }
}

struct BuildingSheet: View {
    @Environment(AppModel.self) private var model
    let building: TownBuilding

    var body: some View {
        // as before at the default size; a text too tall for the sheet (big text sizes) scrolls instead (13e2)
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }.scrollBounceBehavior(.basedOnSize)
        }
    }

    private var content: some View {
        let name = model.catalog?[building.buildingId]?.instanceName(shopOrdinal: building.shopOrdinal) ?? L("Building")
        let spoken = TownAccessibility.sentence(of: building, name: name, level: model.catalog?[building.buildingId]?.level)
        return VStack(spacing: 10) {
            BuildingImage(id: sheetSprite, progress: building.state == .unfinished ? 0.6 : 1, maxHeight: 130)
                .accessibilityHidden(true)
            VStack(spacing: 10) {
                Text(name).font(.title2.bold())
                Text(L("Night of \(Fmt.fullDate(building.nightKey))")).foregroundStyle(.secondary)
                let residents = Population.residents(of: building)
                if residents > 0 {
                    Label(L("\(residents) people live here"), systemImage: "person.2.fill").foregroundStyle(.secondary)
                }
                switch building.state {
                case .complete:
                    Label(building.repairedLater ? L("Repaired 🛠️ – the ruin is a building again")
                          : building.completedLater ? L("Finished later 💪") : L("Complete 🎉"), systemImage: "checkmark.seal.fill")
                        .foregroundStyle(Color.readableGreen)
                case .unfinished:
                    Label(L("Unfinished – your next good night will finish it"), systemImage: "hammer.fill").foregroundStyle(Color.readableOrange)
                case .ruins:
                    Label(L("Ruins – part of the town too 🌱"), systemImage: "leaf.fill").foregroundStyle(.secondary)
                }
            }
            .accessibilityRepresentation {                      // 13y2: one element with the whole card, not line by line
                Text(verbatim: spoken).accessibilityIdentifier("buildingSheetSummary")
            }
        }
        .padding()
    }

    private var sheetSprite: String {
        guard building.state == .ruins else { return building.buildingId }
        return model.catalog?.overlayId("o-ruin", footprintKey: building.placement.footprintKey) ?? "o-ruin-1"
    }
}

enum TownStats {
    /// Residents of the whole town (SleepCore `Population`, deterministic per building).
    static func population(_ town: TownSnapshot) -> Int { Population.total(town) }

    static func sizeName(residents: Int) -> String {
        switch TownSize.of(residents: residents) {
        case .hamlet: L("Hamlet")
        case .village: L("Village")
        case .smallTown: L("Small town")
        case .town: L("Town")
        case .city: L("City (large)")
        case .bigCity: L("Big city")
        case .metropolis: L("Metropolis")
        }
    }
}

/// "The town in numbers": explains why the header's building count and the Stats' "nights built" can differ.
struct TownNumbersSheet: View {
    @Environment(AppModel.self) private var model
    @ScaledMetric(relativeTo: .body) private var emojiWidth: CGFloat = 26      // the emoji column grows with the text size (13e2)
    @Environment(\.dismiss) private var dismiss
    let town: TownSnapshot

    var body: some View {
        let complete = town.buildings.filter { $0.state == .complete }.count
        let unfinished = town.buildings.filter { $0.state == .unfinished }.count
        let ruins = town.buildings.filter { $0.state == .ruins }.count
        let people = TownStats.population(town)
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    VStack(spacing: 10) {
                        row("building.2.fill", L("Complete buildings"), complete)
                        row("hammer.fill", L("Unfinished buildings"), unfinished)
                        row("leaf.fill", L("Ruins (count)"), ruins)
                        row("lightbulb.fill", L("Lit street cells"), town.layout.litRoads.count)
                        row("person.2.fill", L("Residents"), people)
                        row("moon.stars.fill", L("Nights built"), model.builtNights)
                    }
                    .padding(14)
                    .glassCard()
                    Text(L("Ruins, unfinished buildings and lit streets are part of the town too, so the numbers can differ from the nights you built."))
                        .font(.footnote).cardCaption().multilineTextAlignment(.center)
                }
                .padding()
            }
            .navigationTitle(L("The town in numbers"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("Done")) { dismiss() } } }
        }
        .presentationDetents([.medium])
    }

    private func row(_ icon: String, _ title: String, _ value: Int) -> some View {
        HStack {
            Image(systemName: icon).frame(width: emojiWidth)
            Text(title)
            Spacer()
            Text(verbatim: "\(value)").bold().monospacedDigit()
        }
        .font(.subheadline)
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
