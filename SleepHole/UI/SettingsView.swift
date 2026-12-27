import SleepCore
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var showRules = false
    @State private var notificationStatus = "…"
    /// The system alarm's consent (phase F6b); read when the screen opens and after every change.
    @State private var alarmConsent: SystemAlarmConsent = .unavailable
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var preview = SoundPreview()
    @State private var importing = false
    /// On the model, so a language switch (which rebuilds this view) keeps it (L5).
    private var pendingRestore: BackupFile? {
        get { model.pendingRestore }
        nonmutating set { model.pendingRestore = newValue }
    }
    @State private var backupMessage: String?
    @State private var renaming = false
    #if DEBUG
    /// Dev aid: `-openSoundTest` opens Developer → Sound effects test at once (screenshots; `-scrollTo cat` shows the cat).
    @State private var soundTest = DevArgs.list.contains("-openSoundTest")
    /// Dev aid: `-openSystemAlarmTest` opens Developer → System alarm test at once (screenshots).
    @State private var systemAlarmTest = DevArgs.list.contains("-openSystemAlarmTest")
    @State private var preAlarmLab = DevArgs.list.contains("-openPreAlarmLab")
    /// Dev aid: `-openShakeLab` opens Developer → Shake lab at once (screenshots).
    @State private var shakeLab = DevArgs.list.contains("-openShakeLab")
    /// Dev aid: `-openWeatherTest` opens Developer → Weather test at once (screenshots).
    @State private var weatherTest = DevArgs.list.contains("-openWeatherTest")
    @State private var nextBuildingTest = DevArgs.list.contains("-openNextBuilding")   // screenshots
    /// Dev aid: `-openSyncTest` opens Developer → Sync test at once (screenshots).
    @State private var syncTest = DevArgs.list.contains("-openSyncTest")
    /// Dev aid: `-openTextsView` opens Developer → Texts at once (screenshots).
    @State private var textsView = DevArgs.list.contains("-openTextsView")
    /// Dev aid: `-openBoxContents [postcards|decorations|cat|skies]` opens Developer → Box contents at once.
    @State private var boxContents = DevArgs.list.contains("-openBoxContents")
    /// Dev aid: `-openVibrationTest` opens Developer → Vibration test at once (screenshots; `-startVibrationProbe`
    /// starts the background test, `-fakeVibrationResult` shows a finished list).
    @State private var vibrationTest = DevArgs.list.contains("-openVibrationTest")
    #endif

    /// "15s" / "at once" for the alarm's rise time; seconds never have a space (all languages).
    static func secondsText(_ n: Int) -> String { n == 0 ? L("at once") : "\(n)s" }

    /// The warning triangle on Today: list's rows may not be laid out yet right after the tab switch → scroll twice.
    @ViewBuilder private var riseMenuItems: some View {
        Text(L("By the melody (\(Self.secondsText(Int(model.settings.alarmSound.rampSeconds))))")).tag(Int?.none)
        ForEach(AlarmVolume.riseOptions, id: \.self) { n in
            Text(Self.secondsText(n)).tag(Int?.some(n))
        }
    }
    private var riseValueText: String {
        if let n = model.settings.alarmRiseSeconds { return Self.secondsText(n) }
        return L("By the melody (\(Self.secondsText(Int(model.settings.alarmSound.rampSeconds))))")
    }

    private func scrollToNotifications(_ proxy: ScrollViewProxy) {
        proxy.scrollTo("notifications", anchor: .top)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            proxy.scrollTo("notifications", anchor: .top)
        }
    }

    var body: some View {
        @Bindable var model = model
        let nightRunning = model.active != nil
        NavigationStack {
            ScrollViewReader { proxy in
            Form {
                Section {
                    LanguagePicker()
                } header: {
                    Text(verbatim: "Language · Jazyk")
                }

                Section {
                    Picker(L("Theme"), selection: $model.settings.theme) {
                        ForEach(AppTheme.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Toggle(L("Sound effects"), isOn: $model.settings.soundEffects)
                    Toggle(L("Voice (good night, good morning)"), isOn: $model.settings.voice)
                } header: {
                    Text(L("Appearance & sounds"))
                } footer: {
                    Text(L("System follows the iPhone's light / dark setting. The night screen is always dark."))
                }

                // 15d: the winter look has its own switch, shown only while snow lies (1 Dec – 31 Jan)
                if model.appliedDateSnow {
                    Section {
                        Toggle(L("Snow in the town"), isOn: $model.settings.snowInTown)
                    } footer: {
                        Text(L("From 1 December to 31 January snow lies in the town and falls gently. Around Christmas the town is decorated."))
                    }
                }

                SkySection()

                Section {
                    HStack {
                        Text(verbatim: model.townName)
                        Spacer()
                        Button(L("Rename…")) { renaming = true }
                    }
                } header: {
                    Text(L("Town name"))
                } footer: {
                    Text(L("Your first name and one rename a year are free, otherwise renaming costs \(RenamePolicy.price) 🪙."))
                }

                Section {
                    ScheduleEditor()
                    Button(L("Guide")) { model.showGuideReplay = true }
                    Button(L("All rules")) { showRules = true }
                } header: {
                    Text(L("Schedule"))
                } footer: {
                    if model.settings.pendingSchedule != nil {
                        Text(L("The new times apply from tomorrow – tonight's building can already start."))
                    }
                }
                .disabled(nightRunning)

                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L("Setup time"))
                        Picker(L("Setup time"), selection: $model.settings.setupMinutes) {
                            ForEach(AppSettings.setupMinuteOptions, id: \.self) { Text(L("\($0) min")).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }
                } footer: {
                    Text(L("How long you have after “Go to sleep” to finish what you are doing, counted from your bedtime. After an early start the setup is always 15 min."))
                }
                .disabled(nightRunning)

                Section {
                    Picker(L("Length"), selection: $model.settings.nap.minutes) {
                        ForEach(NapPlan.allowedMinutes, id: \.self) { Text(L("\($0) min")).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    DatePicker(L("From"), selection: napTime(\.windowStart), displayedComponents: .hourAndMinute)
                    DatePicker(L("To"), selection: napTime(\.windowEnd), displayedComponents: .hourAndMinute)
                } header: {
                    Text(L("Nap"))
                } footer: {
                    Text(L("A nap can only start in this window, once a day. A complete nap earns \(NapPlan.reward(.complete)) 🪙."))
                }
                .disabled(nightRunning)

                Section {
                    HStack {
                        Text(L("Code"))
                        Spacer()
                        Text(model.settings.wakeCode).font(.title2.monospacedDigit().bold())
                    }
                    Button(L("Generate a new code")) { model.settings.wakeCode = AppSettings.randomCode() }
                } header: {
                    Text(L("Morning confirmation"))
                } footer: {
                    Text(L("In the morning shake your phone – even a locked one while the alarm rings – or enter this code."))
                }

                Section {
                    // the word is never split (13n): when the label and the status do not fit side by side, the status goes under it
                    ViewThatFits(in: .horizontal) {
                        HStack {
                            Text(L("Notifications")).fixedSize()
                            Spacer()
                            Text(notificationStatus).foregroundStyle(.secondary)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("Notifications"))
                            Text(notificationStatus).foregroundStyle(.secondary)
                        }
                    }
                    .id("notifications")
                    if model.timeSensitiveOff {
                        VStack(alignment: .leading, spacing: 4) {
                            Label {
                                Text(L("Time Sensitive Notifications are off"))
                            } icon: {
                                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            }
                            Text(L("During a Focus (Sleep, Do Not Disturb) the “SleepHole must stay open” warning and the backup alarm could stay silent. Switch them on for SleepHole in the notification settings 🌙"))
                                .font(.footnote).foregroundStyle(.secondary)
                            Text(L("Each Focus also has its own switch for time sensitive notifications – SleepHole can't see that one."))
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    Button(L("Open notification settings")) {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                    switch alarmConsent {
                    case .allowed, .notAsked:
                        Toggle(L("System alarm"), isOn: Binding(
                            get: { model.settings.usesSystemAlarm },
                            set: { on in
                                model.setSystemAlarm(on: on)
                                if on, alarmConsent == .notAsked {       // switching it on asks iOS right away
                                    Task {
                                        await model.systemAlarmIdle()
                                        alarmConsent = model.systemAlarm.consent
                                    }
                                }
                            }))
                        if alarmConsent == .notAsked, model.settings.usesSystemAlarm {
                            Button(L("Allow")) {
                                Task { alarmConsent = await model.systemAlarm.requestConsent() }
                            }
                        }
                    case .denied, .unavailable:
                        HStack {
                            Text(L("System alarm"))
                            Spacer()
                            Text(alarmConsent.title).foregroundStyle(.secondary)
                        }
                    }
                    if alarmConsent == .denied {
                        Text(L("To allow it, open iOS Settings → SleepHole."))
                            .font(.footnote).foregroundStyle(.secondary)
                        Button(L("Open SleepHole in iOS Settings")) {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L("Without notifications you won't get the “SleepHole must stay open” warning or the backup alarm. SleepHole's warnings are time sensitive – they arrive during a Focus (Sleep, Do Not Disturb) too. If iOS asks, keep them allowed."))
                        Text(L("The system alarm is a second backup next to the backup notifications: it rings in silent mode and during a Focus even if iOS has closed SleepHole – 30s after your wake time, or when SleepHole's own alarm stops after 2 minutes."))
                        Text(L("Off: no system alarm in the morning – SleepHole's own alarm and the backup notifications still ring. In Strict mode the lock-screen warning still rings as a system alarm."))
                    }
                }

                Section {
                    Toggle(L("Strict mode"), isOn: $model.settings.strictMode)
                        .disabled(nightRunning)
                } footer: {
                    Text(L("Off: when you unlock the phone and keep using it at night, SleepHole only reminds you gently and the building stays. On: the phone rings a loud warning, and tonight's building comes down if you keep using it."))
                    Text(L("In Strict mode “Go to sleep” also closes sooner: \(Plural.minutes(SleepRules().startDeadline)) after bedtime instead of \(Plural.minutes(SleepRules.gentleStartDeadline))."))
                    if !LockCapability.canTellLockFromLeaving() {
                        Text(L("Without a passcode with Face ID or Touch ID, SleepHole can't tell locking the phone from leaving the app, so leaving isn't counted on this iPhone."))
                    }
                }

                HealthSection()

                SyncSection()

                Section {
                    Picker(L("Sound"), selection: $model.settings.ambience) {
                        ForEach(AudioKeeper.Ambience.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.menu)
                    .onChange(of: model.settings.ambience) { _, a in
                        if !nightRunning { preview.switchTo(a, volume: model.settings.volume) }
                    }
                    Picker(L("Play for"), selection: $model.settings.ambienceMinutes) {
                        ForEach(AppSettings.ambienceTimerOptions, id: \.self) { m in
                            Text(AppSettings.timerTitle(m)).tag(m)
                        }
                    }
                    .pickerStyle(.menu)
                    Toggle(L("Play when the night starts"), isOn: $model.settings.playsAtStart)
                        .disabled(model.settings.ambience == .silence)
                    HStack {
                        Image(systemName: "speaker.fill").accessibilityHidden(true)
                        Slider(value: $model.settings.volume, in: 0...0.6)
                            .accessibilityLabel(L("Volume"))
                            .onChange(of: model.settings.volume) { _, v in preview.setVolume(v) }
                        Image(systemName: "speaker.wave.3.fill").accessibilityHidden(true)
                    }
                    // during a night ▶ / ■ control the night's own sound (a second player would fight over the
                    // shared audio session – owner bug 2026-09-30)
                    PreviewButtons(playing: nightRunning ? model.sleepSoundPlaying : preview.playing != nil,
                                   play: {
                                       if nightRunning {
                                           model.playSleepSound(model.settings.ambience, minutes: model.settings.ambienceMinutes)
                                       } else {
                                           preview.play(model.settings.ambience, volume: model.settings.volume,
                                                        seconds: model.settings.ambienceSeconds)
                                       }
                                   },
                                   stop: { if nightRunning { model.stopSleepSound() } else { preview.stop() } })
                        .disabled(model.settings.ambience == .silence)
                } header: {
                    Text(L("Sleep sound")).id("sounds")
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        if let end = nightRunning ? model.sleepSound?.endsAt : preview.endsAt {
                            Text(L("\(model.settings.ambience.detail) Playing until \(Fmt.time(end))."))
                        } else if nightRunning ? model.sleepSoundPlaying : preview.playing != nil {
                            Text(L("\(model.settings.ambience.detail) Playing until you press ■."))
                        } else {
                            Text(model.settings.ambience.detail)
                        }
                        Text(L("Stopping the sound during a night switches this off; pressing ▶ during a night switches it on again."))
                    }
                }

                Section {
                    Picker(L("Alarm"), selection: $model.settings.alarmSound) {
                        ForEach(AppSettings.AlarmSound.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.menu)
                    .onChange(of: model.settings.alarmSound) { _, sound in
                        if model.active == nil {
                            SoundFX.previewAlarm(sound.rawValue, level: Float(model.settings.alarmEndLevel))
                        }
                    }
                    PreviewButtons(playing: false,
                                   play: {
                                       SoundFX.previewAlarm(model.settings.alarmSound.rawValue,
                                                            level: Float(model.settings.alarmEndLevel))
                                   },
                                   stop: { SoundFX.stopPreview() })
                        .disabled(model.active != nil)
                    AlarmLevelSlider(title: L("Start at"), percent: Binding(
                        get: { model.settings.alarmStartPercent },
                        set: { model.settings.alarmStartPercent = $0 }))
                    AlarmLevelSlider(title: L("Rise to"), percent: Binding(
                        get: { model.settings.alarmEndPercent },
                        set: { model.settings.alarmEndPercent = $0 }))
                    if typeSize.isAccessibilitySize {
                        // accessibility sizes: the title on its own row and a menu with a wrapping label under it
                        // (a menu Picker clips its value to the row's measured height)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(L("Rise time")).fixedSize(horizontal: false, vertical: true)
                                .accessibilityHidden(true)
                            Menu {
                                Picker(L("Rise time"), selection: $model.settings.alarmRiseSeconds) {
                                    riseMenuItems
                                }
                            } label: {
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text(riseValueText).multilineTextAlignment(.leading)
                                    Image(systemName: "chevron.up.chevron.down").font(.footnote)
                                }
                                .fixedSize(horizontal: false, vertical: true)
                            }
                            .accessibilityLabel(L("Rise time"))
                            .accessibilityValue(riseValueText)
                        }
                        .id("alarmRise")
                    } else {
                        Picker(L("Rise time"), selection: $model.settings.alarmRiseSeconds) {
                            riseMenuItems
                        }
                        .pickerStyle(.menu)
                        .id("alarmRise")
                    }
                    (typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                                                  : AnyLayout(HStackLayout(spacing: 14))) {
                        Button {
                            SoundFX.previewAlarmRise(model.settings.alarmSound.rawValue,
                                                     start: model.settings.alarmStartLevel,
                                                     end: model.settings.alarmEndLevel,
                                                     rise: model.settings.effectiveRiseSeconds)
                        } label: {
                            Text(L("Try the rise")).multilineTextAlignment(.leading).frame(minHeight: 44)
                        }
                        .buttonStyle(.borderless)
                        if !typeSize.isAccessibilitySize { Spacer() }
                        GlassCircleButton(systemImage: "stop.fill", label: L("Stop")) { SoundFX.stopPreview() }
                            .accessibilityIdentifier("riseStop")
                    }
                    .disabled(model.active != nil)
                    if let rise = SoundFX.riseHolder.state { RisePreviewLine(state: rise) }
                    // W7 (build 14b2): a silent system alarm `PreAlarmPlan.lead` (25s) before the wake time lets an Apple Watch buzz first
                    switch alarmConsent {
                    case .allowed, .notAsked:
                        Toggle(L("Apple Watch buzz before the alarm"), isOn: Binding(
                            get: { model.settings.usesWatchBuzz },
                            set: { on in
                                model.setWatchBuzz(on: on)
                                if on, alarmConsent == .notAsked {       // switching it on asks iOS right away
                                    Task {
                                        await model.systemAlarmIdle()
                                        alarmConsent = model.systemAlarm.consent
                                    }
                                }
                            }))
                            .id("watchBuzz")
                    case .denied, .unavailable:
                        HStack {
                            Text(L("Apple Watch buzz before the alarm"))
                            Spacer()
                            Text(alarmConsent.title).foregroundStyle(.secondary)
                        }
                        .id("watchBuzz")
                    }
                } header: {
                    Text(L("Alarm")).id("alarm")
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(model.settings.alarmSound.detail)
                        Text(L("Your Apple Watch vibrates \(Self.secondsText(Int(PreAlarmPlan.lead))) before SleepHole's alarm, so waking up is gentler. The iPhone stays silent, but its screen may light up. Nothing you do in those \(Self.secondsText(Int(PreAlarmPlan.lead))) counts against the night. Needs the system alarm to be allowed. Without an Apple Watch, leave it off."))
                        Text(L("The percentages are a share of the phone's media volume (the buttons on the side) – SleepHole can't turn that up itself. SleepHole's alarm rings for \(Int(SleepRules.forNewNights.alarmDuration / 60)) min; then the system alarm takes over, if it is on."))
                    }
                }

                Section {
                    ShareLink(item: BackupDocument { [model] in (try? model.makeBackup().encoded()) ?? Data() },
                              preview: SharePreview(L("SleepHole – backup"))) {
                        Label(L("Export backup"), systemImage: "square.and.arrow.up")
                    }
                    Button { importing = true } label: {
                        Label(L("Restore from backup…"), systemImage: "square.and.arrow.down")
                    }
                    .disabled(nightRunning)
                } header: {
                    Text(L("Backup"))
                } footer: {
                    Text(L("After every night a backup is also saved automatically: Files → On My iPhone → SleepHole → \(BackupFile.fileName)."))
                }

                Section {
                    NavigationLink(L("Credits")) { CreditsView() }.id("about")
                    Button(L("Privacy policy")) { UIApplication.shared.open(AppLinks.privacyPolicy) }
                        .disabled(nightRunning)       // the browser would count as leaving the app
                    Button(L("Rate SleepHole")) { UIApplication.shared.open(AppLinks.writeReview) }
                        .disabled(nightRunning)
                    if let expiry = AppExpiry.date {
                        HStack {
                            Text(L("The app works until"))
                            Spacer()
                            Text(Fmt.dateTimeWithYear(expiry))
                                .foregroundStyle(AppExpiry.isSoon(at: Date()) ? .orange : .secondary)
                        }
                    }
                } header: {
                    Text(L("About"))
                } footer: {
                    if AppExpiry.date != nil {
                        Text(L("SleepHole's signature runs out at the date above. Before then, connect your iPhone to the Mac and install SleepHole again – your data stays. You'll get a reminder a day and 3 hours ahead."))
                    }
                }

                #if DEBUG                                  // developer tools never ship to testers (TestFlight = Release)
                Section(L("Developer")) {
                    NavigationLink(L("Plans and proposals")) { PlansView() }.id("developer")
                    MainThreadSampleRow()
                    NavigationLink(L("Texts")) { TextsView() }
                    NavigationLink(L("Parcel contents")) { BoxContentsView() }
                    NavigationLink(L("Next building")) { NextBuildingView() }
                    Toggle(L("Gift day today"), isOn: Binding(get: { model.devGiftDay }, set: { model.devGiftDay = $0 }))
                    Button(L("Quick night (8 min, \(Int(AppModel.debugGrace))s setup)")) { model.startTestNight(minutes: 8) }
                        .disabled(nightRunning)
                    Button(L("Test night (30 min, \(Int(AppModel.debugGrace))s setup)")) { model.startTestNight(minutes: 30) }
                        .disabled(nightRunning)
                    Button(L("Test night (15 min, 5 min setup)")) { model.startTestNight(minutes: 15, grace: 300) }
                        .disabled(nightRunning)
                    Toggle(L("Next test night counts for the town"), isOn: $model.nextTestNightCounts)
                        .disabled(nightRunning)
                    if let scale = model.testNightScale(minutes: 8) {         // 14a5: the quick night models a real one
                        Text(L("A test night that doesn't count runs on a scale of your schedule: in the quick night an hour lasts \(Plural.pauseLength(3600 * scale)), a pause \(Plural.pauseLength(PausePolicy.duration * scale))."))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    NavigationLink(L("Night journal")) { NightLogView() }
                    NavigationLink(L("Detection test (F2)")) { DetectionTestView() }
                    NavigationLink(L("Vibration test")) { VibrationTestView() }
                    NavigationLink(L("Sound effects test")) { SoundEffectsTestView() }
                    NavigationLink(L("System alarm test")) { SystemAlarmTestView() }
                    NavigationLink(L("Pre-alarm lab")) { PreAlarmLabView() }
                    NavigationLink(L("Shake lab")) { ShakeLabView() }
                    NavigationLink(L("Weather test")) { WeatherTestView() }
                    NavigationLink(L("Sync test")) { SyncTestView() }
                    Button(L("Show the guide and first night again")) { model.resetGuide() }
                        .disabled(nightRunning)
                }
                #endif
            }
            .onAppear {                                   // `-scrollTo sounds|sky` (screenshots)
                let target = DevArgs.value(after: "-scrollTo")
                if DevArgs.list.contains("-tryRise"), model.active == nil {
                    Task {
                        try? await Task.sleep(for: .milliseconds(1500))
                        SoundFX.previewAlarmRise(model.settings.alarmSound.rawValue, start: model.settings.alarmStartLevel,
                                                 end: model.settings.alarmEndLevel, rise: model.settings.effectiveRiseSeconds)
                    }
                }
                #if DEBUG
                if target == "developer" { proxy.scrollTo("developer", anchor: .top) }
                #endif
                if target == "alarm" { proxy.scrollTo("alarm", anchor: .top) }
                if target == "alarmRise" { proxy.scrollTo("alarmRise", anchor: .top) }
                if target == "watchBuzz" { proxy.scrollTo("watchBuzz", anchor: UnitPoint(x: 0.5, y: 0.35)) }
                if target == "sounds" { proxy.scrollTo("sounds", anchor: UnitPoint(x: 0.5, y: -0.004)) }
                if target == "health" { proxy.scrollTo("health", anchor: .top) }
                if target == "icloud" { proxy.scrollTo("icloud", anchor: .top) }
                if target == "schedule" { proxy.scrollTo("schedule", anchor: .top) }
                if target == "sky" { proxy.scrollTo("sky", anchor: .top) }
                if target == "about" { proxy.scrollTo("about", anchor: .top) }
                if target == "notifications" { proxy.scrollTo("notifications", anchor: .top) }
                // opened by the warning triangle on Today: the tab switch just created this view
                if model.takeNotificationsScroll() { scrollToNotifications(proxy) }
            }
            // ... or it was already open (scrolled elsewhere)
            .onChange(of: model.notificationsRequest) { _, _ in
                if model.takeNotificationsScroll() { scrollToNotifications(proxy) }
            }
            }
            .skyBackground()
            .navigationTitle(L("Settings"))
            #if DEBUG
            .navigationDestination(isPresented: $soundTest) { SoundEffectsTestView() }
            .navigationDestination(isPresented: $systemAlarmTest) { SystemAlarmTestView() }
            .navigationDestination(isPresented: $preAlarmLab) { PreAlarmLabView() }
            .navigationDestination(isPresented: $shakeLab) { ShakeLabView() }
            .navigationDestination(isPresented: $weatherTest) { WeatherTestView() }
            .navigationDestination(isPresented: $nextBuildingTest) { NextBuildingView() }
            .navigationDestination(isPresented: $syncTest) { SyncTestView() }
            .navigationDestination(isPresented: $textsView) { TextsView() }
            .navigationDestination(isPresented: $boxContents) { BoxContentsView() }
            .navigationDestination(isPresented: $vibrationTest) { VibrationTestView() }
            #endif
            .renameTownAlert(isPresented: $renaming)
            .sheet(isPresented: $showRules) { RulesView() }
            .task {
                notificationStatus = await Notifications.statusText()
                alarmConsent = model.systemAlarm.consent
            }
            // back from iOS Settings: the answers there may have changed
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                alarmConsent = model.systemAlarm.consent
                Task { notificationStatus = await Notifications.statusText() }
            }
            .onChange(of: nightRunning) { _, running in if running { preview.stop() } }   // one player at a time
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                do {
                    let url = try result.get()
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    pendingRestore = try BackupFile.decode(Data(contentsOf: url))
                } catch {
                    backupMessage = L("The file can't be read: \(error.localizedDescription)")
                }
            }
            .confirmationDialog(L("Restore the backup? Your current nights, town and settings will be replaced."),
                                isPresented: Binding(get: { pendingRestore != nil }, set: { if !$0 { pendingRestore = nil } }),
                                titleVisibility: .visible) {
                Button(L("Restore"), role: .destructive) {
                    if let b = pendingRestore {
                        do {
                            try model.restore(b)
                            backupMessage = L("Restored: \(b.nights.count) nights ✓")
                        } catch { backupMessage = error.localizedDescription }
                    }
                    pendingRestore = nil
                }
            }
            .alert(backupMessage ?? "", isPresented: Binding(get: { backupMessage != nil }, set: { if !$0 { backupMessage = nil } })) {
                Button(L("OK"), role: .cancel) {}
            }
        }
    }
}

extension SettingsView {
    /// Whole days from today up to and including `lastDay` ("3 days", "1 day").
    static func daysLeft(until lastDay: NightKey, now: Date, calendar: Calendar = .current) -> String {
        let today = NightKey(date: now, calendar: calendar)
        var n = 0
        var k = today
        while k < lastDay && n < 40 { k = k.adding(days: 1, calendar: calendar); n += 1 }
        return Plural.days(n + 1)
    }

    func napTime(_ path: WritableKeyPath<NapPlan, TimeOfDay>) -> Binding<Date> {
        Binding {
            let t = model.settings.nap[keyPath: path]
            return Calendar.current.date(from: DateComponents(hour: t.hour, minute: t.minute)) ?? Date()
        } set: { date in
            let c = Calendar.current.dateComponents([.hour, .minute], from: date)
            model.settings.nap[keyPath: path] = TimeOfDay(c.hour ?? 0, c.minute ?? 0)
        }
    }
}

#if DEBUG
/// Debug: all nights with their events and outcome.
struct NightLogView: View {
    @Environment(AppModel.self) private var model

    struct Line { let at: Date; let text: String; let isDiag: Bool }

    /// Rule events and diagnostic entries of one night in time order (a rule event first when the moments are equal).
    static func merged(_ rec: NightRecord) -> [Line] {
        let events = rec.log.sortedEvents.map { Line(at: $0.at, text: $0.kind.rawValue, isDiag: false) }
        let diag = rec.diagLog.entries.map { Line(at: $0.at, text: "· \($0.k)" + ($0.v.map { " \($0)" } ?? ""), isDiag: true) }
        return (events + diag).enumerated().sorted { ($0.element.at, $0.offset) < ($1.element.at, $1.offset) }.map(\.element)
    }

    var body: some View {
        List(model.records().reversed()) { rec in
            DisclosureGroup {
                // the rule events and the diagnostic track (13ab, Debug only) merged by time; the track is grey, with a dot
                ForEach(Array(Self.merged(rec).enumerated()), id: \.offset) { _, line in
                    HStack(alignment: .firstTextBaseline) {
                        Text(ProbeLog.timeFormat.string(from: line.at)).font(.caption2.monospacedDigit())
                        Text(verbatim: line.text).font(.caption.monospaced())
                    }
                    .foregroundStyle(line.isDiag ? Color.secondary : Color.primary)
                }
            } label: {
                VStack(alignment: .leading) {
                    Text(verbatim: rec.keyString + (rec.isNap ? " · " + L("nap") : "") + (rec.isDebug ? " · test" : "")
                         + " · " + (rec.outcome?.rawValue ?? L("in progress")))
                    Text(L("\(rec.buildingId) · away \(Int(rec.awaySeconds))s")).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(L("Night journal"))
        .toolbar {
            Button(L("Delete all"), role: .destructive) { model.clearNights() }
                .disabled(model.active != nil)
        }
    }
}
#endif

/// 13v: a 10…100 % slider (steps of 10) with its title and value. VoiceOver reads "Start at, 30 %" and adjusts by tens.
struct AlarmLevelSlider: View {
    let title: String
    @Binding var percent: Int
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // at accessibility sizes the value goes under the title (a long title must not break inside a word)
            (typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                                          : AnyLayout(HStackLayout(alignment: .firstTextBaseline))) {
                Text(title)
                if !typeSize.isAccessibilitySize { Spacer() }
                Text(Fmt.percent(percent)).foregroundStyle(.secondary).monospacedDigit()
            }
            .accessibilityHidden(true)
            Slider(value: Binding(get: { Double(percent) }, set: { percent = Int($0) }), in: 10...100, step: 10)
                .frame(minHeight: 44)
                .accessibilityLabel(title)
                .accessibilityValue(Fmt.percent(percent))
        }
    }
}

/// Round ▶ / ■ preview buttons (Liquid Glass on iOS 26), left-aligned. `.borderless` gives each button its own
/// hit area – with default styles a List row fires ALL its buttons on a tap (owner bug 2026-09-30).
struct PreviewButtons: View {
    var playing = false
    let play: () -> Void
    let stop: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            GlassCircleButton(systemImage: "play.fill", label: L("Play preview"), highlighted: playing, action: play)
            GlassCircleButton(systemImage: "stop.fill", label: L("Stop"), action: stop)
            Spacer()
        }
    }
}

