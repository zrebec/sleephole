#if DEBUG   // developer aid: Debug builds only, never part of a Release build
import SleepCore
import SwiftUI

/// Settings → Developer → Next building (owner 2026-12-01): picks the building the NEXT night builds, once. The night
/// and its coins count as usual; buying buildings for coins is not part of this. The choice lives in UserDefaults only.
struct NextBuildingView: View {
    @Environment(AppModel.self) private var model
    @State private var chosen: String?

    /// The shops first, then every other building the night can build, grouped by level.
    static func groups(_ catalog: Catalog) -> [(title: String, entries: [CatalogEntry])] {
        let shops = Shops.ids.compactMap { catalog[$0] }
        var groups: [(title: String, entries: [CatalogEntry])] = [(L("Shops"), shops)]
        for level in 1...4 {
            let rest = catalog.buildable(level: level).filter { $0.kind != .roadLit && !Shops.isShop($0.id) }
            if !rest.isEmpty { groups.append((L("Level \(level)"), rest)) }
        }
        return groups
    }

    var body: some View {
        List {
            Section {
                if let chosen, let name = model.catalog?[chosen]?.displayName {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("Next night builds: \(name)"))
                            Text(verbatim: chosen).font(.caption2.monospaced()).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(L("Clear")) { set(nil) }.buttonStyle(.bordered)
                    }
                } else {
                    Text(L("Nothing chosen – the draw is random.")).foregroundStyle(.secondary)
                }
            }
            if let catalog = model.catalog {
                ForEach(Self.groups(catalog), id: \.title) { group in
                    Section(group.title) {
                        ForEach(group.entries) { e in
                            Button { set(e.id) } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(e.displayName)
                                        Text(verbatim: e.id).font(.caption2.monospaced()).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(L("Level \(e.level)") + " · " + Self.footprintText(e)).foregroundStyle(.secondary)
                                    if chosen == e.id { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                                }
                            }
                            .foregroundStyle(.primary)
                        }
                    }
                }
            }
            Section {} footer: {
                Text(L("The next night – a test night too – builds this building once, then the draw is random again. The night and its coins count as usual. A level above yours is ignored. Developer builds only."))
            }
        }
        .navigationTitle(L("Next building"))
        .onAppear { chosen = model.devNextBuildingId }
    }

    /// "4×4", "2×4".
    static func footprintText(_ e: CatalogEntry) -> String {
        let w = e.footprint.first ?? 1
        return "\(w)×\(e.footprint.count > 1 ? e.footprint[1] : w)"
    }

    private func set(_ id: String?) {
        model.devNextBuildingId = id
        chosen = id
    }
}
#endif
