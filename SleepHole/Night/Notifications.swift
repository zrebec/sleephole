import Foundation
import SleepCore
import UserNotifications

/// All local notifications (plan §6.4).
enum Notifications {
    private static var center: UNUserNotificationCenter { .current() }

    static func requestAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    // MARK: - the Time Sensitive switch

    /// True only when notifications are allowed but iOS's "Time Sensitive Notifications" switch for the app is off.
    /// Denied / not asked is covered by the Notifications row, so no second warning is stacked on it.
    static func timeSensitiveOff(authorization: UNAuthorizationStatus, setting: UNNotificationSetting) -> Bool {
        switch authorization {
        case .authorized, .provisional, .ephemeral: return setting == .disabled
        default: return false
        }
    }

    /// Asks the system for the app's own switch (each Focus has another one that no app can read).
    static func readTimeSensitiveOff() async -> Bool {
        let s = await center.notificationSettings()
        return timeSensitiveOff(authorization: s.authorizationStatus, setting: s.timeSensitiveSetting)
    }

    /// The check for this launch: under test it never touches the system; in the simulator `-timeSensitive off|on`
    /// pretends the answer (dev aid for screenshots); otherwise the real reader.
    @MainActor
    static func timeSensitiveCheckForLaunch(args: [String] = DevArgs.list,
                                            underTest: Bool = SystemAlarms.isRunningTests) -> @MainActor () async -> Bool {
        if underTest { return { false } }
        #if targetEnvironment(simulator)
        if let i = args.firstIndex(of: "-timeSensitive"), args.indices.contains(i + 1) {
            let answer = args[i + 1] == "off"
            return { answer }
        }
        #endif
        return { await readTimeSensitiveOff() }
    }

    /// Daily reminders before bedtime (time sensitive: owner 2026-10-04 – they should reach him in a Focus too).
    /// With `quietUntil` (tonight's bedtime, a night started early) each reminder becomes six weekly ones – every
    /// weekday except tonight's – so the running night is not interrupted and the others keep repeating on their own.
    static func scheduleReminders(_ schedule: Schedule, quietUntil: Date? = nil, lockEndsOn: NightKey? = nil,
                                  calendar: Calendar = .current) {
        center.removePendingNotificationRequests(withIdentifiers: (0..<10).flatMap(reminderIds))
        for (i, offset) in schedule.reminderOffsets.enumerated() where offset > 0 {
            let content = reminderContent(i, bedtime: schedule.bedtime, offset: offset)
            for plan in reminderTriggers(schedule: schedule, offset: offset, quietUntil: quietUntil, calendar: calendar) {
                let trigger = UNCalendarNotificationTrigger(dateMatching: plan.components, repeats: true)
                center.add(UNNotificationRequest(identifier: reminderId(i) + plan.suffix, content: content, trigger: trigger))
            }
        }
        scheduleLockEnded(on: lockEndsOn, wake: schedule.wake)
    }

    /// Pure: the repeating triggers of one reminder. Without `quietUntil` one daily trigger (hour + minute, suffix "");
    /// with it six weekly ones (suffix "-w<weekday>") for every weekday except the one of tonight's reminder moment
    /// (`quietUntil` − offset, so a bedtime shortly after midnight skips the evening before it).
    static func reminderTriggers(schedule: Schedule, offset: Int, quietUntil: Date?,
                                 calendar: Calendar) -> [(suffix: String, components: DateComponents)] {
        let total = (schedule.bedtime.hour * 60 + schedule.bedtime.minute - offset + 24 * 60) % (24 * 60)
        let hour = total / 60, minute = total % 60
        guard let quietUntil else { return [("", DateComponents(hour: hour, minute: minute))] }
        let skipped = calendar.component(.weekday, from: quietUntil.addingTimeInterval(-Double(offset) * 60))
        return (1...7).filter { $0 != skipped }.map {
            ("-w\($0)", DateComponents(hour: hour, minute: minute, weekday: $0))
        }
    }

    static let reminderPrefix = "reminder-"
    static func reminderId(_ index: Int) -> String { reminderPrefix + String(index) }
    /// Every identifier a reminder can have: the daily one and its seven weekday variants.
    static func reminderIds(_ index: Int) -> [String] {
        [reminderId(index)] + (1...7).map { reminderId(index) + "-w\($0)" }
    }