struct GlassCircleButton: View {
    let systemImage: String
    let label: String
    var highlighted = false
    let action: () -> Void
    @ScaledMetric(relativeTo: .title3) private var diameter: CGFloat = 46      // 46 pt at the default size, grows with the text

    var body: some View {
        let side = min(diameter, 84)
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.title3)
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)             // the icon never outgrows its circle
                .foregroundStyle(highlighted ? Color.accentColor : .primary)
                .frame(width: side, height: side)
                .modifier(GlassCircle())
                .contentShape(Circle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(label)
    }
}

private struct GlassCircle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.interactive(), in: .circle)
        } else {
            content.background(.thinMaterial, in: Circle())
        }
    }
}

#if DEBUG
/// Developer: play every effect and voice line (phase UI-2), so the owner can judge them without a night.
struct SoundEffectsTestView: View {
    @Environment(AppModel.self) private var model
    @State private var showSplash: Bool?
    @State private var showWow = false

    private var effects: [(file: String, title: String)] {
        [("fx_sleep", L("Go to sleep")), ("fx_wow", L("Building finished (WOW)")), ("fx_coins", L("Coins")),
         ("fx_sparkle", L("Sparkle")), ("fx_whoosh", L("Whoosh")), ("fx_pop", L("Pop")),
         ("fx_purr", L("Purr")), ("fx_meow", L("Meow")),
         ("level_up", L("Level up")), ("building_unfinished", L("Unfinished")), ("building_ruin", L("Ruins"))]
    }

