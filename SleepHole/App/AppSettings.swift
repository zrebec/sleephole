import Foundation
import UIKit
import SleepCore

/// The owner's city for the real sky (Settings → Sky): verified through Apple Maps, stored with its coordinates.
struct SkyCity: Codable, Equatable {
    var name: String
    var latitude: Double
    var longitude: Double

    var place: GeoPoint { GeoPoint(latitude: latitude, longitude: longitude) }
}

/// Everything the owner can set. Persisted as JSON in UserDefaults.
struct AppSettings: Codable, Equatable {
    var schedule = Schedule()
    var ambience: AudioKeeper.Ambience = .brownNoise
    var volume: Float = 0.15
    /// Sleep timer for the night sound: nil = all night.
    var ambienceMinutes: Int?
    /// Set when the owner stopped the sleep sound during a night or nap (bug B19): the next night / nap then starts
    /// silent, the chosen sound and duration stay. nil = on. Optional so settings saved by older builds still load.
    var ambienceOff: Bool?
    /// Settings switch "Play when the night starts" (on = `ambienceOff` is nil).
    var playsAtStart: Bool {
        get { ambienceOff != true }
        set { ambienceOff = newValue ? nil : true }
    }
    /// Strict mode (owner 2026-10-09): using the phone on the lock screen at night rings a loud warning and can bring
    /// the building down. nil = off (gentle). Optional so settings saved by older builds still load. The mode is
    /// copied into every night / nap when it starts (`NightRecord.strictLockScreen`).
    var strictModeOn: Bool?
    var strictMode: Bool {
        get { strictModeOn == true }
        set { strictModeOn = newValue ? true : nil }
    }
    /// Read sleep from Apple Health (phase HEALTH). nil = off. Optional so settings saved by older builds still load.
    /// Per device, but its POSITION travels in the sync file as a preference (it is not health data): a merge keeps the
    /// local value, only a new install (no nights of its own) takes it over, once, at its first contact with the sync
    /// place (`SyncEngine`).
    /// Toggling it is no change that gets a stamp.
    var healthOn: Bool?
    var usesHealth: Bool {
        get { healthOn == true }
        set { healthOn = newValue ? true : nil }
    }
    /// Build 15 (the Christmas update): set when the user switched "Snow in the town" off. nil = on (the default; snow lies from
    /// 1 December to 31 January). An ordinary setting – it travels in the backup and the sync. Optional so settings saved by
    /// older builds still load with the snow on.
    var snowOff: Bool?
    var snowInTown: Bool {
        get { snowOff != true }
        set { snowOff = newValue ? nil : true }
    }
    /// Phase SYNC: set when the user switched syncing with their other devices off ON THIS DEVICE. nil = on (the
    /// default). Per device, like `healthOn`: a merge keeps the local value, toggling it is no change that gets a
    /// stamp – but unlike `healthOn` it is never put into a sync file. Optional so settings saved by older builds still load.
    var syncOff: Bool?
    var usesSync: Bool {
        get { syncOff != true }
        set { syncOff = newValue ? nil : true }
    }
    /// Build 10 (B36, owner 2026-10-19): set when the user switched the MORNING system alarm (the backup of a night /
    /// nap and the safety alarm after an early confirmation) off ON THIS DEVICE. nil = on (the default). The Strict-mode
    /// lock-screen warning is not affected. Per device, like `syncOff`: a merge keeps the local value, toggling it is no
    /// change that gets a stamp and it is never put into a sync file. Optional so older settings still load as on.
    var systemAlarmOff: Bool?
    var usesSystemAlarm: Bool {
        get { systemAlarmOff != true }
        set { systemAlarmOff = newValue ? nil : true }
    }
    /// Build 14b2 (W7, owner 2026-11-26): set when the user switched "Apple Watch buzz before the alarm" ON ON THIS DEVICE.
    /// nil = off (the default: not everybody has a Watch). Per device, like `systemAlarmOff`: a merge keeps the local value,
    /// toggling it is no change that gets a stamp and it is never put into a sync file. Optional so older settings load as off.
    var watchBuzzOn: Bool?
    var usesWatchBuzz: Bool {
        get { watchBuzzOn == true }
        set { watchBuzzOn = newValue ? true : nil }
    }
    /// Setup time of a normal start in minutes (build 9, owner 2026-10-15): 5 / 10 / 15, nil = 5. Copied into every
    /// night when it starts (`NightRecord.setupGrace`), so a change never touches a running or past night. Optional
    /// so settings saved by older builds (and old backups) load as 5.
    var setupMinutesRaw: Int?
    static let setupMinuteOptions = [5, 10, 15]
    var setupMinutes: Int {
        get { Self.setupMinuteOptions.contains(setupMinutesRaw ?? 5) ? (setupMinutesRaw ?? 5) : 5 }
        set { setupMinutesRaw = newValue }
    }
    var setupGrace: TimeInterval { Double(setupMinutes) * 60 }
    /// Afternoon rest. Optional in the JSON so settings saved by older builds still load.
    var napPlan: NapPlan?
    var nap: NapPlan {
        get { napPlan ?? .default }
        set { napPlan = newValue }
    }
    static let ambienceTimerOptions: [Int?] = [1, 5, 15, 30, 45, 60, nil]
    var ambienceSeconds: TimeInterval? { ambienceMinutes.map { Double($0) * 60 } }