    static func reminderContent(_ index: Int, bedtime: TimeOfDay, offset: Int) -> UNMutableNotificationContent {
        content(title: L("Bedtime at \(Fmt.time(bedtime))"), body: L("Bedtime in \(offset) minutes. Time to get ready 🌙"),
                sound: .default, urgent: isTimeSensitive(reminderId(index)))
    }

    /// One notification on the day the schedule lock ends (owner 2026-10-15: you can open a change week again), an hour
    /// after wake-up like the old monthly one. nil / a day in the past removes it.
    static func scheduleLockEnded(on day: NightKey?, wake: TimeOfDay, now: Date = Date()) {
        center.removePendingNotificationRequests(withIdentifiers: [monthlyCheckId])
        guard let day else { return }
        let total = (wake.hour * 60 + wake.minute + 60) % (24 * 60)      // the same time of day as the old monthly one
        let c = DateComponents(year: day.year, month: day.month, day: day.day, hour: total / 60, minute: total % 60)
        guard let fire = Calendar.current.date(from: c), fire > now else { return }
        center.add(UNNotificationRequest(identifier: monthlyCheckId, content: monthlyCheckContent(),
                                         trigger: UNCalendarNotificationTrigger(dateMatching: c, repeats: false)))
    }

    static let monthlyCheckId = "schedule-month"

    static func monthlyCheckContent() -> UNMutableNotificationContent {
        content(title: L("You can open a change week again 🌙"), body: L("Does your bedtime still fit?"),
                sound: .default, urgent: isTimeSensitive(monthlyCheckId))
    }

    /// Scheduled when a night starts: end-of-setup warning + backup alarm (only matters if the app dies). The five
    /// backup notifications are ALWAYS scheduled – also next to the system alarm (AlarmKit, phase F6b), which must
    /// not be the only thing between the owner and a missed morning until it has proven itself on the phone.
    static func scheduleNight(wake: Date, alarmFile: String) {
        // The "15s of setup left" reminder is NOT scheduled here any more (owner 2026-10-15): it is pending only
        // while the user is in another app during the setup – see `setupReminder(at:)` and `SetupReminder`.
        // One notification sounds for at most 30 s and only once – if the app died at night that was the whole
        // alarm. A chain keeps ringing for ~2.5 min (audit 2026-10-03, B3). The app cancels them all as soon as
        // its own alarm really rings.
        for (i, offset) in backupAlarmOffsets.enumerated() {
            schedule(backupAlarmIds[i], at: wake + offset, title: L("Good morning ☀️"),
                     body: L("Open SleepHole and confirm you're up."),
                     sound: UNNotificationSound(named: UNNotificationSoundName(alarmFile)))
        }
    }

    /// owner 2026-09-30: warn 15 s before the setup time runs out – but only a user who is in another app (2026-10-15).
    static func setupReminder(at fire: Date) {
        schedule("grace-end", at: fire, title: L("⏳ 15s of setup left"),
                 body: L("Come back to SleepHole and switch the screen off 🌙"), sound: .default)
    }
    static func cancelSetupReminder() { cancel(["grace-end"]) }

    static let backupAlarmOffsets: [TimeInterval] = [30, 60, 90, 120, 150]
    static let backupAlarmIds = ["alarm-backup"] + (2...backupAlarmOffsets.count).map { "alarm-backup-\($0)" }

    /// Leaving the app during a pause (D17) is free until `end`: remind a minute before and when it is over.
    static func pauseEnding(at end: Date) {
        if end.timeIntervalSinceNow > 75 {
            schedule("pause-soon", at: end - 60, title: L("⏳ The pause ends in a minute"),
                     body: L("Come back to SleepHole and switch the screen off 🌙"), sound: .default)
        }
        schedule("pause-over", at: end, title: L("⚠️ The pause is over – come back!"),
                 body: L("Come back to SleepHole so the building goes on 🏗️"), sound: .default)
    }

    static func cancelPauseNotices() { cancel(["pause-soon", "pause-over"]) }

