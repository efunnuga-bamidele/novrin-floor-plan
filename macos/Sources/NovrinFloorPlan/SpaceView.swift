import AppKit
import FloorCore
import SceneKit
import SwiftUI

/// Gives the window a hand on the view.
@MainActor final class SpaceHolder { weak var view: SpaceView? }

struct SpaceFrame: NSViewRepresentable {
    let model: PlanModel
    let holder: SpaceHolder
    let allFloors: Bool, walks: Bool
    func makeNSView(context: Context) -> SpaceView { let v = SpaceView(model); holder.view = v; v.set(allFloors: allFloors, walks: walks); return v }
    func updateNSView(_ v: SpaceView, context: Context) { holder.view = v; v.set(allFloors: allFloors, walks: walks) }
}

/// The plan as bodies, to look at from outside or to walk through. In SceneKit y goes up here and z is the y of the plan; metres.
final class SpaceView: SCNView {
    let model: PlanModel
    private let bodies = SCNNode(), ceilings = SCNNode(), eye = SCNNode()
    private var making: Task<Void, Never>?
    private(set) var isMade = false
    private var allFloors = false
    private(set) var walks = false
    /// Looking from outside: the point in the middle, how far, and from where.
    private var aim = SIMD3(0.0, 0, 0), far = 12.0, turn = 0.6, tilt = 0.9
    /// Walking: where one stands and looks.
    private(set) var place = V.zero, look = 0.0, nod = 0.0
    private var keys: Set<UInt16> = [], walker: Timer?, before = Date()
    private var isFitted = false

