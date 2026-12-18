import SleepCore
import SpriteKit
import UIKit

/// SpriteKit town (plan §7.2). Pure view of a `TownRenderModel`; camera with SimCity-style smooth
/// scrolling (pan with inertia, pinch zoom around the fingers, double-tap zoom), clamped to the town.
final class TownScene: SKScene {
    private(set) var model: TownRenderModel?
    private let cameraNode = SKCameraNode()
    private var textures: [String: SKTexture] = [:]
    /// The winter look (15d): the island's palette. The sprites themselves come from the providers (the library's set).
    var winter = false
    private var velocity = CGVector.zero
    private var lastUpdate: TimeInterval = 0
    var imageProvider: ((String) -> UIImage?)?
    /// Textures prepared in the background (13p); a miss falls back to `imageProvider`.
    var textureProvider: ((String) -> SKTexture?)?
    /// Each building's drawn rect in scene space, built once per `show` (13p): VoiceOver asks for every frame on every query.
    private var buildingRects: [Int: SceneRect] = [:]
    /// Replaceable so that tests can make the glide a jump.
    var reduceMotion: () -> Bool = { UIAccessibility.isReduceMotionEnabled }

    static let minScale: CGFloat = 0.6      // camera scale: smaller = closer
    static let maxScale: CGFloat = 10
    private var needsFit = true
    /// The remembered camera (B30): per device, in `UserDefaults` – never in the sync file or the backup.
    var cameraDefaults: UserDefaults = .standard
    static let cameraKey = "townCamera.v1"
    private var camera0: TownCamera?
    /// A glide to the newest building waiting for the first fit.
    private var pendingGlide: ScenePoint?
    private var wasMoving = false
    /// L7 (13p): a static town is not redrawn 60 times a second. The view is paused once the camera has been at rest for
    /// `idleFramesBeforePause` frames and woken by anything that moves it or changes the content.
    var idlePauseEnabled = true
    static let idleFramesBeforePause = 45
    private var idleFrames = 0
    /// The view is stopped from outside (another tab, the rest screen, the app not active): `wake()` then keeps it stopped.
    var suspended = false {
        didSet {
            if suspended { view?.isPaused = true } else if oldValue { wake() }
        }
    }
    /// Dev aid for screenshots (`-townFit`): the whole town is always fitted, uncapped, and refitted when the view is sized.
    static let townFit = DevArgs.list.contains("-townFit")

