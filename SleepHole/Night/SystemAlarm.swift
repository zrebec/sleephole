import ActivityKit
import AlarmKit
import AppIntents
import Foundation
import SwiftUI
import UIKit

// The system alarm (phase F6b): an AlarmKit alarm that rings in silent mode and during a Focus even when iOS has
// closed the app at night. It is the BACKUP of the in-app alarm, which stays THE alarm (the night rules R3 depend on
// it): scheduled when a night / nap starts, moved behind our own alarm when that really rings, cancelled by the
// wake-up confirmation. See docs/IMPLEMENTATION_PLAN.md, F6 "Final design of the system alarm".

/// What the phone lets SleepHole do with system alarms.
enum SystemAlarmConsent: Equatable {
    /// iOS < 26, or this build never uses the real thing (simulator, tests, `-mute`).
    case unavailable
    case notAsked
    case denied
    case allowed
}

/// THE system alarm: at most one is scheduled at a time.
@MainActor
protocol SystemAlarm: AnyObject {
    var consent: SystemAlarmConsent { get }
    /// True only while THE alarm (the backup) is alerting right now – not the pre-alarm, not the lock-screen warning.
    var isRinging: Bool { get }
    /// Asks the owner once (iOS shows its own alert only while the state is `notAsked`) and returns the answer.
    func requestConsent() async -> SystemAlarmConsent
    /// Schedules THE one system alarm (replacing an earlier one). Returns false when it could not be scheduled.
    @discardableResult func schedule(at date: Date, soundFile: String) async -> Bool
    /// Cancels a scheduled alarm and stops a ringing one (every alarm of the app, the lock-screen warning too).
    func cancel()
    /// The lock-screen warning (B25/B26): a SEPARATE alarm that rings at once, so it can be heard over the Camera on the
    /// lock screen. It never touches THE alarm above. Returns false when it could not be set.
    /// The title carries the `seconds` the owner has left (the number the notification shows too).
    @discardableResult func ringWarning(soundFile: String, seconds: Int) async -> Bool
    /// Stops / cancels ONLY the warning alarm (ringing or still waiting).
    func stopWarning()
    /// Stops every alarm of the app that is ringing right now; alarms that still wait are left alone.
    func stopRinging()
    /// W7 (14b1): schedules the silent pre-alarm (a THIRD alarm with its own id, never THE alarm), replacing an earlier
    /// pre-alarm. Returns false when it could not be scheduled.
    @discardableResult func schedulePreAlarm(at date: Date) async -> Bool
    /// Stops / cancels ONLY the pre-alarm (ringing or still waiting). Idempotent.
    func endPreAlarm()
    /// Cancels THE alarm and the lock-screen warning, never the pre-alarm (`cancel()` ends every alarm of the app).
    func cancelBackup()
    #if DEBUG
    /// Developer lab: what AlarmKit holds for this app right now (read-only; no AlarmKit types leak out).
    func alarmSnapshot() -> [SystemAlarmInfo]
    #endif
}

#if DEBUG
/// One alarm of the app as the Developer lab lists it.
struct SystemAlarmInfo: Equatable {
    /// The role the app knows it by: "backup", "warning", "pre-alarm" or "other".
    let role: String
    /// The last 4 characters of its id.
    let idSuffix: String
    /// "scheduled", "ringing", "countdown" or "paused".
    let state: String
}

extension SystemAlarm {
    func alarmSnapshot() -> [SystemAlarmInfo] { [] }
}
#endif

extension SystemAlarmConsent {
    /// The state as the Settings row shows it.
    var title: String {
        switch self {
        case .allowed: L("On")
        case .denied: L("Not allowed")
        case .notAsked: L("Not asked yet")
        case .unavailable: L("Needs iOS 26")
        }
    }
}