    init(_ model: PlanModel) {
        self.model = model
        super.init(frame: .zero, options: nil)
        let s = SCNScene()
        s.rootNode.addChildNode(bodies)
        s.rootNode.addChildNode(ceilings)
        eye.camera = SCNCamera()
        eye.camera!.zNear = 0.05
        eye.camera!.zFar = 3000
        eye.camera!.fieldOfView = 55
        s.rootNode.addChildNode(eye)
        func light(_ t: SCNLight.LightType, _ power: Double, _ x: Double = 0, _ y: Double = 0) { let n = SCNNode(); n.light = SCNLight(); n.light!.type = t; n.light!.intensity = power; n.eulerAngles = SCNVector3(x, y, 0); s.rootNode.addChildNode(n) }
        light(.ambient, 520); light(.directional, 430, -1.05, 0.7); light(.directional, 170, -0.6, -2.3)
        scene = s
        pointOfView = eye
        antialiasingMode = .multisampling4X
        rendersContinuously = false
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("3D view of the plan")
        watch()
        make()
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func watch() {
        withObservationTracking { _ = (model.revision, model.floorID, model.isLight, model.showsThings, model.showsElectric) } onChange: { [weak self] in Task { @MainActor in self?.make(); self?.watch() } }
    }
    func set(allFloors: Bool, walks: Bool) {
        if walks != self.walks {
            self.walks = walks
            keys = []
            ceilings.isHidden = !walks
            if walks { stand() }
            aimEye()
        }
        if allFloors != self.allFloors { self.allFloors = allFloors; make() }
    }

    // MARK: Bodies

    private struct Part: Sendable { let mesh: Mesh, floors: [(loops: [[V]], colour: UInt32)], up: Double }
    private var shownFloors: [(Floor, FloorShape, Double)] {
        var up = 0.0, all: [(Floor, FloorShape, Double)] = []
        for f in model.project.floors {
            if allFloors || f.id == model.floorID { all.append((f, model.shapes[f.id] ?? FloorShape(f), allFloors ? up : 0)) }
            if f.id == model.floorID { break }
            up += f.height + 250
        }
        return all
    }
    private func make() {
        making?.cancel()
        isMade = false
        let all = shownFloors, things = model.showsThings, electric = model.showsElectric
        // A plain sky
        backgroundColor = NSColor(cgColor: Look.colour(model.isLight ? 0xD5E2EA : 0x33414D)) ?? .darkGray
        making = Task { [weak self] in
            let parts = await Task.detached(priority: .userInitiated) {
                all.map { f, s, up -> Part in
                    var shown = f
                    if !things { shown.things.removeAll { !$0.isElectric } }
                    return Part(mesh: Space.walls(f, s) + Space.leaves(f) + Space.things(shown, electric: electric), floors: s.rooms.map { a in (a.loops, f.room(of: a).flatMap { UInt32($0.colour, radix: 16) } ?? 0xE7DFD2) }, up: up)
                }
            }.value
            guard !Task.isCancelled, let self else { return }
            (bodies.childNodes + ceilings.childNodes).forEach { $0.removeFromParentNode() }
            for p in parts {
                let n = SCNNode()
                n.position = SCNVector3(0, p.up / 1000, 0)
                if let g = Self.geometry(p.mesh) { n.addChildNode(SCNNode(geometry: g)) }
                for f in p.floors { n.addChildNode(Self.flat(f.loops, f.colour)) }
                bodies.addChildNode(n)
            }
            // Over the one who walks; from outside one looks in from above
            if let (f, s, up) = all.last { for r in s.rooms { let n = Self.flat(r.loops, 0xF4F1EA); n.position.y = (up + f.height) / 1000; ceilings.addChildNode(n) } }
            ceilings.isHidden = !walks
            isMade = true
            if !isFitted { fit(); if walks { stand(); aimEye() } }
            needsDisplay = true
        }
    }
    private static func paint(_ colour: NSColor) -> SCNMaterial { let m = SCNMaterial(); m.lightingModel = .lambert; m.diffuse.contents = colour; m.isDoubleSided = true; return m }
    private static func geometry(_ m: Mesh) -> SCNGeometry? {
        guard !m.isEmpty else { return nil }
        let c = m.corners
        let points = SCNGeometrySource(vertices: c.map { SCNVector3(CGFloat($0.x) / 1000, CGFloat($0.z) / 1000, CGFloat($0.y) / 1000) }), normals = SCNGeometrySource(normals: c.map { SCNVector3(CGFloat($0.nx), CGFloat($0.nz), CGFloat($0.ny)) })
        // Colours at corners are taken as linear light
        func linear(_ v: UInt32) -> Float { let x = Float(v & 255) / 255; return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        var tones = [Float]()
        tones.reserveCapacity(c.count * 4)
        for q in c { tones.append(linear(q.colour >> 16)); tones.append(linear(q.colour >> 8)); tones.append(linear(q.colour)); tones.append(1) }
        let data = tones.withUnsafeBufferPointer { Data(buffer: $0) }
        // Fewer colours than corners, and nothing at all is shown
        assert(data.count == c.count * 16)
        let colours = SCNGeometrySource(data: data, semantic: .color, vectorCount: c.count, usesFloatComponents: true, componentsPerVector: 4, bytesPerComponent: MemoryLayout<Float>.size, dataOffset: 0, dataStride: 16)
        assert(colours.vectorCount == c.count)
        let g = SCNGeometry(sources: [points, normals, colours], elements: [SCNGeometryElement(indices: (0..<UInt32(c.count)).map { $0 }, primitiveType: .triangles)])
        g.materials = [paint(.white)]
        return g
    }
    private static func flat(_ loops: [[V]], _ colour: UInt32) -> SCNNode {
        let p = NSBezierPath()
        p.windingRule = .evenOdd
        // Drawn upright, then laid down
        for l in loops { for (i, q) in l.enumerated() { let c = CGPoint(x: q.x / 1000, y: -q.y / 1000); if i == 0 { p.move(to: c) } else { p.line(to: c) } }; p.close() }
        let g = SCNShape(path: p, extrusionDepth: 0)
        g.materials = [paint(NSColor(cgColor: Look.colour(colour)) ?? .white)]
        let n = SCNNode(geometry: g)
        n.eulerAngles.x = -.pi / 2
        n.position.y = 0.002
        return n
    }

    // MARK: Looking

    func fit() {
        var b = CGRect.null, top = 2500.0
        for (f, s, up) in shownFloors { let x = Geo.box(s.walls.values.flatMap(\.outline) + f.things.flatMap(\.corners)); if !x.isNull { b = b.union(x) }; top = max(top, up + f.height) }
        if b.isNull { b = CGRect(x: 0, y: 0, width: 5000, height: 5000) }
        isFitted = !b.isNull
        aim = SIMD3(b.midX / 1000, top / 2000, b.midY / 1000)
        far = max(4, hypot(hypot(b.width, b.height), top) / 1000 * 1.22)
        (turn, tilt) = (0.5, 0.95)
        if walks { stand() }
        aimEye()
    }
    /// Begins inside a door, or in the middle of the largest room, looking along its longer way.
    private func stand() {
        let f = model.floor, s = model.shape
        guard let r = s.rooms.max(by: { $0.area < $1.area }) else { let b = Geo.box(f.walls.flatMap { [$0.a, $0.b] }); place = b.isNull ? .zero : V(b.midX, b.midY); return }
        let b = Geo.box(r.outer), m = f.room(of: r)?.at ?? r.middle
        place = m
        let wide = b.width > b.height
        // To the farther end
        look = wide ? (b.maxX - m.x > m.x - b.minX ? 0 : 180) : (b.maxY - m.y > m.y - b.minY ? 90 : 270)
        nod = -0.08
        let back = V.direction(look) * -1
        // A few steps back, still in the room
        for d in stride(from: 3000.0, through: 200, by: -200) { let q = m + back * d; if r.contains(q), !r.loops.contains(where: { l in l.indices.contains { Geo.distance(q, l[$0], l[($0 + 1) % l.count]) < 250 } }) { place = q; break } }
    }
    private func aimEye() {
        if walks {
            let up = allFloors ? shownFloors.last?.2 ?? 0 : 0
            eye.position = SCNVector3(place.x / 1000, (1600 + up) / 1000, place.y / 1000)
            // Without a turn the camera looks along −z, that is up in the plan: 270°
            eye.eulerAngles = SCNVector3(nod, -(look + 90) * .pi / 180, 0)
            eye.camera!.fieldOfView = 68
        } else {
            let d = SIMD3(cos(tilt) * sin(turn), sin(tilt), cos(tilt) * cos(turn)) * far, p = aim + d
            eye.position = SCNVector3(p.x, p.y, p.z)
            eye.eulerAngles = SCNVector3(-tilt, turn, 0)
            eye.camera!.fieldOfView = 45
        }
        needsDisplay = true
    }
    func zoom(_ k: Double) { if walks { step(k < 1 ? 500 : -500, 0) } else { far = min(1500, max(0.5, far * k)); aimEye() } }
    private func step(_ ahead: Double, _ aside: Double) {
        let u = V.direction(look), p = place + u * ahead + u.right * aside
        // Not further away than one could find back from
        let b = Geo.box(model.floor.walls.flatMap { [$0.a, $0.b] }).insetBy(dx: -30_000, dy: -30_000)
        if b.isNull || b.contains(p.point) { place = p }
        aimEye()
    }

    override var acceptsFirstResponder: Bool { true }
    override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(self) }
    override func mouseDragged(with e: NSEvent) { if e.modifierFlags.contains(.option) { shift(e.deltaX, e.deltaY) } else { swing(e.deltaX, e.deltaY) } }
    override func rightMouseDown(with e: NSEvent) {}
    override func rightMouseDragged(with e: NSEvent) { shift(e.deltaX, e.deltaY) }
    override func otherMouseDragged(with e: NSEvent) { shift(e.deltaX, e.deltaY) }
    func swing(_ x: Double, _ y: Double) {
        if walks { look = Angle.whole(look - x * 0.25); nod = min(1.3, max(-1.3, nod + y * 0.004)) } else { turn -= x * 0.008; tilt = min(1.55, max(0.05, tilt + y * 0.008)) }
        aimEye()
    }
    private func shift(_ x: Double, _ y: Double) {
        if walks { return step(y * 12, -x * 12) }
        let k = far * 0.0011
        aim += SIMD3(-cos(turn) * x - sin(turn) * y, 0, sin(turn) * x - cos(turn) * y) * k
        aimEye()
    }
    override func scrollWheel(with e: NSEvent) {
        if walks { return step(e.scrollingDeltaY * (e.hasPreciseScrollingDeltas ? 8 : 120), e.hasPreciseScrollingDeltas ? -e.scrollingDeltaX * 8 : 0) }
        if !e.hasPreciseScrollingDeltas || e.modifierFlags.contains(.command) { zoom(exp(-e.scrollingDeltaY * (e.hasPreciseScrollingDeltas ? 0.006 : 0.08))) } else { shift(e.scrollingDeltaX, e.scrollingDeltaY) }
    }
    override func magnify(with e: NSEvent) { zoom(1 / max(0.2, 1 + e.magnification)) }
    override func rotate(with e: NSEvent) { swing(Double(-e.rotation) * 3, 0) }

    // MARK: Walking with the keys

    private static let ways: [UInt16: (Double, Double)] = [126: (1, 0), 125: (-1, 0), 123: (0, -1), 124: (0, 1), 13: (1, 0), 1: (-1, 0), 0: (0, -1), 2: (0, 1)]
    override func keyDown(with e: NSEvent) {
        guard e.modifierFlags.isDisjoint(with: [.command, .control]), Self.ways[e.keyCode] != nil else { return super.keyDown(with: e) }
        if !walks { let (a, b) = Self.ways[e.keyCode]!; return swing(-b * 24, a * 12) }
        keys.insert(e.keyCode)
        guard walker == nil else { return }
        before = Date()
        go()
        let t = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.go() } }
        RunLoop.main.add(t, forMode: .common)
        walker = t
    }
    override func keyUp(with e: NSEvent) { keys.remove(e.keyCode); if keys.isEmpty { halt() } }
    override func resignFirstResponder() -> Bool { keys = []; halt(); return super.resignFirstResponder() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window == nil { keys = []; halt() } }
    private func halt() { walker?.invalidate(); walker = nil }
    private func go() {
        // Another window took the keyboard: the key that is let go never arrives here
        guard window?.isKeyWindow != false else { keys = []; return halt() }
        let now = Date(), t = min(0.1, max(1 / 60, now.timeIntervalSince(before)))
        before = now
        var ahead = 0.0, aside = 0.0
        for k in keys { if let (a, b) = Self.ways[k] { if k == 123 || k == 124 { look = Angle.whole(look + b * 110 * t) } else { ahead += a; aside += b } } }
        // A quick walk: 2.2 metres a second
        step(ahead * 2200 * t, aside * 2200 * t)
    }

    /// A window made into a picture does not contain what the graphics chip draws: a still picture takes its place.
    func freeze() {
        guard bounds.width > 1, let d = MTLCreateSystemDefaultDevice() else { return }
        let r = SCNRenderer(device: d)
        r.scene = scene
        let old = scene?.background.contents
        scene?.background.contents = backgroundColor
        defer { scene?.background.contents = old }
        r.pointOfView = eye
        let i = r.snapshot(atTime: 0, with: CGSize(width: bounds.width * 2, height: bounds.height * 2), antialiasingMode: .multisampling4X), v = NSImageView(frame: bounds)
        i.size = bounds.size
        v.image = i
        v.imageScaling = .scaleAxesIndependently
        addSubview(v)
    }
}
