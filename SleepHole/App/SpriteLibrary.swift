import Observation
import SleepCore
import SpriteKit
import UIKit

/// Loads `sprites/catalog.json` from the app bundle and hands out sprite images.
@Observable
final class SpriteLibrary: @unchecked Sendable {     // the caches are guarded by `lock` (13p: filled off the main thread)
    let catalog: Catalog?
    let loadError: String?
    private let folder: URL?
    /// `sprites-snow/` beside the summer folder (build 15): the snowy twin of every file, same relative path. nil = no snow.
    private let snowFolder: URL?

    init(catalog: Catalog?, folder: URL?, loadError: String?, snowFolder: URL? = nil) {
        self.catalog = catalog
        self.folder = folder
        self.loadError = loadError
        self.snowFolder = snowFolder
    }

    static func loadFromBundle(_ bundle: Bundle = .main) -> SpriteLibrary {
        guard let url = bundle.url(forResource: "catalog", withExtension: "json", subdirectory: "sprites") else {
            return SpriteLibrary(catalog: nil, folder: nil, loadError: L("sprites/catalog.json is missing from the app bundle"))
        }
        do {
            let catalog = try Catalog(jsonData: Data(contentsOf: url))
            // a missing snow folder is no error: then there is no snow
            let snow = bundle.url(forResource: "sprites-snow", withExtension: nil)
            return SpriteLibrary(catalog: catalog, folder: url.deletingLastPathComponent(), loadError: nil, snowFolder: snow)
        } catch {
            return SpriteLibrary(catalog: nil, folder: nil, loadError: L("The catalog can't be loaded: \(String(describing: error))"))
        }
    }

    @ObservationIgnored private var cache: [String: UIImage] = [:]
    @ObservationIgnored private var textureCache: [String: SKTexture] = [:]
    /// Snow files known to be missing on disk (a twin that is not there gives the summer picture; the disk is probed once).
    @ObservationIgnored private var missingTwins: Set<String> = []
    /// Snow files known to exist (probed once, never again).
    @ObservationIgnored private var presentTwins: Set<String> = []
    @ObservationIgnored private var snowFlag = false
    /// Counts the switches of `snow`; a `prepare` that started before a switch drops its results (F4).
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private let lock = NSLock()

    /// Which set `image(for:)` and `texture(for:)` hand out: the snowy twins (true) or the summer sprites. Set on the main actor.
    /// Changing it drops the OTHER set from memory (one set at a time; coming back reads the files again).
    var snow: Bool {
        get { locked { snowFlag } }
        set {
            locked {
                guard snowFlag != newValue else { return }
                snowFlag = newValue
                generation += 1
                // turning the snow on drops the summer keys (no "snow/" prefix), turning it off drops the snow keys
                let drop: (String) -> Bool = { $0.hasPrefix("snow/") != newValue }
                cache = cache.filter { !drop($0.key) }
                textureCache = textureCache.filter { !drop($0.key) }
            }
        }
    }

    /// How many entries of a set are in memory (the key prefix tells the set). For the tests.
    func cachedCount(snow: Bool) -> (images: Int, textures: Int) {
        locked {
            (cache.keys.filter { $0.hasPrefix("snow/") == snow }.count,
             textureCache.keys.filter { $0.hasPrefix("snow/") == snow }.count)
        }
    }

    /// The cache key and the path of a sprite file in a set. A snow file that is missing falls back to the summer one.
    /// The disk is probed once per snow file (the answer is remembered either way).
    private func location(of file: String, snow: Bool) -> (key: String, path: String)? {
        guard let folder else { return nil }
        if snow, let snowFolder {
            let known = locked { (present: presentTwins.contains(file), missing: missingTwins.contains(file)) }
            if known.present { return ("snow/" + file, snowFolder.appendingPathComponent(file).path) }
            if !known.missing {
                let path = snowFolder.appendingPathComponent(file).path
                if FileManager.default.fileExists(atPath: path) {
                    locked { _ = presentTwins.insert(file) }
                    return ("snow/" + file, path)
                }
                locked { _ = missingTwins.insert(file) }
            }
        }
        return (file, folder.appendingPathComponent(file).path)
    }

    /// The sprite in the current UI language (buildings with a painted sign have an English variant).
    func image(for id: String) -> UIImage? { image(for: id, language: Lang.current) }

    func image(for id: String, language: AppLanguage) -> UIImage? { image(for: id, language: language, snow: snow) }

    func image(for id: String, language: AppLanguage, snow: Bool) -> UIImage? {
        guard let entry = catalog?[id], let place = location(of: entry.file(language.rawValue), snow: snow) else { return nil }
        if let cached = locked({ cache[place.key] }) { return cached }
        guard let image = UIImage(contentsOfFile: place.path) else { return nil }
        locked { cache[place.key] = image }
        return image
    }

    /// The texture prepared by `prepare` – nil when it is not ready yet (the caller then builds it from `image(for:)`).
    func texture(for id: String) -> SKTexture? { texture(for: id, language: Lang.current) }

    func texture(for id: String, language: AppLanguage) -> SKTexture? { texture(for: id, language: language, snow: snow) }

    func texture(for id: String, language: AppLanguage, snow: Bool) -> SKTexture? {
        guard let file = catalog?[id]?.file(language.rawValue), let place = location(of: file, snow: snow) else { return nil }
        return locked { textureCache[place.key] }
    }

    /// Decodes the sprites' files and builds their textures (13p). Meant for a background thread: the first visit of the
    /// Town or Stats then finds everything ready instead of decoding PNGs on the main thread. Safe to call repeatedly.
    /// `snow` is a parameter (not the flag): this runs off the main thread.
    func prepare(ids: [String], language: AppLanguage, snow: Bool = false) {
        var fresh: [SKTexture] = []
        let startGeneration = locked { generation }
        for id in ids {
            guard let file = catalog?[id]?.file(language.rawValue), let place = location(of: file, snow: snow) else { continue }
            if locked({ textureCache[place.key] != nil }) { continue }
            let loaded = locked { cache[place.key] }
            guard let raw = loaded ?? UIImage(contentsOfFile: place.path) else { continue }
            let image = raw.preparingForDisplay() ?? raw          // forces the PNG decode here, not on first draw
            let texture = SKTexture(image: image)
            // the set was switched while this ran (the `snow` setter dropped the old one): keep nothing of it in memory
            let kept = locked { () -> Bool in
                guard generation == startGeneration else { return false }
                cache[place.key] = image; textureCache[place.key] = texture
                return true
            }
            if !kept { return }
            fresh.append(texture)
        }
        if !fresh.isEmpty { SKTexture.preload(fresh) {} }
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }
}