enum SystemAlarmPlan {
    /// The system alarm first rings this long after the wake time; our own alarm gets the first word.
    static let afterWake: TimeInterval = 30
    /// 13ah: how far ahead "at once" is set. It must clear `AlarmKitSystemAlarm.minimumLead` with room for the enqueued
    /// call (1s was refused on the owner's iPhone, `ok=0`, 2026-11-12).
    static let atOnce: TimeInterval = 2

    /// 13ah: at the alarm, when ours cannot be heard, the armed system alarm moves from wake + 30s to now (the only
    /// thing that lights and rings a locked iPhone). Returns the new time, or nil = leave it (audible, none armed, the
    /// safety alarm, or already due / about to ring).
    static func atOnceTarget(audible: Bool, armed: Date?, isSafety: Bool, now: Date) -> Date? {
        guard !audible, !isSafety, let armed, armed > now + atOnce else { return nil }
        return now + atOnce
    }
}

// MARK: - stand-ins (nothing here can ring)

/// iOS < 26, the simulator, tests and `-mute`: no system alarm at all.
@MainActor
final class NoSystemAlarm: SystemAlarm {
    var consent: SystemAlarmConsent { .unavailable }
    var isRinging: Bool { false }
    func requestConsent() async -> SystemAlarmConsent { .unavailable }
    func schedule(at date: Date, soundFile: String) async -> Bool { false }
    func cancel() {}
    func ringWarning(soundFile: String, seconds: Int) async -> Bool { false }
    func stopWarning() {}
    func stopRinging() {}
    func schedulePreAlarm(at date: Date) async -> Bool { false }
    func endPreAlarm() {}
    func cancelBackup() {}
}

/// Dev aid for screenshots in the simulator (`-systemAlarm allowed|denied|notAsked`): reports a consent and remembers a
/// scheduled date, nothing more. It never rings.
@MainActor
final class SimulatedSystemAlarm: SystemAlarm {
    private(set) var consent: SystemAlarmConsent
    private(set) var scheduledAt: Date?
    private(set) var preAlarmAt: Date?

    init(consent: SystemAlarmConsent) { self.consent = consent }

    var isRinging: Bool { false }

    /// `-systemAlarm allowed|denied|notAsked` → the consent to pretend.
    static func consent(from args: [String]) -> SystemAlarmConsent? {
        guard let i = args.firstIndex(of: "-systemAlarm"), args.indices.contains(i + 1) else { return nil }
        switch args[i + 1] {
        case "allowed": return .allowed
        case "denied": return .denied
        case "notAsked": return .notAsked
        default: return nil
        }
    }

    func requestConsent() async -> SystemAlarmConsent {
        if consent == .notAsked { consent = .allowed }           // "the owner said yes"
        return consent
    }

    func schedule(at date: Date, soundFile: String) async -> Bool {
        guard consent == .allowed else { return false }
        scheduledAt = date
        return true
    }

    func cancel() { scheduledAt = nil; preAlarmAt = nil }
    func ringWarning(soundFile: String, seconds: Int) async -> Bool { false }
    func stopWarning() {}
    func stopRinging() {}

    func schedulePreAlarm(at date: Date) async -> Bool {
        guard consent == .allowed else { return false }
        preAlarmAt = date
        return true
    }

    func endPreAlarm() { preAlarmAt = nil }
    func cancelBackup() { scheduledAt = nil }

    #if DEBUG
    func alarmSnapshot() -> [SystemAlarmInfo] {
        [scheduledAt.map { _ in SystemAlarmInfo(role: "backup", idSuffix: "SIM1", state: "scheduled") },
         preAlarmAt.map { _ in SystemAlarmInfo(role: "pre-alarm", idSuffix: "SIM2", state: "scheduled") }].compactMap { $0 }
    }
    #endif
}

// MARK: - which one the app runs with

@MainActor
enum SystemAlarms {
    /// True inside the unit-test host app.
    static var isRunningTests: Bool {
        let env = ProcessInfo.processInfo.environment
        return env["XCTestConfigurationFilePath"] != nil || env["XCTestBundlePath"] != nil
    }