    /// The expiry warnings' text; the date always carries its year.
    static func expiryBody(_ expiry: Date) -> String {
        L("SleepHole's signature ends on \(Fmt.dateTimeWithYear(expiry)). Connect your iPhone to the Mac and install SleepHole again – your town, nights and coins stay.")
    }

    /// The app stops launching when its provisioning profile runs out (`AppExpiry`).
    /// Warn a day and three hours before (audit 2026-10-03, B2).
    static func scheduleExpiry(_ expiry: Date?) {
        center.removePendingNotificationRequests(withIdentifiers: ["expiry-1", "expiry-2"])
        guard let expiry else { return }
        let body = expiryBody(expiry)
        for (id, lead, title) in [("expiry-1", 24.0, L("SleepHole stops working tomorrow")),
                                  ("expiry-2", 3.0, L("SleepHole stops working in 3 hours"))] {
            let at = expiry - lead * 3600
            guard at > Date() else { continue }
            schedule(id, at: at, title: title, body: body, sound: .default)
        }
    }

    /// Sent the moment leaving the app is detected; the owner then has `tolerance` seconds (D15).
    /// Exactly ONE notification per trip (owner 2026-10-09: "each one must have its meaning"). Apps cannot vibrate in
    /// the background – the notification's sound is what vibrates the phone. `.default`, not `.defaultCritical`:
    /// critical sounds need an Apple entitlement and stay silent without it (owner 2026-09-30).
    /// `at` (13ae, B56): a trip begun inside the setup gets the same warning scheduled for the moment the setup ends + the
    /// notice delay; the default is "now" (a trip detected after the setup).
    static func nudge(tolerance: TimeInterval, at date: Date = Date() + 0.2) {
        schedule("nudge", at: date, title: L("⚠️ Heads up! SleepHole must stay open"),
                 body: L("Come back within \(Int(tolerance)) seconds so tonight's building goes on 🏗️"), sound: .default)
    }

    /// The lock-screen variant of `nudge` (same identifier): "come back" would be wrong advice there – unlocking
    /// needs Face ID or the passcode – the fast, correct reaction is to switch the screen off. One notification only.
    static func lockScreenNudge(tolerance: TimeInterval, at date: Date = Date() + 0.2) {
        schedule("nudge", at: date, title: L("💤 Your phone is off duty now"),
                 body: L("Switch the screen off within \(Int(tolerance)) seconds so tonight's building goes on 🏗️"), sound: .default)
    }

    /// Gentle mode (owner 2026-10-09, "care instead of enforcement"): the one calm reminder for using the phone on the
    /// lock screen. No seconds, no building at stake – the building stays.
    static func lockScreenReminder(at date: Date = Date() + 0.2) {
        schedule(lockReminderId, at: date, title: L("💤 Your phone is off duty now"),
                 body: L("Switch the screen off and the calm night goes on."), sound: .default)
    }

    static let lockReminderId = "lock-reminder"

    /// Every warning schedules exactly these identifiers (pure, so it can be tested without the notification centre).
    static let warningIDs = ["nudge"]
    static let closedWarningIDs = ["closed"]

    /// Sent the moment iOS says SleepHole is being closed during a night or nap (R4, owner 2026-10-04: swiping the app
    /// away counts as leaving it): the owner has `tolerance` seconds to open it again. One notification. Scheduled in
    /// the last moments of the process – the notification centre keeps it, so it still arrives. A restart of the phone
    /// sends the same notice; the relaunch cancels these and recognises the restart by the boot time.
    static func closed(tolerance: TimeInterval, at date: Date = Date() + 0.2) {
        schedule("closed", at: date, title: L("⚠️ Heads up! SleepHole was closed"),
                 body: L("Open it within \(Int(tolerance)) seconds so tonight's building goes on 🏗️"), sound: .default)
    }

    /// "The building collapsed" (owner 2026-10-09: ALWAYS a notice). Scheduled IN ADVANCE when a trip starts, for the moment
    /// it would exceed its allowance – at that moment the app may be suspended or swiped away. Cancelled (pending only,
    /// a delivered notice stays) when the trip ends in time or is excused.
    static func collapsed(isNap: Bool, at date: Date) {
        let title = isNap ? L("😕 Your nap was interrupted") : L("😢 Tonight's building came down")
        let body = isNap ? L("It's all right – try again tomorrow 🌙")
                         : L("Nothing terrible happened. Everything can be repaired – we'll try again tomorrow.")
        schedule(collapsedId, at: max(date, Date() + 0.2), title: title, body: body, sound: .default)
    }