    static func timerTitle(_ minutes: Int?) -> String {
        minutes.map { $0 == 1 ? L("1 min (test)") : L("\($0) min") } ?? L("All night")
    }
    var alarmSound: AlarmSound = .gentle
    /// 13v (owner 2026-11-07): the in-app alarm's start level, in percent of the phone's media volume (10…100, steps of
    /// 10). nil = 30, today's start. Optional so settings saved by older builds (and old backups / sync files) load.
    /// Values off the grid read as the nearest allowed one.
    var alarmStartPercentRaw: Int?
    /// 13v: the level the alarm rises to, in percent (10…100, steps of 10). nil = 100. Never below the start.
    var alarmEndPercentRaw: Int?
    /// 13v: seconds the rise takes; nil = "by the melody" (`AlarmSound.rampSeconds`). Only `AlarmVolume.riseOptions`
    /// are valid, anything else reads as nil. Optional so older settings still load.
    var alarmRiseSecondsRaw: Int?

    var alarmEndPercent: Int {
        get { alarmEndPercentRaw.map(AlarmVolume.snapPercent) ?? AlarmVolume.defaultEndPercent }
        set {
            alarmEndPercentRaw = AlarmVolume.snapPercent(newValue)
            if alarmStartPercent > alarmEndPercent { alarmStartPercentRaw = alarmEndPercent }
        }
    }
    /// Never above `alarmEndPercent`.
    var alarmStartPercent: Int {
        get { min(alarmEndPercent, alarmStartPercentRaw.map(AlarmVolume.snapPercent) ?? AlarmVolume.defaultStartPercent) }
        set {
            let snapped = AlarmVolume.snapPercent(newValue)
            alarmStartPercentRaw = snapped
            if snapped > alarmEndPercent { alarmEndPercentRaw = snapped }
        }
    }
    /// nil = by the melody.
    var alarmRiseSeconds: Int? {
        get { alarmRiseSecondsRaw.flatMap { AlarmVolume.riseOptions.contains($0) ? $0 : nil } }
        set { alarmRiseSecondsRaw = newValue }
    }
    /// The seconds the rise really takes: the chosen ones, else the melody's own.
    var effectiveRiseSeconds: Double { alarmRiseSeconds.map(Double.init) ?? alarmSound.rampSeconds }
    var alarmStartLevel: Double { Double(alarmStartPercent) / 100 }
    var alarmEndLevel: Double { Double(alarmEndPercent) / 100 }
    /// Appearance + sounds (owner 2026-10-02). Optional in the JSON so settings saved by older builds still load.
    var themeRaw: AppTheme?
    var theme: AppTheme {
        get { themeRaw ?? .system }
        set { themeRaw = newValue }
    }
    /// The city of the real sun and moon on Today (plan SKY). nil = no city: the sky follows the sleep schedule.
    /// Optional in the JSON (and in backups) so settings saved by older builds still load.
    var city: SkyCity?
    var soundEffectsOff: Bool?
    var soundEffects: Bool {
        get { soundEffectsOff != true }
        set { soundEffectsOff = newValue ? nil : true }
    }
    var voiceOff: Bool?
    var voice: Bool {
        get { voiceOff != true }
        set { voiceOff = newValue ? nil : true }
    }
    /// New bedtime / wake that wait for a night (change week, evening rule – `SchedulePolicy.startsFrom`): the
    /// times in `schedule` stay in effect until that night comes. nil = none. Optional so older settings still load.
    var pendingSchedule: PendingSchedule?
    /// Typed on the alarm screen as an alternative to shaking (D15).
    var wakeCode: String = AppSettings.randomCode()
    /// When the USER last changed any setting on some device (phase SYNC): the newest settings win a merge. Set by
    /// `AppModel.settings`'s `didSet`, never by a launch argument or a merge. Optional so older settings still load.
    var changedAt: Date?