    /// The system alarm for this launch. The real AlarmKit one exists only on a real device, outside tests and
    /// without `-mute`; the simulator never gets it (nothing may ring on the Mac), at most the silent stand-in.
    static func forLaunch(args: [String] = DevArgs.list,
                          underTest: Bool = SystemAlarms.isRunningTests) -> any SystemAlarm {
        #if targetEnvironment(simulator)
        if !underTest, let consent = SimulatedSystemAlarm.consent(from: args) { return SimulatedSystemAlarm(consent: consent) }
        return NoSystemAlarm()
        #else
        if underTest || args.contains("-mute") { return NoSystemAlarm() }
        return AlarmKitSystemAlarm()
        #endif
    }
}

// MARK: - what the app remembers between launches

/// The system alarm the app believes is set, kept in UserDefaults so a relaunched app can still look after it.
struct SystemAlarmMemory {
    let defaults: UserDefaults
    static let atKey = "systemAlarm.at"
    static let safetyKey = "systemAlarm.safety"
    static let preAtKey = "systemAlarm.preAt"

    /// W7: when the pre-alarm is set to fire (nil = none), so a relaunched app can still end it.
    var preAt: Date? {
        get { defaults.object(forKey: Self.preAtKey) as? Date }
        nonmutating set {
            if let newValue { defaults.set(newValue, forKey: Self.preAtKey) } else { defaults.removeObject(forKey: Self.preAtKey) }
        }
    }

    var at: Date? {
        get { defaults.object(forKey: Self.atKey) as? Date }
        nonmutating set {
            if let newValue { defaults.set(newValue, forKey: Self.atKey) } else { defaults.removeObject(forKey: Self.atKey) }
        }
    }

    /// The alarm is a safety alarm (an early confirmation), not a night's backup.
    var isSafety: Bool {
        get { defaults.bool(forKey: Self.safetyKey) }
        nonmutating set {
            if newValue { defaults.set(true, forKey: Self.safetyKey) } else { defaults.removeObject(forKey: Self.safetyKey) }
        }
    }
}

// MARK: - the real thing (AlarmKit, iOS 26+)

/// The second button of the alarm: opens SleepHole (the confirm panel is on its night screen).
struct OpenSleepHoleIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Open SleepHole"
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult { .result() }
}

/// SleepHole's alarms carry no data of their own.
@available(iOS 26.0, *)
struct SleepHoleAlarmMetadata: AlarmMetadata {}

/// The real AlarmKit alarm. Only ever created on a real device (see `SystemAlarms.forLaunch`).
@MainActor
final class AlarmKitSystemAlarm: SystemAlarm {
    private let defaults: UserDefaults
    private static let idKey = "systemAlarm.id"
    private static let warningIDKey = "systemAlarm.warningID"
    private static let preAlarmIDKey = "systemAlarm.preAlarmID"
    /// The pre-alarm's sound: 10 s of digital silence (`tools/audio/make_silence.py`).
    static let preAlarmSound = "prealarm_silent.caf"
    /// AlarmKit needs a date in the future: the warning is scheduled this far ahead.
    static let warningLead: TimeInterval = 1.5

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    /// The id of the alarm we scheduled last; kept so a relaunched app can still cancel it.
    private var storedID: UUID? {
        get { defaults.string(forKey: Self.idKey).flatMap(UUID.init(uuidString:)) }
        set {
            if let newValue { defaults.set(newValue.uuidString, forKey: Self.idKey) } else { defaults.removeObject(forKey: Self.idKey) }
        }
    }

    /// The id of the lock-screen warning alarm, kept under its own key (it is never THE alarm).
    private var warningID: UUID? {
        get { defaults.string(forKey: Self.warningIDKey).flatMap(UUID.init(uuidString:)) }
        set {
            if let newValue { defaults.set(newValue.uuidString, forKey: Self.warningIDKey) } else { defaults.removeObject(forKey: Self.warningIDKey) }
        }
    }

