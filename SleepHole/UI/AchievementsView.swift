import SleepCore
import SwiftUI

/// Texts and icons of the achievements (idea S, owner 2026-09-30).
extension Achievement {
    var icon: String {
        switch self {
        case .firstBuilding: "🏠"
        case .streak3: "🔥"
        case .streak7: "🌟"
        case .streak30: "🏆"
        case .built10: "🏘️"
        case .built50: "🏙️"
        case .built100: "💯"
        case .firstLevel2: "🌳"
        case .firstLevel3: "🏛️"
        case .firstSkyscraper: "🏢"
        case .firstLandmark: "🏰"
        case .firstFun: "🎡"
        case .firstStadium: "⚽"
        case .firstSports: "🏊"
        case .firstShopping: "🛍️"
        case .firstTravel: "🧳"
        case .firstSafety: "🚒"
        case .firstCivic: "🏫"
        case .firstStars: "🔭"
        case .firstNap: "😴"
        case .firstRepair: "🛠️"
        }
    }

    var title: String {
        switch self {
        case .firstBuilding: L("First building")
        case .streak3: L("3 nights in a row")
        case .streak7: L("7 nights in a row")
        case .streak30: L("30 nights in a row")
        case .built10: L("10 nights built")
        case .built50: L("50 nights built")
        case .built100: L("100 nights built")
        case .firstLevel2: L("First level 2 building")
        case .firstLevel3: L("First level 3 building")
        case .firstSkyscraper: L("First skyscraper")
        case .firstLandmark: L("First landmark")
        case .firstFun: L("Big fun in town")
        case .firstStadium: L("Ready to score")
        case .firstSports: L("Town on the move")
        case .firstShopping: L("Big shopping day")
        case .firstTravel: L("Welcome, travellers")
        case .firstSafety: L("In good hands")
        case .firstCivic: L("A town that works")
        case .firstStars: L("Closer to the stars")
        case .firstNap: L("First nap")
        case .firstRepair: L("Ruin repaired")
        }
    }

    var detail: String {
        switch self {
        case .firstBuilding: L("Your first night that built something.")
        case .streak3: L("Three complete nights in a row.")
        case .streak7: L("A whole week of complete nights in a row.")
        case .streak30: L("Thirty complete nights in a row – that's a real habit!")
        case .built10: L("Ten nights that built something (complete or unfinished).")
        case .built50: L("Fifty nights that built something.")
        case .built100: L("A hundred nights that built something.")
        case .firstLevel2: L("A park, museum or library in your town.")
        case .firstLevel3: L("A big building such as a town hall, a cinema or a stadium.")
        case .firstSkyscraper: L("Your town reaches the sky.")
        case .firstLandmark: L("A castle watches over your town.")
        case .firstFun: L("An amusement park or a cinema.")
        case .firstStadium: L("A football stadium.")
        case .firstSports: L("A sports hall or a swimming pool.")
        case .firstShopping: L("A shopping centre, a shopping hall or a long retail park.")
        case .firstTravel: L("A railway station or a hotel.")
        case .firstSafety: L("A police station, a fire station or a hospital.")
        case .firstCivic: L("A town hall, a school or a post office.")
        case .firstStars: L("A church or an observatory.")
        case .firstNap: L("A complete afternoon nap.")
        case .firstRepair: L("A good night rebuilt a ruin.")
        }
    }
}

/// Štatistiky → all achievements; locked ones are grey. Tap one to read what it is for.
struct AchievementsCard: View {
    @Environment(AppModel.self) private var model
    @State private var selected: Achievement?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let big = typeSize.isAccessibilitySize           // 2 columns and whole titles instead of 3 and 2 lines (13e2)
        let unlocked = Dictionary(model.achievements.map { ($0.achievement, $0.key) }, uniquingKeysWith: { a, _ in a })
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: big ? 2 : 3), spacing: 12) {
                ForEach(Achievement.allCases) { a in
                    let key = unlocked[a]
                    Button { selected = selected == a ? nil : a } label: {
                        VStack(spacing: 4) {
                            Text(verbatim: a.icon).font(.system(size: 34))
                                .grayscale(key == nil ? 1 : 0).opacity(key == nil ? 0.35 : 1)
                                .overlay(alignment: .bottomTrailing) {
                                    if key == nil { Image(systemName: "lock.fill").font(.caption2).cardCaption() }
                                }
                            Text(a.title).font(.caption2.weight(.semibold)).multilineTextAlignment(.center)
                                .lineLimit(big ? 99 : 2, reservesSpace: !big)
                            Text(verbatim: key.map(Fmt.dayMonth) ?? "+\(a.reward) 🪙")
                                .font(.caption2).cardCaption()
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(selected == a ? Color.accentColor.opacity(0.15) : .clear,
                                    in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(a.title + ", " + (key == nil ? L("locked") : L("unlocked")))
                    .accessibilityHint(a.detail)
                }
            }
            if let a = selected {
                Text(verbatim: "\(a.icon) \(a.detail)").font(.footnote).cardCaption()
            }
        }
    }
}

/// Result screen: achievements earned by this night.
struct NewAchievements: View {
    let achievements: [Achievement]

    var body: some View {
        if !achievements.isEmpty {
            VStack(spacing: 6) {
                Text(achievements.count == 1 ? L("New achievement!") : L("New achievements!"))
                    .font(.headline).foregroundStyle(Color.readableYellow)
                ForEach(achievements) { a in
                    Text(verbatim: "\(a.icon) \(a.title) · +\(a.reward) 🪙").font(.subheadline)
                }
            }
            .padding(12)
            .background(.yellow.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
        }
    }
}
