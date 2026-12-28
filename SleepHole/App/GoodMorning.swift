import Foundation
import SleepCore

/// 17b: the small values of a night / nap that was confirmed while SleepHole was not in front (a shake on the locked phone).

/// What the result screen needs after the process was killed (the coin receipt and the finished week are computed again).
struct PendingResult: Codable, Equatable {
    static let key = "result.pending"
    /// A result is shown again at most this long after the wake time.
    static let maxAge: TimeInterval = 12 * 3600
    var recordID: String
    var reward: Int
    var levelUp: Int?
    var achievements: [Achievement]
}

/// The "good morning" notification's text.
struct GoodMorningText: Equatable {
    let title: String
    let body: String
}

/// One sound or spoken line of the result's celebration, `after` seconds from its start.
struct CelebrationCue: Equatable {
    enum Kind: Equatable {
        case fx(String)
        case say(Voice.Line)
    }
    let kind: Kind
    var after: Double = 0

    /// A celebration that waited longer than this after the confirmation plays without its spoken line(s): a
    /// "Good morning!" in the evening would be wrong. The sound effects stay.
    static let voiceMaxDelay: TimeInterval = 3 * 3600

    /// `voice: false` leaves the spoken lines out.
    @MainActor
    static func list(outcome: Outcome, isNap: Bool, levelUp: Bool, achievements: Bool,
                     voice: Bool = true) -> [CelebrationCue] {
        var cues: [CelebrationCue]
        switch outcome {
        case .complete where isNap:
            cues = [.init(kind: .fx("fx_sparkle")), .init(kind: .say(.napDone), after: Motion.t(1.2))]
        case .complete:                                  // the WOW (phase UI-2): fanfare, coins, voice
            cues = [.init(kind: .fx("fx_wow")), .init(kind: .fx("fx_coins"), after: Motion.t(1.1)),
                    .init(kind: .say(.buildingDone), after: Motion.t(2.4))]
        case .unfinished: cues = [.init(kind: .fx("building_unfinished"))]
        default: cues = [.init(kind: .fx("building_ruin"))]
        }
        if levelUp { cues.append(.init(kind: .fx("level_up"), after: Motion.t(3.2))) }
        if achievements { cues.append(.init(kind: .fx("fx_sparkle"), after: Motion.t(1.8))) }
        if !voice { cues.removeAll { if case .say = $0.kind { true } else { false } } }
        return cues
    }
}