    /// The id of the W7 pre-alarm, under its own key (it is never THE alarm and never the warning).
    private var preAlarmID: UUID? {
        get { defaults.string(forKey: Self.preAlarmIDKey).flatMap(UUID.init(uuidString:)) }
        set {
            if let newValue { defaults.set(newValue.uuidString, forKey: Self.preAlarmIDKey) } else { defaults.removeObject(forKey: Self.preAlarmIDKey) }
        }
    }

    var consent: SystemAlarmConsent {
        guard #available(iOS 26.0, *) else { return .unavailable }
        switch AlarmManager.shared.authorizationState {
        case .notDetermined: return .notAsked
        case .denied: return .denied
        case .authorized: return .allowed
        @unknown default: return .denied
        }
    }

    var isRinging: Bool {
        guard #available(iOS 26.0, *), let id = storedID else { return false }
        return ((try? AlarmManager.shared.alarms) ?? []).contains { $0.id == id && $0.state == .alerting }
    }

    func requestConsent() async -> SystemAlarmConsent {
        guard #available(iOS 26.0, *) else { return .unavailable }
        if AlarmManager.shared.authorizationState == .notDetermined {
            _ = try? await AlarmManager.shared.requestAuthorization()
        }
        return consent
    }

    /// AlarmKit needs a date in the future, so `schedule` refuses a date that is not more than this far ahead.
    static let minimumLead: TimeInterval = 1

    @discardableResult
    func schedule(at date: Date, soundFile: String) async -> Bool {
        guard #available(iOS 26.0, *), consent == .allowed, date.timeIntervalSinceNow > Self.minimumLead else { return false }
        let id = UUID()
        do {
            try await Self.submit(id: id, at: date, soundFile: soundFile)
        } catch {
            return false                                    // an earlier alarm, if any, stays
        }
        let previous = storedID
        storedID = id
        if let previous, previous != id { Self.end(id: previous) }   // the new one is set first: never a gap without an alarm
        return true
    }

    func cancel() {
        guard #available(iOS 26.0, *) else { return }
        let alarms = (try? AlarmManager.shared.alarms) ?? []
        for alarm in alarms { Self.end(alarm) }
        if let id = storedID, !alarms.contains(where: { $0.id == id }) { Self.end(id: id) }   // fired and gone, or not listed
        if let id = preAlarmID, !alarms.contains(where: { $0.id == id }) { Self.end(id: id) }
        storedID = nil
        warningID = nil
        preAlarmID = nil
    }

    /// THE alarm and the lock-screen warning only: the pre-alarm (and anything else of the app) is left alone.
    func cancelBackup() {
        guard #available(iOS 26.0, *) else { return }
        if let id = storedID { Self.end(id: id) }
        if let id = warningID { Self.end(id: id) }
        storedID = nil
        warningID = nil
    }

    @discardableResult
    func schedulePreAlarm(at date: Date) async -> Bool {
        guard #available(iOS 26.0, *), consent == .allowed, date.timeIntervalSinceNow > Self.minimumLead else { return false }
        let id = UUID()
        do {
            try await Self.submitPreAlarm(id: id, at: date, soundFile: Self.preAlarmSound)
        } catch {
            return false                                    // an earlier pre-alarm, if any, stays
        }
        let previous = preAlarmID
        preAlarmID = id
        if let previous, previous != id { Self.end(id: previous) }
        return true
    }

    func endPreAlarm() {
        guard #available(iOS 26.0, *), let id = preAlarmID else { return }
        Self.end(id: id)
        preAlarmID = nil
    }

    #if DEBUG
    func alarmSnapshot() -> [SystemAlarmInfo] {
        guard #available(iOS 26.0, *) else { return [] }
        return ((try? AlarmManager.shared.alarms) ?? []).map { alarm in
            let role = alarm.id == storedID ? "backup" : alarm.id == warningID ? "warning" : alarm.id == preAlarmID ? "pre-alarm" : "other"
            let state: String = switch alarm.state {
            case .scheduled: "scheduled"
            case .alerting: "ringing"
            case .countdown: "countdown"
            case .paused: "paused"
            @unknown default: "unknown"
            }
            return SystemAlarmInfo(role: role, idSuffix: String(alarm.id.uuidString.suffix(4)), state: state)
        }
    }
    #endif

