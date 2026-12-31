import Foundation
import SleepCore
import SwiftData
import SwiftUI
import Testing
import UIKit
@testable import SleepHole

/// Renders every screen in every phase (evaluates the SwiftUI bodies) with a FakeClock-driven model.
@MainActor
struct ViewsTests {
    let sprites = SpriteLibrary.loadFromBundle()
    let cal = Calendar.current

    init() { AudioKeeper.muted = true }

    /// 10h: the scaffold sits on the building's ground point at the building's scale.
    @Test func scaffoldGeometry() throws {
        let cat = try #require(sprites.catalog)
        func check(_ bid: String, _ sid: String) throws {
            let b = try #require(cat[bid]), sc = try #require(cat[sid])
            // the building as BuildingImage shows it: fitted into 190 x 150
            let k = min(190 / CGFloat(b.size[0]), 150 / CGFloat(b.size[1]))
            let size = CGSize(width: CGFloat(b.size[0]) * k, height: CGFloat(b.size[1]) * k)
            let r = ScaffoldGeometry.frame(buildingSize: size, buildingPx: b.size, buildingAnchor: b.anchor,
                                           scaffoldPx: sc.size, scaffoldAnchor: sc.anchor)
            #expect(abs(r.width / CGFloat(sc.size[0]) - k) < 0.0001)
            let gx = b.anchor[0] * Double(size.width), gy = (1 - b.anchor[1]) * Double(size.height)
            #expect(abs(Double(r.minX) + sc.anchor[0] * Double(r.width) - gx) < 0.001)
            #expect(abs(Double(r.minY) + (1 - sc.anchor[1]) * Double(r.height) - gy) < 0.001)
        }
        try check("l1-house-a-0", "o-scaffold-1")
        try check("l3-police", "o-scaffold-2")
        try check("l4-sky-d-0", "o-scaffold-2")         // tall: scaled down by the 150 pt limit
        let tall = try #require(cat["l4-sky-d-0"])
        #expect(150 / CGFloat(tall.size[1]) < 190 / CGFloat(tall.size[0]))
    }