    static let collapsedId = "collapsed"

    /// When the collapse notice of a trip starting at `date` should fire, or nil when no trip can collapse the night
    /// then: inside the setup time, inside a pause, at / after the wake time, after a collapse, or when the trip's
    /// allowance reaches the wake time (away time is clipped there). With the budget used up the allowance is 0 → `date`.
    static func collapseNoticeTime(log: NightLog, rules: SleepRules, at date: Date, alreadyCollapsed: Bool,
                                   lockScreen: Bool = false) -> Date? {
        let countsUntil = rules.countingEnd(wake: log.window.wake)         // the wake time, or the pre-alarm's fire time (W7)
        guard !alreadyCollapsed, let start = log.startedAt,
              date >= log.window.setupEnds(start: start, rules: rules), date < countsUntil,
              PausePolicy.activeUntil(log, rules: rules, at: date) == nil else { return nil }
        let fire = date + NightEvaluator.allowance(log, rules: rules, at: date, lockScreen: lockScreen)
        return fire < countsUntil ? fire : nil
    }

    /// At the alarm: a time-sensitive notification lights up the lock screen (apps cannot switch the screen on
    /// themselves). 13ag: silent while our own alarm sound can be heard (it comes from the app); with `sound` (the
    /// alarm sound, ringer volume, taps the Watch) when the media volume is too low for ours to be heard.
    static func alarmScreen(sound: UNNotificationSound? = nil) {
        schedule("alarm-screen", at: Date() + 0.2, title: L("⏰ Good morning!"),
                 body: L("Shake your phone or enter your code in SleepHole."), sound: sound)
    }

    // MARK: good morning (17b)

    /// NOT in `nightIds`: the end of the night (`cancelNight`) must not take it away.
    static let goodMorningId = "good-morning"

    /// Pure: what a night / nap confirmed while SleepHole was not in front says; nil = no message.
    static func goodMorningText(outcome: Outcome, isNap: Bool) -> GoodMorningText? {
        if isNap {
            guard outcome == .complete else { return nil }
            return .init(title: L("☀️ Nap complete!"), body: L("Your coins are waiting in SleepHole 🪙"))
        }
        switch outcome {
        case .complete:
            return .init(title: L("☀️ Good morning! Your building is finished"),
                         body: L("Getting up is confirmed. Open SleepHole and take a look 🏗️"))
        case .unfinished:
            return .init(title: L("☀️ Good morning! Your building is unfinished"),
                         body: L("Getting up is confirmed. Your next good night will finish it 🌙"))
        case .ruins:
            return .init(title: L("☀️ Good morning!"),
                         body: L("Getting up is confirmed. Your next good night will repair the ruin 🛠️"))
        case .missed, .excused:
            return nil
        }
    }