    func ringWarning(soundFile: String, seconds: Int) async -> Bool {
        guard #available(iOS 26.0, *), consent == .allowed else { return false }
        if let previous = warningID { Self.end(id: previous) }
        let id = UUID()
        do {
            try await Self.submitWarning(id: id, at: Date().addingTimeInterval(Self.warningLead), soundFile: soundFile,
                                           seconds: seconds)
        } catch {
            warningID = nil
            return false
        }
        warningID = id
        return true
    }

    func stopWarning() {
        guard #available(iOS 26.0, *), let id = warningID else { return }
        Self.end(id: id)
        warningID = nil
    }

    func stopRinging() {
        guard #available(iOS 26.0, *) else { return }
        for alarm in (try? AlarmManager.shared.alarms) ?? [] where alarm.state == .alerting {
            try? AlarmManager.shared.stop(id: alarm.id)
        }
    }

    // MARK: AlarmKit calls

    /// The one call that sets an alarm. The configuration is built here, on the same side of the isolation line as
    /// the AlarmKit call (it is not Sendable).
    @available(iOS 26.0, *)
    private nonisolated static func submit(id: UUID, at date: Date, soundFile: String) async throws {
        let attributes = AlarmAttributes<SleepHoleAlarmMetadata>(
            presentation: AlarmPresentation(alert: alert()), tintColor: .indigo)
        let configuration = AlarmManager.AlarmConfiguration<SleepHoleAlarmMetadata>.alarm(
            schedule: .fixed(date), attributes: attributes, secondaryIntent: OpenSleepHoleIntent(),
            sound: .named(soundFile))
        _ = try await AlarmManager.shared.schedule(id: id, configuration: configuration)
    }

    /// W7: the silent pre-alarm: the same Stop button and "Open SleepHole" as the alarm, a silent sound.
    @available(iOS 26.0, *)
    private nonisolated static func submitPreAlarm(id: UUID, at date: Date, soundFile: String) async throws {
        let attributes = AlarmAttributes<SleepHoleAlarmMetadata>(
            presentation: AlarmPresentation(alert: preAlarmAlert()), tintColor: .indigo)
        let configuration = AlarmManager.AlarmConfiguration<SleepHoleAlarmMetadata>.alarm(
            schedule: .fixed(date), attributes: attributes, secondaryIntent: OpenSleepHoleIntent(),
            sound: .named(soundFile))
        _ = try await AlarmManager.shared.schedule(id: id, configuration: configuration)
    }

    /// The lock-screen warning: `.fixed` a moment from now, only the system's stop control (no "Open SleepHole": opening
    /// the app from the lock screen needs Face ID / the passcode, the wrong advice here), no secondary intent.
    @available(iOS 26.0, *)
    private nonisolated static func submitWarning(id: UUID, at date: Date, soundFile: String, seconds: Int) async throws {
        let attributes = AlarmAttributes<SleepHoleAlarmMetadata>(
            presentation: AlarmPresentation(alert: warningAlert(seconds: seconds)), tintColor: .orange)
        let configuration = AlarmManager.AlarmConfiguration<SleepHoleAlarmMetadata>.alarm(
            schedule: .fixed(date), attributes: attributes, sound: .named(soundFile))
        _ = try await AlarmManager.shared.schedule(id: id, configuration: configuration)
    }

    @available(iOS 26.0, *)
    private nonisolated static func warningAlert(seconds: Int) -> AlarmPresentation.Alert {
        let title = LocalizedStringResource("Your phone is off duty – switch the screen off within \(seconds) seconds")
        if #available(iOS 26.1, *) { return AlarmPresentation.Alert(title: title) }
        let stop = AlarmButton(text: LocalizedStringResource("Stop"), textColor: .white, systemImageName: "stop.circle")
        return AlarmPresentation.Alert(title: title, stopButton: stop)
    }

