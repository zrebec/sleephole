import Foundation
import SleepCore
import SpriteKit
import SwiftData
import Testing
import UIKit
@testable import SleepHole

/// Build 15, step 15d: the winter town – the sprite library's two sets, the season in the model, the island's palette and
/// the Settings switch.
@MainActor @Suite(.serialized) struct WinterTownTests {
    let sprites = SpriteLibrary.loadFromBundle()
    let cal = Calendar.current

    init() { AudioKeeper.muted = true; Lang.current = .en }

    func date(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0, _ s: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: min, second: s))!
    }

    func device(at now: Date, calendar: Calendar = .current, settings: AppSettings? = nil)
        -> (model: AppModel, context: ModelContext, clock: FakeClock) {
        let c = try! ModelContainer(for: NightRecord.self, UserProgress.self, CoinSpend.self, ScheduleChange.self,
                                    JokerRecord.self, BoxRecord.self,
                                    configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let clock = FakeClock(now)
        var s = settings ?? AppSettings(); s.wakeCode = "1234"
        let defaults = UserDefaults(suiteName: "sleephole-winter-\(UUID().uuidString)")!
        let model = AppModel(context: c.mainContext, catalog: sprites.catalog, clock: clock, settings: s,
                             servicesEnabled: false, defaults: defaults, calendar: calendar)
        model.sync.firstReadDone = true
        return (model, c.mainContext, clock)
    }

    /// A test that switches the snow off writes `snowOff` into the simulator app's standard UserDefaults (`AppSettings.save`);
    /// it calls this in a `defer` so the next screenshot after a test run still shows the snow.
    func restoreSnowSwitch() { var s = AppSettings.load(); s.snowInTown = true; s.save() }

    // MARK: the folders

    /// The bundle's two folders (summer and snow), found by the catalog's own location.
    var bundleFolders: (summer: URL, snow: URL) {
        let url = Bundle.main.url(forResource: "catalog", withExtension: "json", subdirectory: "sprites")!
        let summer = url.deletingLastPathComponent()
        return (summer, summer.deletingLastPathComponent().appendingPathComponent("sprites-snow"))
    }

    func pixels(_ image: UIImage?) -> Data? { image?.pngData() }

    func fromDisk(_ folder: URL, _ file: String) -> Data? { UIImage(contentsOfFile: folder.appendingPathComponent(file).path)?.pngData() }

    // MARK: the library

    @Test func theBundleHoldsTheSnowFolder() {
        let f = bundleFolders
        #expect(FileManager.default.fileExists(atPath: f.snow.appendingPathComponent("L1").path))
    }

    @Test func snowOnGivesTheTwinOffGivesTheSummerPicture() throws {
        let f = bundleFolders
        let id = "l1-house-a-0"
        let file = try #require(sprites.catalog?[id]).file("sk")
        sprites.snow = false
        let summer = pixels(sprites.image(for: id, language: .sk))
        #expect(summer == fromDisk(f.summer, file))
        sprites.snow = true
        let snow = pixels(sprites.image(for: id, language: .sk))
        #expect(snow == fromDisk(f.snow, file))
        #expect(snow != summer)
        sprites.snow = false
    }

    @Test func aMissingTwinGivesTheSummerPictureAndIsProbedOnce() throws {
        let f = bundleFolders
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("snow-\(UUID().uuidString)")
        try FileManager.default.copyItem(at: f.snow, to: tmp)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let id = "l1-house-a-0"
        let file = try #require(sprites.catalog?[id]).file("sk")
        try FileManager.default.removeItem(at: tmp.appendingPathComponent(file))
        let lib = SpriteLibrary(catalog: sprites.catalog, folder: f.summer, loadError: nil, snowFolder: tmp)
        lib.snow = true
        let image = lib.image(for: id, language: .sk)
        #expect(image != nil)
        #expect(pixels(image) == fromDisk(f.summer, file))
        // the next ask does not read the disk again: even a twin that appears now is not looked for
        try FileManager.default.copyItem(at: f.snow.appendingPathComponent(file), to: tmp.appendingPathComponent(file))
        #expect(pixels(lib.image(for: id, language: .sk)) == fromDisk(f.summer, file))
        // a twin that is there is used
        let other = "l1-house-b-0"
        if let o = sprites.catalog?[other]?.file("sk") { #expect(pixels(lib.image(for: other, language: .sk)) == fromDisk(f.snow, o)) }
    }

    @Test func noSnowFolderMeansNoSnow() {
        let f = bundleFolders
        let lib = SpriteLibrary(catalog: sprites.catalog, folder: f.summer, loadError: nil, snowFolder: nil)
        lib.snow = true
        #expect(pixels(lib.image(for: "l1-house-a-0", language: .sk)) == pixels(sprites.image(for: "l1-house-a-0", language: .sk, snow: false)))
    }

    @Test func languageVariantsWorkInTheSnowSet() throws {
        let f = bundleFolders
        let catalog = try #require(sprites.catalog)
        let en = try #require(catalog.entries.first { $0.fileEN != nil })
        let cs = try #require(catalog.entries.first { $0.fileCS != nil })
        sprites.snow = true
        #expect(pixels(sprites.image(for: en.id, language: .en)) == fromDisk(f.snow, en.fileEN!))
        #expect(pixels(sprites.image(for: cs.id, language: .cs)) == fromDisk(f.snow, cs.fileCS!))
        #expect(pixels(sprites.image(for: cs.id, language: .sk)) == fromDisk(f.snow, cs.file))
        sprites.snow = false
    }

    @Test func onOffOnGivesTheSamePicturesAsTheFirstTime() {
        let id = "l3-police"
        sprites.snow = true
        let first = pixels(sprites.image(for: id, language: .en))
        sprites.snow = false
        let summer = pixels(sprites.image(for: id, language: .en))
        sprites.snow = true
        #expect(pixels(sprites.image(for: id, language: .en)) == first)
        sprites.snow = false
        #expect(pixels(sprites.image(for: id, language: .en)) == summer)
        #expect(first != summer)
    }

    @Test func prepareWithSnowGivesTexturesOfTheSnowSet() {
        let lib = SpriteLibrary(catalog: sprites.catalog, folder: bundleFolders.summer, loadError: nil, snowFolder: bundleFolders.snow)
        let ids = ["l1-house-a-0", "l3-police"]
        lib.prepare(ids: ids, language: .en, snow: true)
        lib.snow = true
        #expect(ids.allSatisfy { lib.texture(for: $0, language: .en) != nil })
        lib.snow = false
        #expect(ids.allSatisfy { lib.texture(for: $0, language: .en) == nil })       // the summer set was not prepared
        lib.prepare(ids: ids, language: .en, snow: false)
        let summer = lib.texture(for: ids[0], language: .en)
        lib.snow = true
        #expect(summer != nil && lib.texture(for: ids[0], language: .en) !== summer)
    }

    // MARK: the season in the model

    @Test func theSeasonsEdges() {
        #expect(device(at: date(2026, 11, 30, 23, 59)).model.snowShown == false)
        #expect(device(at: date(2026, 12, 1, 0, 0, 1)).model.snowShown == true)
        #expect(device(at: date(2027, 1, 31, 23, 59)).model.snowShown == true)
        #expect(device(at: date(2027, 2, 1, 0, 0, 1)).model.snowShown == false)
    }

    @Test func otherCalendarsStillSeeTheGregorianDay() {
        let day = date(2026, 12, 18)
        #expect(device(at: day, calendar: Calendar(identifier: .buddhist)).model.snowShown)
        #expect(device(at: day, calendar: Calendar(identifier: .islamicUmmAlQura)).model.snowShown)
        #expect(device(at: day, calendar: Calendar(identifier: .japanese)).model.snowShown)
        #expect(device(at: date(2026, 7, 1), calendar: Calendar(identifier: .buddhist)).model.snowShown == false)
    }

    @Test func theSwitchTurnsTheSnowOffAndOnAndOldSettingsLoadWithSnow() throws {
        defer { restoreSnowSwitch() }
        let d = device(at: date(2026, 12, 18))
        #expect(d.model.snowShown)
        let v0 = d.model.townVersion
        d.model.settings.snowInTown = false
        #expect(!d.model.snowShown && d.model.townVersion > v0)
        d.model.settings.snowInTown = true
        #expect(d.model.snowShown)
        // settings saved by an older build have no field
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(AppSettings())) as? [String: Any])
        json.removeValue(forKey: "snowOff")
        let old = try JSONDecoder().decode(AppSettings.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(old.snowInTown)
        #expect(device(at: date(2026, 12, 18), settings: old).model.snowShown)
        var off = AppSettings(); off.snowInTown = false
        #expect(!device(at: date(2026, 12, 18), settings: off).model.snowShown)
    }

    @Test func theCatSpeaksOfSnowOnlyWhileTheSnowShows() {
        defer { restoreSnowSwitch() }
        let d = device(at: date(2026, 12, 18))
        #expect(d.model.buddyLines(now: d.clock.now).contains(.snowyTown))
        d.model.settings.snowInTown = false
        #expect(!d.model.buddyLines(now: d.clock.now).contains(.snowyTown))
        d.model.settings.snowInTown = true
        #expect(d.model.buddyLines(now: d.clock.now).contains(.snowyTown))
        let july = device(at: date(2026, 7, 10))
        #expect(!july.model.buddyLines(now: july.clock.now).contains(.snowyTown))
    }

    @Test func theSwitchSurvivesABackupAndRestore() throws {
        defer { restoreSnowSwitch() }
        let a = device(at: date(2026, 12, 18))
        a.model.settings.snowInTown = false
        let data = try a.model.makeBackup().encoded()
        let b = device(at: date(2026, 12, 18))
        #expect(b.model.snowShown)
        try b.model.restore(try BackupFile.decode(data))
        #expect(b.model.settings.snowInTown == false)
        #expect(!b.model.snowShown)
    }

    @Test func midnightOutOfSeasonWithNoNight() {
        let d = device(at: date(2027, 1, 31, 23, 59))
        d.model.refresh()
        #expect(d.model.snowShown)
        let v = d.model.townVersion
        d.clock.now = date(2027, 2, 1, 0, 0)
        d.model.refresh()
        #expect(!d.model.snowShown)
        #expect(d.model.townVersion > v)
    }

    @Test func midnightIntoTheSeasonWithNoNight() {
        let d = device(at: date(2026, 11, 30, 23, 59))
        d.model.refresh()
        #expect(!d.model.snowShown)
        let v = d.model.townVersion
        d.clock.now = date(2026, 12, 1, 0, 0)
        d.model.refresh()
        #expect(d.model.snowShown)
        #expect(d.model.townVersion > v)
    }

    @Test func aNightKeepsItsLookAcrossMidnightAndTheResultToo() {
        let d = device(at: date(2027, 1, 31, 22, 25))
        d.model.refresh(); d.model.startNight()
        #expect(d.model.active != nil && d.model.snowShown)
        d.clock.now = date(2027, 2, 1, 0, 1); d.model.refresh()
        #expect(d.model.snowShown)                                          // the date waits during the night
        d.clock.now = date(2027, 2, 1, 6, 31); d.model.refresh()
        _ = d.model.confirm(code: "1234")
        d.model.refresh()
        #expect(d.model.shownResult != nil)
        #expect(d.model.snowShown)                                          // ... and while its result is shown
        let v = d.model.townVersion
        d.model.acknowledgeResult()
        #expect(!d.model.snowShown)
        #expect(d.model.townVersion > v)
    }

    @Test func midnightIntoTheSeasonDuringANightWaitsToo() {
        let d = device(at: date(2026, 11, 30, 22, 25))
        d.model.refresh(); d.model.startNight()
        d.clock.now = date(2026, 12, 1, 0, 1); d.model.refresh()
        #expect(!d.model.snowShown)
        d.clock.now = date(2026, 12, 1, 6, 31); d.model.refresh()
        _ = d.model.confirm(code: "1234")
        d.model.refresh()
        #expect(!d.model.snowShown)
        d.model.acknowledgeResult()
        #expect(d.model.snowShown)
    }

    @Test func theSwitchDuringANightAppliesAtOnce() {
        defer { restoreSnowSwitch() }
        let d = device(at: date(2026, 12, 18, 22, 25))
        d.model.refresh(); d.model.startNight()
        #expect(d.model.active != nil && d.model.snowShown)
        d.model.settings.snowInTown = false
        #expect(!d.model.snowShown)
        d.model.settings.snowInTown = true
        #expect(d.model.snowShown)
    }

    @Test func theSinkIsToldBeforeTheTownIsRebuilt() {
        defer { restoreSnowSwitch() }
        let d = device(at: date(2026, 12, 18))
        var told: [(Bool, Int)] = []
        d.model.snowSink = { told.append(($0, d.model.townVersion)) }
        let v = d.model.townVersion
        d.model.settings.snowInTown = false
        #expect(told.count == 1 && told[0].0 == false && told[0].1 == v)
    }

    // MARK: the island and the scene

    @Test func theWinterPaletteIsTheSnowColour() {
        let w = IslandEdge.palette(winter: true), s = IslandEdge.palette(winter: false)
        #expect(UIColor(w.meadow) != UIColor(s.meadow))
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(w.meadow).getRed(&r, green: &g, blue: &b, alpha: &a)
        #expect(Int((r * 255).rounded()) == 0xf4 && Int((g * 255).rounded()) == 0xf8 && Int((b * 255).rounded()) == 0xff)
    }

    @Test func theWinterSceneHasThreeSoilNodesInTheWinterPalette() throws {
        let catalog = try #require(sprites.catalog)
        let k = NightKey("2026-10-01")!
        let results = (0..<10).map { i in
            NightResult(key: k.adding(days: i, calendar: .current), outcome: .complete, buildingId: "l1-house-a-0")
        }
        let snap = TownBuilder.build(results: results, catalog: catalog)
        let render = TownRender.build(snap, catalog: catalog, today: k.adding(days: 10, calendar: .current), calendar: .current)
        func scene(winter: Bool) -> TownScene {
            let view = SKView(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
            let scene = TownScene(size: view.bounds.size)
            scene.imageProvider = { sprites.image(for: $0) }
            scene.cameraDefaults = UserDefaults(suiteName: "winter-\(UUID().uuidString)")!
            scene.winter = winter
            view.presentScene(scene)
            scene.show(render, focus: nil)
            return scene
        }
        let w = scene(winter: true), s = scene(winter: false)
        let wn = w.children.compactMap { $0 as? SKShapeNode }, sn = s.children.compactMap { $0 as? SKShapeNode }
        #expect(wn.count == 3 && sn.count == 3)
        let pal = IslandEdge.palette(winter: true)
        #expect(Set(wn.map(\.fillColor)) == Set([UIColor(pal.meadow), UIColor(pal.leftSoil), UIColor(pal.rightSoil)]))
        #expect(Set(wn.map(\.fillColor)).isDisjoint(with: Set(sn.map(\.fillColor))))
        let sprites1 = w.children.filter { !($0 is SKCameraNode) && !($0 is SKShapeNode) }.count
        #expect(sprites1 == render.sprites.count)
    }

    // MARK: one set in memory (15d fix round)

    @Test func theOtherSetIsDroppedWhenTheLookChanges() {
        let lib = SpriteLibrary(catalog: sprites.catalog, folder: bundleFolders.summer, loadError: nil, snowFolder: bundleFolders.snow)
        let ids = ["l1-house-a-0", "l3-police"]
        lib.snow = true
        lib.prepare(ids: ids, language: .en, snow: true)
        let firstSnow = ids.map { pixels(lib.image(for: $0, language: .en)) }
        #expect(lib.cachedCount(snow: true) == (2, 2))
        lib.snow = true                                                      // the same value drops nothing
        #expect(lib.cachedCount(snow: true) == (2, 2))
        lib.snow = false
        #expect(lib.cachedCount(snow: true) == (0, 0))
        lib.prepare(ids: ids, language: .en, snow: false)
        _ = ids.map { lib.image(for: $0, language: .en) }
        #expect(lib.cachedCount(snow: false) == (2, 2))
        lib.snow = false
        #expect(lib.cachedCount(snow: false) == (2, 2))
        lib.snow = true
        #expect(lib.cachedCount(snow: false) == (0, 0))
        #expect(ids.map { pixels(lib.image(for: $0, language: .en)) } == firstSnow)
    }

    @Test func anExistingTwinIsProbedOnTheDiskOnlyOnce() throws {
        let f = bundleFolders
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("snow-\(UUID().uuidString)")
        try FileManager.default.copyItem(at: f.snow, to: tmp)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let id = "l1-house-a-0"
        let file = try #require(sprites.catalog?[id]).file("sk")
        let lib = SpriteLibrary(catalog: sprites.catalog, folder: f.summer, loadError: nil, snowFolder: tmp)
        lib.snow = true
        #expect(pixels(lib.image(for: id, language: .sk)) == fromDisk(f.snow, file))      // probed, found, remembered
        try FileManager.default.removeItem(at: tmp.appendingPathComponent(file))
        lib.snow = false
        lib.snow = true                                                                    // the caches are gone
        // a second probe would find the file missing and fall back to the summer picture; the remembered answer does not probe
        #expect(lib.image(for: id, language: .sk) == nil)
    }

    // MARK: a relaunch keeps the night's look, and Settings follows it

    func store(_ now: Date) -> (container: ModelContainer, clock: FakeClock, defaults: UserDefaults) {
        let c = try! ModelContainer(for: NightRecord.self, UserProgress.self, CoinSpend.self, ScheduleChange.self,
                                    JokerRecord.self, BoxRecord.self,
                                    configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        return (c, FakeClock(now), UserDefaults(suiteName: "sleephole-winter-\(UUID().uuidString)")!)
    }

    func open(_ s: (container: ModelContainer, clock: FakeClock, defaults: UserDefaults)) -> AppModel {
        var set = AppSettings(); set.wakeCode = "1234"
        let m = AppModel(context: s.container.mainContext, catalog: sprites.catalog, clock: s.clock, settings: set,
                         servicesEnabled: false, defaults: s.defaults, calendar: cal)
        m.sync.firstReadDone = true
        return m
    }

    @Test func aRelaunchAfterTheEdgeKeepsTheLookOfTheDayTheNightStarted() {
        let s = store(date(2027, 1, 31, 22, 25))
        let first = open(s); first.refresh(); first.startNight()
        #expect(first.active != nil && first.snowShown)
        s.clock.now = date(2027, 2, 1, 0, 30)
        let second = open(s)
        #expect(second.active != nil && second.snowShown && second.appliedDateSnow)
        second.refresh()
        #expect(second.snowShown)
        s.clock.now = date(2027, 2, 1, 6, 31)
        let third = open(s); third.refresh()
        _ = third.confirm(code: "1234"); third.refresh()
        #expect(third.shownResult != nil && third.snowShown)
        third.acknowledgeResult()
        #expect(!third.snowShown && !third.appliedDateSnow)
    }

    @Test func aRelaunchAcrossTheStartOfTheSeasonKeepsTheSummerLook() {
        let s = store(date(2026, 11, 30, 22, 25))
        let first = open(s); first.refresh(); first.startNight()
        #expect(first.active != nil && !first.snowShown)
        s.clock.now = date(2026, 12, 1, 0, 30)
        let second = open(s)
        #expect(second.active != nil && !second.snowShown && !second.appliedDateSnow)
        s.clock.now = date(2026, 12, 1, 6, 31)
        let third = open(s); third.refresh()
        _ = third.confirm(code: "1234"); third.refresh()
        #expect(third.shownResult != nil && !third.snowShown)
        third.acknowledgeResult()
        #expect(third.snowShown)
    }

    @Test func anOrdinaryMidnightChangesNothing() {
        for (from, to) in [(date(2026, 12, 17, 23, 55), date(2026, 12, 18, 0, 5)),
                           (date(2026, 12, 31, 23, 55), date(2027, 1, 1, 0, 5)),
                           (date(2026, 7, 10, 23, 55), date(2026, 7, 11, 0, 5))] {
            let d = device(at: from)
            d.model.refresh()
            var calls = 0
            d.model.snowSink = { _ in calls += 1 }
            let v = d.model.townVersion, look = d.model.snowShown
            var t = from
            while t <= to { d.clock.now = t; d.model.refresh(now: t); t = t.addingTimeInterval(60) }
            #expect(calls == 0 && d.model.townVersion == v && d.model.snowShown == look)
        }
    }

    @Test func settingsShowsTheSwitchWhileTheDatePartOfTheLookIsSnowy() {
        defer { restoreSnowSwitch() }
        let on = device(at: date(2026, 12, 18))
        #expect(on.model.appliedDateSnow)
        var off = AppSettings(); off.snowInTown = false
        let hidden = device(at: date(2026, 12, 18), settings: off)
        #expect(hidden.model.appliedDateSnow && !hidden.model.snowShown)           // the section stays: the snow can come back
        #expect(!device(at: date(2026, 7, 1)).model.appliedDateSnow)
        let d = device(at: date(2027, 1, 31, 22, 25))
        d.model.refresh(); d.model.startNight()
        d.clock.now = date(2027, 2, 1, 0, 30); d.model.refresh()
        #expect(d.model.appliedDateSnow)
        d.clock.now = date(2027, 2, 1, 6, 31); d.model.refresh()
        _ = d.model.confirm(code: "1234"); d.model.refresh()
        #expect(d.model.appliedDateSnow)
        d.model.acknowledgeResult()
        #expect(!d.model.appliedDateSnow)
    }

    @Test func theSwitchTravelsToAnotherDevice() throws {
        defer { restoreSnowSwitch() }
        let a = device(at: date(2026, 12, 18))
        let b = device(at: date(2026, 12, 18))
        a.model.settings.snowInTown = false
        #expect(a.model.settings.changedAt != nil)
        #expect(b.model.snowShown)
        #expect(try b.model.mergeSync([a.model.makeSyncFile()]))
        #expect(b.model.settings.snowInTown == false)
        #expect(!b.model.snowShown)
    }
}