    /// 18b3: under a 4×4 / 2×4 building the plate is at the building's scale, on the same ground point, inside the stage.
    @Test func bigSitePlateStandsUnderTheBuilding() throws {
        let cat = try #require(sprites.catalog)
        let stage = ConstructionSite.canvasSize
        let big = cat.entries.filter { $0.level >= 1 && BigSiteGeometry.footprints.contains($0.footprintKey) }
            .filter { $0.kind != .overlay }
        #expect(Set(big.map(\.footprintKey)) == ["4", "2x4"])
        func ground(_ r: CGRect, _ e: CatalogEntry) -> CGPoint {
            CGPoint(x: r.minX + e.anchor[0] * r.width, y: r.minY + (1 - e.anchor[1]) * r.height)
        }
        for b in big {
            let plate = try #require(cat[cat.overlayId("o-site", footprintKey: b.footprintKey)])
            for shift in [0.0, 28] {
                let l = try #require(BigSiteGeometry.layout(building: b, plate: plate, stage: stage,
                                                            centreX: stage.width / 2 - 40 + shift))
                let g = ground(l.building, b), gp = ground(l.plate, plate)
                #expect(abs(g.x - gp.x) < 0.001 && abs(g.y - gp.y) < 0.001, "\(b.id)")
                #expect(abs(l.building.width / CGFloat(b.size[0]) - l.scale) < 0.0001)
                #expect(abs(l.plate.width / CGFloat(plate.size[0]) - l.scale) < 0.0001)
                let group = l.building.union(l.plate)
                #expect(CGRect(origin: .zero, size: stage).insetBy(dx: -0.001, dy: -0.001).contains(group), "\(b.id) \(group)")
                // the scaffold stays inside as well
                let sc = try #require(cat[cat.overlayId("o-scaffold", footprintKey: b.footprintKey)])
                let r = ScaffoldGeometry.frame(buildingSize: l.building.size, buildingPx: b.size, buildingAnchor: b.anchor,
                                               scaffoldPx: sc.size, scaffoldAnchor: sc.anchor)
                    .offsetBy(dx: l.building.minX, dy: l.building.minY)
                #expect(CGRect(origin: .zero, size: stage).insetBy(dx: -0.5, dy: -0.5).contains(r), "\(b.id) scaffold \(r)")
            }
        }
    }

    /// 18b3: a stage too narrow for the plate shrinks building and plate together.
    @Test func bigSiteShrinksAsOneGroup() throws {
        let cat = try #require(sprites.catalog)
        let b = try #require(cat["l4-castle-a"]), plate = try #require(cat["o-site-4"])
        let l = try #require(BigSiteGeometry.layout(building: b, plate: plate, stage: CGSize(width: 120, height: 260), centreX: 40))
        let group = l.building.union(l.plate)
        #expect(abs(group.width - 120) < 0.001 && group.minX > -0.001)
        #expect(abs(l.plate.width / CGFloat(plate.size[0]) - l.building.width / CGFloat(b.size[0])) < 0.0001)
    }

    /// 18b3: the confirmed picture of the small footprints is not laid out by the new path.
    @Test func smallSitesKeepTheOldLayout() throws {
        let cat = try #require(sprites.catalog)
        let small = cat.entries.filter { $0.level >= 1 && ["1", "2"].contains($0.footprintKey) }
        #expect(small.count > 20)
        for b in small {
            let plate = try #require(cat[cat.overlayId("o-site", footprintKey: b.footprintKey)])
            #expect(BigSiteGeometry.layout(building: b, plate: plate, stage: ConstructionSite.stageSize, centreX: 120) == nil)
        }
    }

    @Test func scaffoldVisibilityAndGrowth() {
        #expect(ScaffoldGeometry.isVisible(progress: 0))
        #expect(ScaffoldGeometry.isVisible(progress: 0.99))
        #expect(!ScaffoldGeometry.isVisible(progress: 1))
        let now = Date()
        #expect(ScaffoldGeometry.growsOnAppear(startedAt: now.addingTimeInterval(-3), now: now))
        #expect(!ScaffoldGeometry.growsOnAppear(startedAt: now.addingTimeInterval(-30), now: now))
        #expect(!ScaffoldGeometry.growsOnAppear(startedAt: nil, now: now))
    }

    /// B37: the caption's setup end follows a start after bedtime, to the minute.
    @Test func captionSetupEndFollowsTheClock() {
        let w = NightWindow(key: NightKey(date: date(6, 6), calendar: .current), bedtime: date(5, 21, 30), wake: date(6, 6, 30))
        var r = SleepRules()
        #expect(HomeView.captionSetupEnd(now: date(5, 21, 25), w: w, rules: r) == date(5, 21, 35))
        #expect(HomeView.captionSetupEnd(now: date(5, 21, 30), w: w, rules: r) == date(5, 21, 35))
        #expect(HomeView.captionSetupEnd(now: date(5, 21, 40), w: w, rules: r) == date(5, 21, 45))
        #expect(HomeView.captionSetupEnd(now: date(5, 21, 59), w: w, rules: r) == date(5, 22, 4))
        r.setupGrace = 10 * 60
        #expect(HomeView.captionSetupEnd(now: date(5, 21, 40), w: w, rules: r) == date(5, 21, 50))
    }

    @Test func minuteStartRoundsDown() {
        let d = date(5, 21, 40).addingTimeInterval(37.5)
        #expect(HomeView.minuteStart(d) == date(5, 21, 40))
    }

    func date(_ d: Int, _ h: Int, _ m: Int = 0) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 10, day: d, hour: h, minute: m))!
    }

    func makeModel(at now: Date, language: AppLanguage = .en) -> (AppModel, FakeClock, ModelContainer) {
        let c = try! ModelContainer(for: NightRecord.self, UserProgress.self, CoinSpend.self, ScheduleChange.self, JokerRecord.self, BoxRecord.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let clock = FakeClock(now)
        var s = AppSettings()
        s.wakeCode = "1234"
        let m = AppModel(context: c.mainContext, catalog: sprites.catalog, clock: clock, settings: s, servicesEnabled: false)
        m.language = language
        return (m, clock, c)
    }

    func render<V: View>(_ view: V, _ model: AppModel) {
        let host = UIHostingController(rootView: view.environment(model).environment(sprites))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date() + 0.15)
        window.isHidden = true
    }

    @Test(arguments: AppLanguage.allCases) func todayInTheEarlyWindow(language: AppLanguage) {
        let (m, clock, _) = makeModel(at: date(5, 12), language: language)
        clock.now = date(5, 20, 0); m.refresh()
        #expect(m.canStartEarly)
        render(TodayView(), m)                                      // early start available
        render(FirstNightBriefing(early: true), m)
        render(FirstNightBriefing(), m)
        m.startNight(early: true)
        render(TodayView(), m)                                      // early night, setup
        m.abandonNight(); m.acknowledgeResult()
        #expect(m.tonightPlayed)
        render(TodayView(), m)                                      // early night cancelled, tonight already played
    }

    @Test(arguments: AppLanguage.allCases) func todayInEveryPhase(language: AppLanguage) {
        let (m, clock, _) = makeModel(at: date(5, 12), language: language)
        render(TodayView(), m)                                      // idle
        clock.now = date(5, 22, 25); m.refresh()
        render(TodayView(), m)                                      // canStart
        m.startNight()
        render(TodayView(), m)                                      // building, setup grace
        clock.now = date(5, 23); m.refresh()
        render(TodayView(), m)                                      // building, locked phone
        render(SleepSoundSheet(), m)
        m.playSleepSound(.rainTent, minutes: 30)
        render(TodayView(), m)                                      // sleep sound label
        m.stopSleepSound()
        m.append(.leftApp)
        clock.now += 60; m.refresh()
        render(TodayView(), m)                                      // collapsed
        clock.now = date(6, 6, 10); m.refresh()
        render(TodayView(), m)                                      // confirm window open
        clock.now = date(6, 6, 31); m.refresh()
        #expect(m.phase == .alarm)
        render(TodayView(), m)                                      // alarm
        m.confirm()
        render(TodayView(), m)                                      // result: ruins
        m.acknowledgeResult()
        for (day, late) in [(6, 60.0), (7, 1800.0)] {               // complete, unfinished
            clock.now = date(day, 22, 25); m.refresh(); m.startNight()
            clock.now = date(day + 1, 6, 30) + late; m.refresh(); m.confirm()
            render(TodayView(), m)
            render(ResultView(), m)
            m.acknowledgeResult()
        }
        clock.now = date(8, 13, 30); m.refresh()
        render(TodayView(), m)                                      // home: nap available, sleep disabled
        m.startNap(); render(TodayView(), m)                        // nap screen (setup)
        clock.now += 5 * 60; m.refresh(); render(TodayView(), m)    // resting
        m.append(.leftApp); clock.now += 30; m.append(.returned); render(TodayView(), m)   // interrupted
        clock.now = date(8, 14, 0); m.refresh(); m.confirm()
        render(TodayView(), m)                                      // nap result
        m.acknowledgeResult()
        clock.now = date(8, 23, 30); m.refresh(); render(TodayView(), m)   // too late for tonight
        m.startTestNight(); render(TodayView(), m)                  // debug canStart
        m.startNight(); clock.now += 240; m.refresh(); m.confirm()
        render(TodayView(), m)                                      // debug result
    }

    @Test(arguments: AppLanguage.allCases) func theNightScreenWarnsWhenTheBudgetRunsLow(language: AppLanguage) {
        let (m, clock, _) = makeModel(at: date(5, 12), language: language)
        clock.now = date(5, 22, 25); m.refresh(); m.startNight()
        for i in 0..<2 {                                            // 24 s of 30 s: low
            clock.now = date(6, 1, i); m.append(.leftApp)
            clock.now += 12; m.append(.returned)
        }
        #expect(m.awayBudgetState() == .low)
        render(TodayView(), m)
        clock.now = date(6, 1, 5); m.append(.leftApp)
        clock.now += 8; m.append(.returned)                         // 32 s: used up
        #expect(m.awayBudgetState() == .spent)
        render(TodayView(), m)
        #expect(!L("Tonight's \(30) s out of the app are used up – please stay with SleepHole now: one more trip and tonight's building comes down 🌙").isEmpty)
    }

    @Test(arguments: AppLanguage.allCases) func settingsTownRootAndDebugScreens(language: AppLanguage) {
        let (m, clock, _) = makeModel(at: date(5, 12), language: language)
        render(SettingsView(), m)
        render(NightLogView(), m)
        render(TownTab(), m)                                        // empty town
        for d in 5...9 {
            clock.now = date(d, 22, 25); m.refresh(); m.startNight()
            clock.now = date(d + 1, 6, 31); m.refresh(); m.confirm(); m.acknowledgeResult()
        }
        render(TownTab(), m)                                        // town with buildings
        render(BoxShopView(), m)                                    // the box shop: available / not enough
        m.buyBox(seed: 5); render(BoxShopView(), m)                 // ... and with today's postcard
        render(NightLogView(), m)
        render(RootView(), m)
        render(PlaceholderView(title: "x", text: "y"), m)
        render(NavigationStack { DetectionTestView() }, m)
        render(NavigationStack { PlansView() }, m)
        render(ConstructionSite(buildingId: "l3-police", progress: 0.5), m)
        render(NightSky(), m)
        render(LevelInfo(), m)
        render(NavigationStack { CreditsView() }, m)
    }

    @Test(arguments: AppLanguage.allCases) func statsSleepChartAndAverageCard(language: AppLanguage) {
        let (m, clock, _) = makeModel(at: date(5, 12), language: language)
        for d in 5...9 {
            clock.now = date(d, 22, 25); m.refresh(); m.startNight()
            clock.now = date(d + 1, 6, 31); m.refresh(); m.confirm(); m.acknowledgeResult()
        }
        let plain = Stats.summary(m.coreResults(), today: NightKey(year: 2026, month: 10, day: 11), calendar: cal)
        #expect(!StatsView.showsSleep(plain, on: true))                        // no night has a value
        render(StatsView(), m)                                                 // switch off
        m.settings.usesHealth = true
        render(StatsView(), m)                                                 // switch on, no data
        render(NightChart(points: plain.series, bedtime: m.settings.schedule, showsSleep: true), m)
        let results = (0..<4).map { i -> NightResult in
            let start = date(5 + i, 22, 30)
            return NightResult(key: NightKey(year: 2026, month: 10, day: 5 + i), outcome: .complete, buildingId: nil,
                               startedAt: start, confirmedAt: date(6 + i, 6, 30),
                               fellAsleepAt: i == 2 ? nil : start + 1200, asleepSeconds: i == 2 ? nil : 7 * 3600)
        }
        let s = Stats.summary(results, today: NightKey(year: 2026, month: 10, day: 9), calendar: cal)
        let withData = s.series
        #expect(s.averageFellAsleep == TimeOfDay(22, 50) && s.averageMinutesToSleep == 20)
        #expect(StatsView.showsSleep(s, on: true) && !StatsView.showsSleep(s, on: false))
        render(NightChart(points: withData, bedtime: m.settings.schedule, showsSleep: true), m)
        render(NightChart(points: withData, bedtime: m.settings.schedule, showsSleep: false), m)
        render(NightChart(points: withData, bedtime: m.settings.schedule, showsSleep: true,
                          initialSelection: withData[1].key), m)                // a selected night, with sleep data
        render(NightChart(points: withData, bedtime: m.settings.schedule, showsSleep: true,
                          initialSelection: withData[2].key), m)                // a selected night without a value
        #expect(!L("The start dot has the night's colour from the calendar. The line runs from the start to getting up and fades towards the morning. The dashed lines are your bedtime and wake-up.").isEmpty)
    }

    @Test func regularityWordFollowsTheRoundedNumber() {
        #expect(StatsView.regularityLevel(15.3) == .excellent && StatsView.regularityLevel(15.6) == .good)
        #expect(StatsView.regularityLevel(30.4) == .good && StatsView.regularityLevel(30.6) == .varies)
        #expect(StatsView.regularityLevel(0) == .excellent)
    }

    @Test func chartLegendAndGradientRules() {
        let key = NightKey(year: 2026, month: 10, day: 5)
        func pt(asleep: Double?, up: Double? = 1080, start: Double? = 600, _ o: Outcome = .complete) -> NightPoint {
            NightPoint(key: key, startMinutes: start, wakeMinutes: nil, asleepMinutes: asleep, outcome: o, upMinutes: up)
        }
        let health = pt(asleep: 650), plain = pt(asleep: nil)
        #expect(!NightChart.drawsGradient(health, showsSleep: true) && NightChart.drawsGradient(plain, showsSleep: true))
        #expect(NightChart.drawsGradient(health, showsSleep: false))                 // switch off: everything is a gradient
        #expect(!NightChart.drawsGradient(pt(asleep: nil, up: nil), showsSleep: true))
        #expect(NightChart.drawsSleepLine(health, showsSleep: true) && !NightChart.drawsSleepLine(health, showsSleep: false))
        #expect(!NightChart.drawsSleepLine(plain, showsSleep: true))
        #expect(NightChart.legendItems(points: [health], showsSleep: true) == [.fallingAsleep, .fellAsleepDot, .sleep, .outcome(.complete)])
        #expect(NightChart.legendItems(points: [health, plain, pt(asleep: nil, .excused), pt(asleep: 650, .ruins)], showsSleep: true)
                == [.fallingAsleep, .fellAsleepDot, .sleep, .withoutHealth, .outcome(.complete), .outcome(.ruins), .outcome(.excused)])
        #expect(NightChart.legendItems(points: [health, plain], showsSleep: false) == [.outcome(.complete)])
        #expect(NightChart.legendItems(points: [], showsSleep: true).isEmpty)
        let colors = NightChart.gradientColors(.unfinished)
        #expect(colors == [CalendarGrid.color(.unfinished), CalendarGrid.color(.unfinished).opacity(0.25)])
        let hidden = NightChart.hidingSleep([health, health, health], count: 2)
        #expect(hidden.map(\.asleepMinutes) == [650, nil, nil] && hidden[2].upMinutes == 1080)
        #expect(StatsView.chartSeries([health, health], args: ["-hideSleepFor", "1"]).map(\.asleepMinutes) == [650, nil])
        #expect(StatsView.chartSeries([health], args: []).map(\.asleepMinutes) == [650])
    }

    private func pick(_ l: AppLanguage, en: String, sk: String, cs: String) -> String { l == .en ? en : l == .sk ? sk : cs }

    @Test(arguments: AppLanguage.allCases) func chartCalloutTexts(language: AppLanguage) {
        Lang.current = language
        defer { Lang.current = .en }
        let key = NightKey(year: 2026, month: 10, day: 5)
        let both = NightPoint(key: key, startMinutes: 630, wakeMinutes: 390, asleepMinutes: 655.4, outcome: .complete)   // 22:30 / 22:55
        let plain = NightPoint(key: key, startMinutes: 630, wakeMinutes: 390, asleepMinutes: nil, outcome: .complete)
        let date = Fmt.dayMonth(key)
        #expect(NightChart.callout(nil, showsSleep: true) == pick(language, en: "Tap a night to see it.", sk: "Ťukni na noc a uvidíš ju.", cs: "Klepni na noc a uvidíš ji."))
        #expect(NightChart.callout(both, showsSleep: true)
                == pick(language, en: "\(date) · start 22:30 · asleep 22:55 · after 25 min", sk: "\(date) · začiatok 22:30 · spánok prišiel 22:55 · po 25 min", cs: "\(date) · začátek 22:30 · usnutí 22:55 · po 25 min"))
        #expect(NightChart.callout(plain, showsSleep: true) == pick(language, en: "\(date) · start 22:30", sk: "\(date) · začiatok 22:30", cs: "\(date) · začátek 22:30"))
        #expect(NightChart.callout(both, showsSleep: false) == NightChart.callout(plain, showsSleep: false))
    }

    @Test func yAxisCoversEveningToMorningInWholeHours() {
        let up = NightPoint(key: NightKey(year: 2026, month: 10, day: 1), startMinutes: 560, wakeMinutes: nil,
                            asleepMinutes: 650, outcome: .complete, upMinutes: 1100)
        let d = NightChart.yDomain(points: [up], bed: 630, wake: 1110)          // 22:30 / 06:30
        #expect(d == 480...1200)                                                // 20:00 ... 08:00
        #expect(NightChart.yTicks(d) == [480, 600, 720, 840, 960, 1080, 1200])
        #expect(NightChart.yDomain(points: [], bed: 630, wake: 700) == 600...1080)   // minimum span of 8 h
        #expect(NightChart.yTicks(0...960) == [0, 240, 480, 720, 960])         // long axes thin out
        #expect(NightChart.clock(afterNoon: 1080) == Fmt.time(minutesOfDay: 360))
    }

    @Test func calloutAddsGettingUp() {
        let key = NightKey(year: 2026, month: 10, day: 18)
        let p = NightPoint(key: key, startMinutes: 565, wakeMinutes: nil, asleepMinutes: 656, outcome: .complete, upMinutes: 1080)
        #expect(NightChart.callout(p, showsSleep: true).hasSuffix(NightChart.clock(afterNoon: 1080)))
        #expect(NightChart.callout(p, showsSleep: false).contains(NightChart.clock(afterNoon: 1080)))
        let none = NightPoint(key: key, startMinutes: 565, wakeMinutes: nil, asleepMinutes: nil, outcome: .complete)
        #expect(!NightChart.callout(none, showsSleep: false).contains(NightChart.clock(afterNoon: 1080)))
    }

    @Test func chartSelectionRules() {
        #expect(NightChart.nearestIndex(x: 2.4, count: 5) == 2 && NightChart.nearestIndex(x: 2.6, count: 5) == 3)
        #expect(NightChart.nearestIndex(x: -0.4, count: 5) == 0 && NightChart.nearestIndex(x: 9, count: 5) == 4)
        #expect(NightChart.nearestIndex(x: 1, count: 0) == nil && NightChart.nearestIndex(x: .nan, count: 5) == nil)
        let a = NightKey(year: 2026, month: 10, day: 1), b = NightKey(year: 2026, month: 10, day: 2)
        #expect(NightChart.toggled(nil, tapped: a) == a && NightChart.toggled(a, tapped: b) == b && NightChart.toggled(a, tapped: a) == nil)
        #expect(NightChart.labelStep(count: 7) == 1 && NightChart.labelStep(count: 12) == 1)
        #expect(NightChart.labelStep(count: 14) == 2 && NightChart.labelStep(count: 24) == 2 && NightChart.labelStep(count: 30) == 5)
        #expect(NightDetail.minutesToSleep(startMinutes: 630, asleepMinutes: 655.4) == 25)
        #expect(NightDetail.minutesToSleep(startMinutes: 700, asleepMinutes: 655) == 0)             // never negative
        let series = (1...5).map { NightPoint(key: NightKey(year: 2026, month: 10, day: $0), startMinutes: 600, wakeMinutes: nil, asleepMinutes: nil, outcome: .complete) }
        #expect(StatsView.launchChartNight(series, args: ["-selectChartNight", "1"]) == series[3].key)
        #expect(StatsView.launchChartNight(series, args: ["-selectChartNight", "9"]) == nil && StatsView.launchChartNight(series, args: []) == nil)
    }

    @Test(arguments: AppLanguage.allCases) func effectsAndJokers(language: AppLanguage) {
        let (m, clock, _) = makeModel(at: date(5, 12), language: language)
        render(JokerCard(), m)
        render(JokerSheet(), m)
        m.useJoker(.bronze)
        render(JokerCard(), m)                                      // active joker
        render(JokerSheet(), m)                                     // "Used" list, blocked tiers
        render(GoodNightSplash(nap: false) {}, m)
        render(GoodNightSplash(nap: true) {}, m)
        render(ZStack { SunRays(); DustPuff(); SparkleBurst() }.frame(width: 340, height: 300), m)
        render(NavigationStack { SoundEffectsTestView() }, m)
        render(TownIslandView(crane: true).frame(height: 210), m)
        render(LivingSky(), m)
        clock.now = date(6, 22, 25); m.refresh()
        render(LivingSky(), m)                                      // dusk palette
        for theme in AppTheme.allCases { m.settings.theme = theme; theme.apply() }
        #expect(m.settings.theme == .dark)
    }

    @Test(arguments: AppLanguage.allCases) func pauseAndExpiry(language: AppLanguage) {
        let (m, clock, _) = makeModel(at: date(5, 22, 25), language: language)
        m.refresh(); m.startNight()
        clock.now = date(6, 1, 0); m.refresh()
        render(TodayView(), m)                                      // "Pause · 0 🪙"
        m.startPause()
        render(TodayView(), m)                                      // pause running, the crane rests
        clock.now = date(6, 1, 20); m.append(.leftApp); clock.now += 9; m.append(.returned)
        render(TodayView(), m)                                      // "Out of the app tonight: 9s of 30s", 2nd pause too dear
        clock.now = date(6, 6, 31); m.refresh(); m.confirm(code: "1234")
        render(TodayView(), m)                                      // result without the no-pause bonus
        m.acknowledgeResult()
        render(NightDetail(key: NightKey(year: 2026, month: 10, day: 6)), m)      // 🌙 Pauses: 1×
        render(JournalCard(), m)                                    // "Night pauses: 1"
        render(ExpiryCard(expiry: clock.now + 20 * 3600, now: clock.now), m)
        render(ExpiryCard(expiry: clock.now + 600, now: clock.now), m)
        #expect(NightView.countdown(588) == "9:48" && NightView.countdown(-3) == "0:00")
        #expect(GuideText.ruleGroups.count == 10 && GuideText.ruleGroups.allSatisfy { !$0.items.isEmpty })
    }
}