    /// "Good morning ☀️" with the Stop button (the system's own on iOS 26.1+) and "Open SleepHole".
    @available(iOS 26.0, *)
    private nonisolated static func alert() -> AlarmPresentation.Alert {
        let title = LocalizedStringResource("Good morning ☀️")
        let open = AlarmButton(text: LocalizedStringResource("Open SleepHole"), textColor: .white,
                               systemImageName: "moon.zzz.fill")
        if #available(iOS 26.1, *) {
            return AlarmPresentation.Alert(title: title, secondaryButton: open, secondaryButtonBehavior: .custom)
        }
        let stop = AlarmButton(text: LocalizedStringResource("Stop"), textColor: .white, systemImageName: "stop.circle")
        return AlarmPresentation.Alert(title: title, stopButton: stop, secondaryButton: open, secondaryButtonBehavior: .custom)
    }

    /// "Your alarm rings in a moment ☀️" with the Stop button (the system's own on iOS 26.1+) and "Open SleepHole".
    @available(iOS 26.0, *)
    private nonisolated static func preAlarmAlert() -> AlarmPresentation.Alert {
        let title = LocalizedStringResource("Your alarm rings in a moment ☀️")
        let open = AlarmButton(text: LocalizedStringResource("Open SleepHole"), textColor: .white,
                               systemImageName: "moon.zzz.fill")
        if #available(iOS 26.1, *) {
            return AlarmPresentation.Alert(title: title, secondaryButton: open, secondaryButtonBehavior: .custom)
        }
        let stop = AlarmButton(text: LocalizedStringResource("Stop"), textColor: .white, systemImageName: "stop.circle")
        return AlarmPresentation.Alert(title: title, stopButton: stop, secondaryButton: open, secondaryButtonBehavior: .custom)
    }

    /// A ringing alarm is stopped, a waiting one cancelled.
    @available(iOS 26.0, *)
    private static func end(_ alarm: Alarm) {
        if alarm.state == .alerting { try? AlarmManager.shared.stop(id: alarm.id) } else { try? AlarmManager.shared.cancel(id: alarm.id) }
    }

    @available(iOS 26.0, *)
    private static func end(id: UUID) {
        try? AlarmManager.shared.stop(id: id)
        try? AlarmManager.shared.cancel(id: id)
    }
}

// MARK: - keeping the app alive (B28)

/// A background task for the time the lock-screen warning alarm rings: the alarm takes our audio session away and iOS
/// would suspend the app, so the warning's deadline could never run. A seam so tests can count begin / end.
@MainActor
protocol KeepAlive: AnyObject {
    /// Starts the task; `onExpire` runs when iOS takes the time away (the owner of the token must then call `end`).
    func begin(name: String, onExpire: @escaping @MainActor () -> Void) -> Int
    func end(_ token: Int)
}

/// The default (tests, previews): keeps nothing alive.
@MainActor
final class NoKeepAlive: KeepAlive {
    func begin(name: String, onExpire: @escaping @MainActor () -> Void) -> Int { 0 }
    func end(_ token: Int) {}
}

/// The real thing: a UIKit background task.
@MainActor
final class UIKitKeepAlive: KeepAlive {
    func begin(name: String, onExpire: @escaping @MainActor () -> Void) -> Int {
        // iOS requires `endBackgroundTask` before the expiration handler returns, so the expiry runs in place (the
        // handler is called on the main thread) – a `Task` would let the handler return first and iOS may kill the app
        UIApplication.shared.beginBackgroundTask(withName: name) { MainActor.assumeIsolated { onExpire() } }.rawValue
    }

    func end(_ token: Int) {
        UIApplication.shared.endBackgroundTask(UIBackgroundTaskIdentifier(rawValue: token))
    }
}
