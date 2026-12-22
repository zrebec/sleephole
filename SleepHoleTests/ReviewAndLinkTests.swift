import Foundation
import SleepCore
import SwiftData
import Testing
@testable import SleepHole

/// 1.2.1: the rating request and the `sleephole://` links, on the real model.
@MainActor
struct ReviewAndLinkTests {
    func make(onboarded: Bool = true) throws -> (model: AppModel, clock: FakeClock, container: ModelContainer, defaults: UserDefaults) {
        let c = try ModelContainer(for: NightRecord.self, UserProgress.self, CoinSpend.self, ScheduleChange.self,
                                   JokerRecord.self, BoxRecord.self,
                                   configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let suite = "review-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        var s = AppSettings()
        s.schedule = Schedule(bedtime: TimeOfDay(22, 30), wake: TimeOfDay(6, 0))
        let clock = FakeClock(Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 1, hour: 12))!)
        let model = AppModel(context: c.mainContext, catalog: SpriteLibrary.loadFromBundle().catalog, clock: clock,
                             settings: s, servicesEnabled: false, defaults: defaults)
        if onboarded { model.completeOnboarding() }
        return (model, clock, c, defaults)
    }

    /// One full night from the evening of the given October day; leaves its result on screen.
    func night(_ m: AppModel, _ clock: FakeClock, day: Int) {
        let cal = Calendar.current
        clock.now = cal.date(from: DateComponents(year: 2026, month: 10, day: day, hour: 22, minute: 30))!
        m.refresh()
        m.startNight()
        clock.now = cal.date(from: DateComponents(year: 2026, month: 10, day: day + 1, hour: 6, minute: 1))!
        m.refresh()
        m.confirm()
    }

    @Test func askedAfterTheFifthCompleteNightAndRecordedOnlyWhenShown() throws {
        let (m, clock, c, defaults) = try make()
        for day in 1...4 {
            night(m, clock, day: day)
            #expect(m.shownResult?.outcome == .complete)
            #expect(!m.canShowReviewPrompt)          // the result is still on screen
            m.acknowledgeResult()
        }
        #expect(m.reviewRequest == 0)
        night(m, clock, day: 5)
        m.acknowledgeResult()
        #expect(m.reviewRequest == 1)
        #expect(m.canShowReviewPrompt)
        #expect(defaults.object(forKey: AppModel.reviewAtKey) == nil)

        night(m, clock, day: 6)                      // the prompt was not shown: asked again
        m.acknowledgeResult()
        #expect(m.reviewRequest == 2)
        m.noteReviewRequested()
        #expect(defaults.string(forKey: AppModel.reviewVersionKey) == AppModel.appVersion)

        night(m, clock, day: 7)                      // the same version: not again
        m.acknowledgeResult()
        #expect(m.reviewRequest == 2)
        withExtendedLifetime(c) {}
    }

    @Test func notUnderTestsOrWithLaunchArguments() {
        #expect(AppModel.reviewAllowedAtLaunch(args: [], underTest: false))
        #expect(AppModel.reviewAllowedAtLaunch(args: ["/path/SleepHole"], underTest: false))
        #expect(!AppModel.reviewAllowedAtLaunch(args: ["/path/SleepHole", "-screenshot"], underTest: false))
        #expect(!AppModel.reviewAllowedAtLaunch(args: [], underTest: true))
        #expect(!AppModel.reviewAllowedAtLaunch())
    }

    @Test func linksSelectTabs() throws {
        let (m, clock, c, _) = try make()
        let town = URL(string: "sleephole://town")!, today = URL(string: "sleephole://today")!
        #expect(m.tab(for: town) == 1)
        #expect(m.tab(for: today) == 0)
        #expect(m.tab(for: URL(string: "sleephole://settings")!) == nil)
        clock.now = Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 1, hour: 22, minute: 30))!
        m.refresh()
        m.startNight()
        #expect(m.active != nil)
        #expect(m.tab(for: town) == nil)
        #expect(m.tab(for: today) == nil)
        withExtendedLifetime(c) {}
    }

    @Test func linksDoNothingBeforeOnboarding() throws {
        let (m, _, c, _) = try make(onboarded: false)
        #expect(m.tab(for: URL(string: "sleephole://town")!) == nil)
        withExtendedLifetime(c) {}
    }

    @Test func theLinkSchemeAndTheReviewAddress() {
        let types = Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]]
        #expect(types?.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] } == ["sleephole"])
        #expect(AppLinks.writeReview.absoluteString == "https://apps.apple.com/app/id6820125959?action=write-review")
    }
}