    var body: some View {
        ScrollViewReader { proxy in
        List {
            Section(L("Effects")) {
                ForEach(effects, id: \.file) { e in
                    Button { SoundFX.play(e.file) } label: {
                        Label(e.title, systemImage: "speaker.wave.2.fill")
                    }
                }
            }
            Section(L("Voice")) {
                ForEach(Array(Voice.Line.allCases.enumerated()), id: \.offset) { _, line in
                    Button { Voice.say(line.text) } label: { Label(line.text, systemImage: "person.wave.2.fill") }
                }
            }
            Section(L("Animations")) {
                Button(L("Good night splash")) { showSplash = false; SoundFX.play("fx_sleep", volume: 0.6) }
                Button(L("Nap splash")) { showSplash = true; SoundFX.play("fx_sleep", volume: 0.6) }
                Button(L("Building finished (WOW)")) {
                    showWow = true
                    SoundFX.play("fx_wow")
                }
                // the Today cat: tap it for purr → arched back → wink (sound + vibration + frames)
                VStack(spacing: 8) {
                    Text(L("Tap the cat")).font(.footnote).foregroundStyle(.secondary)
                    BuddyView.centred(BuddyView(state: .awake, onPet: { model.petBuddy() }).frame(width: 180))
                        .padding(.top, 34)           // room for the arched back's tail
                        .padding(.bottom, 8)
                }
                .frame(maxWidth: .infinity)
                .id("cat")
            }
        }
        .onAppear {                                       // `-scrollTo cat` (screenshots)
            if DevArgs.value(after: "-scrollTo") == "cat" { proxy.scrollTo("cat", anchor: .center) }
        }
        }
        .navigationTitle(L("Sound effects test"))
        .overlay { if let nap = showSplash { GoodNightSplash(nap: nap) { showSplash = nil } } }
        .sheet(isPresented: $showWow) {
            ZStack {
                SunRays().frame(width: 340, height: 340)
                DustPuff(delay: Motion.landing).frame(width: 340, height: 260)
                BuildingImage(id: "l1-house-a-a").dropIn(delay: 0.15)
                SparkleBurst(delay: Motion.landing + 0.1).frame(width: 340, height: 300)
            }
            .presentationDetents([.medium])
        }
    }
}
#endif


/// 13z: the line under "Try the rise" – the current level, the time and a thin bar. Redrawn twice a second only
/// while the preview exists (the view disappears with it).
struct RisePreviewLine: View {
    let state: SoundFX.RiseState

    var body: some View {
        TimelineView(.periodic(from: state.began, by: 0.5)) { context in
            let now = context.date
            let done = state.rise <= 0 || state.elapsed(at: now) >= state.rise
            let pct = Fmt.percent(state.percent(at: now))
            let text = done
                ? L("Now \(pct) – the alarm stays at this level")
                : L("Now \(pct) · \(Self.seconds(state.elapsed(at: now))) / \(Self.seconds(state.rise))")
            VStack(alignment: .leading, spacing: 6) {
                Text(text).font(.footnote).monospacedDigit().fixedSize(horizontal: false, vertical: true)
                ProgressView(value: state.fraction(at: now))
                    .progressViewStyle(ThickProgressStyle(title: L("Rise preview progress"), fill: .blue,
                                                           track: Color.secondary.opacity(0.25)))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text)
            .accessibilityIdentifier("risePreviewLine")
        }
    }

    /// Whole seconds with no space before the "s" (all languages).
    static func seconds(_ t: Double) -> String { "\(Int(t.rounded(.down)))s" }
}