    /// `done` runs once the notification centre has it. The default sound is what makes the locked phone say "it counted".
    static func goodMorning(_ text: GoodMorningText, done: @escaping @Sendable () -> Void) {
        let note = content(title: text.title, body: text.body, sound: .default, urgent: isTimeSensitive(goodMorningId))
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 0.5, repeats: false)
        center.add(UNNotificationRequest(identifier: goodMorningId, content: note, trigger: trigger)) { _ in done() }
    }

    static func cancelGoodMorning() { cancel([goodMorningId]) }

    /// 13ag: what iOS shows while SleepHole is in the FOREGROUND (without a delegate it shows nothing). Only the
    /// notifications that carry the alarm sound are presented; every warning and reminder stays as quiet as before.
    static func foregroundPresentation(id: String, hasSound: Bool) -> UNNotificationPresentationOptions {
        if backupAlarmIds.contains(id) || (id == "alarm-screen" && hasSound) { return [.banner, .list, .sound] }
        return []
    }

    /// 13ag: presents the alarm notifications in the foreground. Only `willPresent` – a tap keeps the default behaviour.
    final class ForegroundDelegate: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
        func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
            completionHandler(Notifications.foregroundPresentation(id: notification.request.identifier,
                                                                   hasSound: notification.request.content.sound != nil))
        }
    }
    /// Strong reference: the center holds its delegate weakly.
    static let foregroundDelegate = ForegroundDelegate()

    /// 13ag / 13ah: the banner is silent while our alarm can be heard, and also when a system alarm is armed (it then rings
    /// at once – never two melodies). Only when ours cannot be heard (media volume below 10 %) AND no system alarm is armed
    /// does it carry the alarm sound, which plays at the ringer volume and taps the Apple Watch.
    static func alarmScreenSound(audible: Bool, systemAlarmArmed: Bool, alarmFile: String) -> UNNotificationSound? {
        (audible || systemAlarmArmed) ? nil : UNNotificationSound(named: UNNotificationSoundName(alarmFile))
    }

    // the "-2" ids are no longer scheduled; they are still cancelled for a notification a previous build left pending
    static func cancelNudge() { cancel(["nudge", "nudge-2", lockReminderId]) }
    static func cancelClosed() { cancel(["closed", "closed-2"]) }
    /// Pending only: a collapse notice that was already delivered must stay for the owner to read.
    static func cancelCollapsed() { center.removePendingNotificationRequests(withIdentifiers: [collapsedId]) }
    static func cancelBackupAlarm() { cancel(backupAlarmIds) }
    static func cancelNight() {
        cancel(nightIds.filter { $0 != collapsedId })
        cancelCollapsed()
    }

    /// The notification permission and the Time Sensitive switch as enum names, for the diagnostic track (13ab).
    static func diagnosticSummary() async -> String {
        let s = await center.notificationSettings()
        let auth: String = switch s.authorizationStatus {
        case .notDetermined: "notDetermined"
        case .denied: "denied"
        case .authorized: "authorized"
        case .provisional: "provisional"
        case .ephemeral: "ephemeral"
        @unknown default: "unknown"
        }
        let ts: String = switch s.timeSensitiveSetting {
        case .notSupported: "notSupported"
        case .disabled: "disabled"
        case .enabled: "enabled"
        @unknown default: "unknown"
        }
        return "notif=\(auth) ts=\(ts)"
    }

    /// "allowed" / "denied" / "not allowed yet" for the Settings screen.
    static func statusText() async -> String {
        switch await center.notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: L("allowed ✓")
        case .denied: L("denied ✗")
        default: L("not allowed yet")
        }
    }

    private static func cancel(_ ids: [String]) {
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    // MARK: Time-sensitive rule (phase F6a, entitlement `com.apple.developer.usernotifications.time-sensitive`)

    /// The ids of the night's notifications: the end-of-setup warning, "Come back!", "SleepHole was closed", the pause
    /// notices, the collapse notice, the screen light-up and the backup alarm chain.
    static let nightIds = ["grace-end", "nudge", "nudge-2", "closed", "closed-2", "alarm-screen", "pause-soon", "pause-over", collapsedId,
                          lockReminderId] + backupAlarmIds

    /// Time sensitive = breaks through a Focus (Sleep, Do Not Disturb): everything of the night, plus the bedtime
    /// reminders and "good morning". The monthly check and the app-expiry warnings stay normal.
    static func isTimeSensitive(_ id: String) -> Bool {
        nightIds.contains(id) || id == goodMorningId || id.hasPrefix(reminderPrefix)
    }

    /// The content of every notification; `urgent` ones are time sensitive, the rest keep the default `.active`.
    static func content(title: String, body: String, sound: UNNotificationSound?, urgent: Bool) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = sound
        // time-sensitive notifications break through a Focus (phase F6a)
        if urgent { content.interruptionLevel = .timeSensitive }
        return content
    }

    private static func schedule(_ id: String, at date: Date, title: String, body: String, sound: UNNotificationSound?) {
        let note = content(title: title, body: body, sound: sound, urgent: isTimeSensitive(id))
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(0.5, date.timeIntervalSinceNow), repeats: false)
        center.add(UNNotificationRequest(identifier: id, content: note, trigger: trigger))
    }
}