    enum AlarmSound: String, Codable, CaseIterable, Identifiable {
        case gentle = "alarm_gentle"          // default
        case birds = "alarm_birds"            // CC0 recordings (Freesound) + Bach, owner 2026-09-30
        case bowl = "alarm_bowl"
        case musicBox = "alarm_musicbox"
        case kalimba = "alarm_kalimba"
        case bach = "alarm_bach"
        case morning = "alarm_morning"
        case ode = "alarm_ode"
        case chimes = "alarm_chimes"
        case retro = "alarm_retro"
        case bugle = "alarm_bugle"
        case digital = "alarm_digital"
        case alert = "alarm_alert"

        var id: String { rawValue }
        var fileName: String { rawValue + ".caf" }

        var title: String {
            switch self {
            case .gentle: L("Gentle")
            case .birds: L("Dawn chorus")
            case .bowl: L("Singing bowl")
            case .musicBox: L("Music box")
            case .kalimba: L("Kalimba")
            case .bach: L("Prelude")
            case .morning: L("Morning Mood")
            case .ode: L("Ode to Joy")
            case .chimes: L("Chimes")
            case .retro: L("Retro")
            case .bugle: L("Reveille")
            case .digital: L("Digital")
            case .alert: L("Alarm!")
            }
        }

        var detail: String {
            switch self {
            case .gentle: L("Pizzicato, slowly getting louder.")
            case .birds: L("Birds singing at dawn, slowly getting louder.")
            case .bowl: L("A Tibetan singing bowl, the strikes come closer together.")
            case .musicBox: L("An old Symphonion music box – “Klosterglocken”.")
            case .kalimba: L("A gentle kalimba melody.")
            case .bach: L("Bach – Prelude in C major, harp.")
            case .morning: L("Grieg – Peer Gynt, flute.")
            case .ode: L("Beethoven – music box.")
            case .chimes: L("Rising bells.")
            case .retro: L("Retro tune, slowly getting louder.")
            case .bugle: L("Trumpet, quickly getting louder.")
            case .digital: L("Beep-beep-beep, full volume at once.")
            case .alert: L("Aggressive beeping, full volume at once.")
            }
        }

        /// Seconds to ramp from quiet to full volume; 0 = full blast immediately.
        var rampSeconds: Double {
            switch self {
            case .gentle, .retro, .birds: 60
            case .bowl, .musicBox, .kalimba, .bach: 45
            case .morning, .ode: 45
            case .chimes: 30
            case .bugle: 10
            case .digital, .alert: 0
            }
        }
    }

    static func randomCode() -> String { String(format: "%04d", Int.random(in: 0...9999)) }

    private static let key = "settings.v1"

    static func load() -> AppSettings {
        guard let data = UserDefaults.standard.data(forKey: key),
              let s = try? JSONDecoder().decode(AppSettings.self, from: data) else { return AppSettings() }
        return s
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) }
    }
}

/// Light / dark / follow the iPhone. Applied to every window (`overrideUserInterfaceStyle`) – SwiftUI's
/// `preferredColorScheme(nil)` does not reliably go back to the system appearance.
enum AppTheme: String, Codable, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: L("System")
        case .light: L("Light")
        case .dark: L("Dark")
        }
    }

    var style: UIUserInterfaceStyle {
        switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
    }

    @MainActor
    func apply() {
        for scene in UIApplication.shared.connectedScenes {
            guard let windows = (scene as? UIWindowScene)?.windows else { continue }
            for window in windows where window.overrideUserInterfaceStyle != style {
                UIView.transition(with: window, duration: 0.35, options: .transitionCrossDissolve) {
                    window.overrideUserInterfaceStyle = self.style
                }
            }
        }
    }
}