    override init(size: CGSize) {
        super.init(size: size)
        scaleMode = .resizeFill
        anchorPoint = CGPoint(x: 0.5, y: 0.5)
        backgroundColor = .clear                // the town floats on the living sky (phase UI)
        addChild(cameraNode)
        camera = cameraNode
        cameraNode.setScale(2.2)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: content

    /// `newest` = the id of the town's newest building (its night key): the camera glides to `focus` once per new one.
    func show(_ model: TownRenderModel, focus: ScenePoint?, newest: String? = nil) {
        let firstShow = self.model == nil
        wake()
        self.model = model
        buildingRects = Self.sceneRects(of: model)
        children.filter { $0 !== cameraNode }.forEach { $0.removeFromParent() }
        for s in model.sprites {
            guard let texture = texture(for: s.spriteId) else { continue }
            let node: SKNode
            let sprite = SKSpriteNode(texture: texture, size: CGSize(width: s.size[0], height: s.size[1]))
            sprite.anchorPoint = CGPoint(x: s.anchor[0], y: s.anchor[1])
            if s.reveal < 1 {
                // unfinished: show only the lowest part of the building
                let crop = SKCropNode()
                let mask = SKSpriteNode(color: .white, size: CGSize(width: s.size[0], height: s.size[1] * s.reveal))
                mask.anchorPoint = CGPoint(x: s.anchor[0], y: (s.anchor[1] * s.size[1]) / (s.size[1] * s.reveal))
                crop.maskNode = mask
                crop.addChild(sprite)
                node = crop
            } else {
                node = sprite
            }
            node.position = CGPoint(x: s.position.x, y: s.position.y)
            node.zPosition = CGFloat(s.zPosition)
            addChild(node)
        }
        addSoilEdge(model)
        if firstShow {
            camera0 = Self.townFit ? nil : loadCamera()
            if var saved = camera0 {
                let r = saved.restored(in: model.bounds, minScale: Double(Self.minScale), maxScale: Double(Self.maxScale))
                cameraNode.setScale(CGFloat(r.scale))
                cameraNode.position = CGPoint(x: r.x, y: r.y)
                needsFit = false
                if saved.noteNewest(newest), let focus { glide(to: focus) }
                camera0 = saved
            } else {
                needsFit = true
                var fresh = TownCamera(scale: 2.2, x: 0, y: 0)
                _ = fresh.noteNewest(newest)
                camera0 = fresh
                fitIfPossible()
            }
            clampCamera()
            saveCamera()
            return
        }
        var c = camera0 ?? TownCamera(scale: Double(cameraNode.xScale), x: 0, y: 0)
        if c.noteNewest(newest), let focus { glide(to: focus) }
        camera0 = c
        saveCamera()
        clampCamera()
    }

    /// The brown soil under the town's ground diamond – the town is a floating island on the sky (phase UI).
    private func addSoilEdge(_ model: TownRenderModel) {
        let d = TownRender.groundDiamond(model.sprites)
        let depth = 180.0
        let palette = IslandEdge.palette(winter: winter)
        func p(_ s: ScenePoint, down: Double = 0) -> CGPoint { CGPoint(x: s.x, y: s.y - down) }
        let faces: [([CGPoint], UIColor)] = [
            // meadow under the tiles: no sky shines through the seams between road and grass sprites
            ([p(d.top), p(d.right), p(d.bottom), p(d.left)], UIColor(palette.meadow)),
            ([p(d.left), p(d.bottom), p(d.bottom, down: depth), p(d.left, down: depth * 0.55)], UIColor(palette.leftSoil)),
            ([p(d.bottom), p(d.right), p(d.right, down: depth * 0.55), p(d.bottom, down: depth)], UIColor(palette.rightSoil)),
        ]
        for (points, color) in faces {
            let path = CGMutablePath()
            path.addLines(between: points)
            path.closeSubpath()
            let node = SKShapeNode(path: path)
            node.fillColor = color
            node.strokeColor = color
            node.zPosition = -2_000_000
            node.lineWidth = 2
            addChild(node)
        }
    }

    /// First look: the whole town fits on screen (capped so a big town is not microscopic).
    private func fitIfPossible() {
        guard needsFit, let model, size.width > 10, size.height > 10 else { return }
        needsFit = false
        let fit = max(model.bounds.width / size.width, model.bounds.height / (size.height * 0.8)) * 1.05
        cameraNode.setScale(Self.townFit ? fit * 0.62 : min(max(fit, 1.4), 4.5))
        cameraNode.position = CGPoint(x: model.bounds.mid.x, y: model.bounds.mid.y)
        saveCamera()
        if let focus = pendingGlide { pendingGlide = nil; glide(to: focus) }
    }

    // MARK: remembered camera and the glide (B30)

    private func loadCamera() -> TownCamera? {
        cameraDefaults.data(forKey: Self.cameraKey).flatMap { try? JSONDecoder().decode(TownCamera.self, from: $0) }
    }

    /// Saved when the camera comes to rest (end of a pan / its inertia, a pinch, a double-tap zoom, a glide) and
    /// when the scene goes away.
    func saveCamera() {
        guard !Self.townFit, model != nil, !needsFit else { return }
        var c = camera0 ?? TownCamera(scale: 0, x: 0, y: 0)
        c.scale = Double(cameraNode.xScale)
        c.x = Double(cameraNode.position.x)
        c.y = Double(cameraNode.position.y)
        camera0 = c
        if let data = try? JSONEncoder().encode(c) { cameraDefaults.set(data, forKey: Self.cameraKey) }
    }

    /// Glides to the newest building keeping the scale; a touch stops it. Reduce Motion: a jump.
    private func glide(to focus: ScenePoint, lift: Double = 120) {
        wake()
        if needsFit { pendingGlide = focus; return }       // the first fit has not happened yet
        let target = TownRender.clamp(ScenePoint(x: focus.x, y: focus.y + lift), to: model?.bounds ?? SceneRect(minX: focus.x, minY: focus.y, maxX: focus.x, maxY: focus.y))
        let point = CGPoint(x: target.x, y: target.y)
        if reduceMotion() {
            cameraNode.position = point
            clampCamera()
            saveCamera()
            return
        }
        let move = SKAction.move(to: point, duration: Motion.t(0.6))
        move.timingMode = .easeInEaseOut
        cameraNode.run(.sequence([move, .run { [weak self] in
            self?.clampCamera()
            self?.saveCamera()
        }]), withKey: "glide")
    }

    /// A touch takes the camera back from a running glide.
    private func stopGlide() {
        pendingGlide = nil
        cameraNode.removeAction(forKey: "glide")
    }

    /// Draws again (13p): called by everything that moves the camera or changes what is shown.
    func wake() {
        idleFrames = 0
        if !suspended, let view, view.isPaused { view.isPaused = false }
    }

    override func didChangeSize(_ oldSize: CGSize) {
        super.didChangeSize(oldSize)
        wake()
        if Self.townFit { needsFit = true }
        fitIfPossible()
    }

    /// The rect of a building's sprites in scene space (the unfinished ones only as high as they are shown), nil if it has none.
    func sceneRect(ofBuilding index: Int) -> SceneRect? { buildingRects[index] }

    /// All buildings' rects in one pass over the sprites.
    static func sceneRects(of model: TownRenderModel) -> [Int: SceneRect] {
        var rects: [Int: SceneRect] = [:]
        for s in model.sprites {
            guard let i = s.buildingIndex else { continue }
            let f = shownFrame(s)
            rects[i] = rects[i].map { $0.union(f) } ?? f
        }
        return rects
    }

    /// The reference: the same rect by scanning every sprite (what the accessibility tree did before 13p).
    static func sceneRectByScan(ofBuilding index: Int, in model: TownRenderModel) -> SceneRect? {
        var rect: SceneRect?
        for s in model.sprites where s.buildingIndex == index {
            let f = shownFrame(s)
            rect = rect.map { $0.union(f) } ?? f
        }
        return rect
    }

    private static func shownFrame(_ s: SpriteInstance) -> SceneRect {
        var f = s.frame
        if s.reveal < 1 { f.maxY = f.minY + (f.maxY - f.minY) * s.reveal }
        return f
    }

    private func texture(for id: String) -> SKTexture? {
        if let t = textures[id] { return t }
        if let t = textureProvider?(id) {
            textures[id] = t
            return t
        }
        guard let image = imageProvider?(id) else { return nil }
        let t = SKTexture(image: image)
        textures[id] = t
        return t
    }

    // MARK: camera

    func pan(by translation: CGPoint) {
        wake()
        stopGlide()
        velocity = .zero
        cameraNode.position.x -= translation.x * cameraNode.xScale
        cameraNode.position.y += translation.y * cameraNode.yScale
        clampCamera()
    }

    /// VoiceOver's three-finger scroll: moves like a finger drag by `translation` (view points). False = the camera did
    /// not move (already at that edge).
    func scrollForAccessibility(by translation: CGPoint) -> Bool {
        let before = cameraNode.position
        pan(by: translation)
        let moved = abs(cameraNode.position.x - before.x) > 0.01 || abs(cameraNode.position.y - before.y) > 0.01
        if moved { saveCamera() }
        return moved
    }

    /// VoiceOver focus on a building outside the view: the camera centres it (a glide; Reduce Motion: a jump).
    func bringIntoView(viewFrame: CGRect) {
        let c = convertPoint(fromView: CGPoint(x: viewFrame.midX, y: viewFrame.midY))
        glide(to: ScenePoint(x: c.x, y: c.y), lift: 0)
    }

    func fling(velocity v: CGPoint) {
        wake()
        velocity = CGVector(dx: -v.x * cameraNode.xScale, dy: v.y * cameraNode.yScale)
        wasMoving = abs(velocity.dx) + abs(velocity.dy) > 5
        if !wasMoving { saveCamera() }                  // otherwise `update` saves when the inertia dies out
    }

    /// Zoom by `factor` keeping the scene point under `viewPoint` fixed.
    func zoom(by factor: CGFloat, at viewPoint: CGPoint, in view: SKView) {
        wake()
        stopGlide()
        let before = convertPoint(fromView: viewPoint)
        let newScale = min(Self.maxScale, max(Self.minScale, cameraNode.xScale / factor))
        cameraNode.setScale(newScale)
        let after = convertPoint(fromView: viewPoint)
        cameraNode.position.x += before.x - after.x
        cameraNode.position.y += before.y - after.y
        clampCamera()
    }

    func animateZoom(in viewPoint: CGPoint, view: SKView) {
        wake()
        stopGlide()
        let target = cameraNode.xScale > 1.2 ? cameraNode.xScale / 2 : 2.2
        let p = convertPoint(fromView: viewPoint)
        let d: TimeInterval = UIAccessibility.isReduceMotionEnabled ? 0 : 0.3        // Reduce Motion: straight to the end state
        cameraNode.run(.sequence([.group([.scale(to: target, duration: d), .move(to: p, duration: d)]),
                                  .run { [weak self] in
            self?.clampCamera()
            self?.saveCamera()
        }]), withKey: "glide")
    }

    override func update(_ currentTime: TimeInterval) {
        let dt = lastUpdate == 0 ? 1.0 / 60 : min(0.05, currentTime - lastUpdate)
        lastUpdate = currentTime
        guard abs(velocity.dx) + abs(velocity.dy) > 5 else {
            velocity = .zero
            if wasMoving { wasMoving = false; saveCamera() }
            if cameraNode.hasActions() || needsFit || pendingGlide != nil { idleFrames = 0 } else { idleFrames += 1 }
            if idlePauseEnabled, idleFrames > Self.idleFramesBeforePause { view?.isPaused = true }
            return
        }
        idleFrames = 0
        cameraNode.position.x += velocity.dx * dt
        cameraNode.position.y += velocity.dy * dt
        let decay = pow(0.04, dt)                  // smooth deceleration (≈ 1 s)
        velocity.dx *= decay
        velocity.dy *= decay
        clampCamera()
    }

    private func clampCamera() {
        guard let b = model?.bounds else { return }
        let p = TownRender.clamp(ScenePoint(x: cameraNode.position.x, y: cameraNode.position.y), to: b)
        if p.x != cameraNode.position.x { velocity.dx = 0 }
        if p.y != cameraNode.position.y { velocity.dy = 0 }
        cameraNode.position = CGPoint(x: p.x, y: p.y)
    }

    // MARK: tap

    /// The building index at a view point, using the sprite's alpha channel for precision.
    func building(atView viewPoint: CGPoint) -> Int? {
        guard let model else { return nil }
        let p = convertPoint(fromView: viewPoint)
        let sp = ScenePoint(x: p.x, y: p.y)
        for c in TownRender.buildingCandidates(at: sp, in: model) {
            guard let image = imageProvider?(c.spriteId) else { continue }
            let px = TownRender.pixel(of: sp, in: c)
            if image.alpha(atX: px.x, y: px.y) > 0.1 { return c.buildingIndex }
        }
        return nil
    }
}

extension UIImage {
    /// Alpha (0…1) of the pixel at (x, y) from the top-left, 0 when outside.
    func alpha(atX x: Int, y: Int) -> CGFloat {
        guard let cg = cgImage, x >= 0, y >= 0, x < cg.width, y < cg.height else { return 0 }
        var pixel: [UInt8] = [0, 0, 0, 0]
        guard let ctx = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return 0 }
        ctx.draw(cg, in: CGRect(x: -x, y: y - cg.height + 1, width: cg.width, height: cg.height))
        return CGFloat(pixel[3]) / 255
    }
}
