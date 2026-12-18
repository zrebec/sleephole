import Foundation
import SleepCore
import SwiftUI
import Testing
import UIKit
@testable import SleepHole

/// Build 15, step 15d2: tonight's construction site is never snowy, the finished building is.
@MainActor @Suite(.serialized) struct SiteWithoutSnowTests {
    let sprites = SpriteLibrary.loadFromBundle()

    init() { AudioKeeper.muted = true; Lang.current = .en }

    func pixels(_ image: UIImage?) -> Data? { image?.pngData() }

    /// A building, its plate, its scaffold and a crane frame – everything the site draws from the library.
    var siteIds: [String] {
        let b = "l1-house-a-0"
        let fp = sprites.catalog?[b]?.footprintKey ?? "1"
        guard let c = sprites.catalog else { return [b] }
        return [b, c.overlayId("o-site", footprintKey: fp), c.overlayId("o-scaffold", footprintKey: fp), "o-crane-00", "o-crane-07"]
    }

    @Test func theSiteTakesTheSummerPictures() {
        defer { sprites.snow = false }
        sprites.snow = true
        var differing = 0
        for id in siteIds {
            let summer = pixels(sprites.image(for: id, language: .en, snow: false))
            let snowy = pixels(sprites.image(for: id, language: .en, snow: true))
            #expect(summer != nil)
            #expect(pixels(ConstructionSite.summerImage(sprites, id)) == summer)
            if snowy != summer { differing += 1; #expect(pixels(ConstructionSite.summerImage(sprites, id)) != snowy) }
        }
        #expect(differing >= 1)          // the check can fail: at least the building has a different snowy twin
        #expect(pixels(sprites.image(for: siteIds[0], language: .en)) == pixels(sprites.image(for: siteIds[0], language: .en, snow: true)))
    }

    @Test func theSiteKeepsItsPicturesAfterTheSwitchToggles() {
        defer { sprites.snow = false }
        for flag in [true, false, true, false, true] {
            sprites.snow = flag
            for id in siteIds { #expect(ConstructionSite.summerImage(sprites, id) != nil) }
        }
    }

    /// What the site's building and plate draw: BuildingImage(snow: false) must be the summer picture, nil must follow the library.
    @Test func theBuildingImagePicksTheSummerOrFollowsTheLibrary() {
        defer { sprites.snow = false }
        sprites.snow = true
        let id = siteIds[0]
        let summer = pixels(sprites.image(for: id, language: .en, snow: false))
        let snowy = pixels(sprites.image(for: id, language: .en, snow: true))
        #expect(summer != snowy)
        #expect(pixels(BuildingImage.pick(sprites, id, snow: false)) == summer)
        #expect(pixels(BuildingImage.pick(sprites, id, snow: nil)) == snowy)      // the result, the Town tab, ... stay snowy
        sprites.snow = false
        #expect(pixels(BuildingImage.pick(sprites, id, snow: nil)) == summer)
    }

    /// The whole site, drawn: the stage (top 250 pt: crane, plate, building, scaffold) is the same with the snow showing and not.
    @Test(arguments: [("l1-house-a-0", 0.0), ("l1-house-a-0", 0.4), ("l3-police", 0.4), ("l4-sky-d-0", 0.9)])
    func theDrawnStageIsSummerWhileTheSnowShows(_ c: (String, Double)) {
        defer { sprites.snow = false }
        func stage(snow: Bool) -> Data? {
            sprites.snow = snow
            let r = ImageRenderer(content: ConstructionSite(buildingId: c.0, progress: c.1, resting: true).environment(sprites))
            r.scale = 1
            guard let img = r.uiImage, let cg = img.cgImage?.cropping(to: CGRect(x: 0, y: 0, width: cg0(img), height: 250)) else { return nil }
            return UIImage(cgImage: cg).pngData()
        }
        func cg0(_ i: UIImage) -> Int { i.cgImage?.width ?? 0 }
        let snowy = stage(snow: true), summer = stage(snow: false)
        #expect(snowy != nil)
        #expect(snowy == summer)
    }

    /// The renderer can see the snow at all (so the test above can fail): a finished building differs between the sets.
    @Test func theRendererSeesTheSnowOnAFinishedBuilding() {
        defer { sprites.snow = false }
        func shot(snow: Bool) -> Data? {
            sprites.snow = snow
            let r = ImageRenderer(content: BuildingImage(id: "l1-house-a-0").environment(sprites)); r.scale = 1
            return r.uiImage?.pngData()
        }
        #expect(shot(snow: true) != shot(snow: false))
    }
}
