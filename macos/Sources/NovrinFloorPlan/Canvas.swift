import AppKit
import FloorCore
import NovrinUI
import SwiftUI

struct CanvasView: NSViewRepresentable {
    let model: PlanModel
    let holder: CanvasHolder
    func makeNSView(context: Context) -> Canvas { let c = Canvas(model); holder.canvas = c; return c }
    func updateNSView(_ view: Canvas, context: Context) { holder.canvas = view }
}
/// Lets buttons, menus and the library reach the canvas.
@MainActor final class CanvasHolder {
    weak var canvas: Canvas?
    func focus() { if let canvas { canvas.window?.makeFirstResponder(canvas) } }
}

/// The plan of one floor, to scale, with the tools to draw it.
final class Canvas: NSView, NSMenuItemValidation {
    let model: PlanModel
    /// Points for a millimetre, and where the origin of the plan is.
    private(set) var scale = 0.08
    private(set) var origin = CGPoint(x: 100, y: 100)
    private var isFitted = true
    private var hasBeenShown = false

    /// Points already clicked with the tool in hand.
    private(set) var points: [Catch] = []
    /// Where the pointer is, in the plan, and where it catches.
    private(set) var pointer: V?
    private(set) var hold: Catch?
    /// A length that is being typed while drawing.
    private(set) var typed = ""
    /// How the next door or thing is turned.
    private var hinge = End.a, turned = 0.0
    private var isFree = false

    private enum Grab { case things(Set<Int>), opening(Int, off: Double), wallEnd(Int, End), corner(Int, Int), rotate(Int), edge(Int, End), dimension(Int), label(Int), picture, frame, room }
    private var pressed: (grab: Grab, at: V, view: CGPoint, wasPicked: Bool, id: Int?)?
    private var hasMoved = false
    private(set) var frameRect: CGRect?
    private var pictures: [Int: (Underlay, CGImage)] = [:]

    init(_ model: PlanModel) {
        self.model = model
        super.init(frame: .zero)
        clipsToBounds = true
        watch()
    }
    required init?(coder: NSCoder) { fatalError("made in code only") }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    /// Draws again when anything it shows has changed.
    private func watch() {
        let tool = model.tool, floor = model.floorID, was = model.revision
        withObservationTracking {
            _ = (model.revision, model.picked, model.draft?.title, model.isLight, model.findings.count, model.isChecked, model.tool, model.floorID)
            _ = (model.showsThings, model.showsElectric, model.showsDimensions, model.showsBelow, model.goTo?.x, model.usesOuter)
            _ = model.shown
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                if self.model.tool != tool || self.model.floorID != floor { self.reset() }
                // Drawn by the tool itself, or undone: then the last point may not be there any more
                if self.model.revision != was, !self.points.isEmpty, !self.isDrawing { self.reset() }
                self.isDrawing = false
                if let p = self.model.goTo { self.model.goTo = nil; self.middle(p) }
                self.needsDisplay = true
                self.watch()
            }
        }
    }
    /// The change of the plan that is on its way was made by the tool in hand.
    private var isDrawing = false
    private func reset() { points = []; typed = ""; hold = nil; pressed = nil; frameRect = nil; window?.invalidateCursorRects(for: self); needsDisplay = true }

    private var look: Look { model.isLight ? .light : .dark }
    private var unit: LengthUnit { model.project.unit }
    /// Five points on the screen, in the plan.
    private var reach: Double { 8 / scale }

    // MARK: Zoom

    static let zooms = 0.0008...3.0
    func toView(_ p: V) -> CGPoint { CGPoint(x: origin.x + p.x * scale, y: origin.y + p.y * scale) }
    func toPlan(_ p: CGPoint) -> V { V((p.x - origin.x) / scale, (p.y - origin.y) / scale) }
    var centre: V { toPlan(CGPoint(x: bounds.midX, y: bounds.midY)) }
    var visible: CGRect { let a = toPlan(.zero); return CGRect(x: a.x, y: a.y, width: bounds.width / scale, height: bounds.height / scale) }
    func zoom(to new: Double, around p: CGPoint? = nil) {
        let p = p ?? CGPoint(x: bounds.midX, y: bounds.midY), v = toPlan(p)
        scale = min(Self.zooms.upperBound, max(Self.zooms.lowerBound, new))
        origin = CGPoint(x: p.x - v.x * scale, y: p.y - v.y * scale)
        isFitted = false
        settle()
    }
    func zoom(by f: Double) { zoom(to: scale * f) }
    /// Everything on this floor, with the picture under it.
    private var content: CGRect {
        let f = model.floor
        var b = f.box(model.shape)
        if let u = f.underlay, !u.isHidden { b = b.union(Geo.box([V.zero, V(Double(u.pixelsWide), 0), V(Double(u.pixelsWide), Double(u.pixelsHigh)), V(0, Double(u.pixelsHigh))].map(u.toPlan))) }
        return b
    }
    func fit() {
        isFitted = true
        guard bounds.width > 60, bounds.height > 60 else { return }
        var b = content
        if b.isNull || !b.width.isFinite { b = CGRect(x: -500, y: -500, width: 9000, height: 7000) }
        b = b.insetBy(dx: -300, dy: -300)
        scale = min(0.4, max(Self.zooms.lowerBound, min((bounds.width - 40) / b.width, (bounds.height - 40) / b.height)))
        origin = CGPoint(x: bounds.midX - b.midX * scale, y: bounds.midY - b.midY * scale)
        needsDisplay = true
    }
    private func middle(_ p: V) { origin = CGPoint(x: bounds.midX - p.x * scale, y: bounds.midY - p.y * scale); isFitted = false; settle() }
    /// A part of the plan stays in sight.
    private func settle() {
        let b = content, edge = 60.0
        if !b.isNull, b.width.isFinite {
            origin.x = min(bounds.width - edge - b.minX * scale, max(edge - b.maxX * scale, origin.x))
            origin.y = min(bounds.height - edge - b.minY * scale, max(edge - b.maxY * scale, origin.y))
        }
        needsDisplay = true
    }
    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        if isFitted { fit() } else { needsDisplay = true }
    }
    /// The grid that the pointer catches on.
    var step: Double {
        if isFree { return 1 }
        return (unit == .ft ? [25.4, 76.2, 152.4, 304.8, 1524] : [10, 50, 100, 500, 1000]).first { $0 * scale >= 5 } ?? (unit == .ft ? 3048 : 5000)
    }

    // MARK: Drawing

    var painter: Painter {
        var o = Painter.Options(line: 1.1 / scale, letter: 9 / scale, unit: unit)
        o.things = model.showsThings; o.electric = model.showsElectric; o.dimensions = model.showsDimensions
        return Painter(look, o)
    }
    override func draw(_ dirty: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        let f = model.floor, s = model.shape, painter = painter, view = visible
        c.setFillColor(look.ground)
        c.fill(bounds)
        c.saveGState()
        c.translateBy(x: origin.x, y: origin.y)
        c.scaleBy(x: scale, y: scale)
        grid(c, view)
        painter.draw(f, s, in: c, picture: picture(f), clip: view, below: model.below)
        for id in model.bad where !model.picked.contains(id) { outline(id, f, s, c, look.bad, dashed: true) }
        for id in model.picked { outline(id, f, s, c, look.mark) }
        if model.tool == .select, let id = model.one { handles(id, f, s, c) }
        tool(c, f, s, painter)
        c.restoreGState()
        if let r = frameRect { c.setFillColor(look.mark.copy(alpha: 0.12)!); c.fill(r); c.setStrokeColor(look.mark); c.setLineWidth(1); c.stroke(r) }
        ruler(c)
    }
    private func picture(_ f: Floor) -> CGImage? {
        guard let u = f.underlay, !u.isHidden else { return nil }
        if let p = pictures[f.id], p.0.image == u.image { return p.1 }
        guard let i = Pictures.open(u) else { return nil }
        pictures[f.id] = (u, i)
        return i
    }
    private func grid(_ c: CGContext, _ r: CGRect) {
        guard let s = (unit == .ft ? [304.8, 1524, 3048, 15240, 30480] : [100, 500, 1000, 5000, 10_000, 50_000]).first(where: { $0 * scale >= 22 }) else { return }
        var x = (r.minX / s).rounded(.down) * s, y = (r.minY / s).rounded(.down) * s
        while x < r.maxX { c.move(to: CGPoint(x: x, y: r.minY)); c.addLine(to: CGPoint(x: x, y: r.maxY)); x += s }
        while y < r.maxY { c.move(to: CGPoint(x: r.minX, y: y)); c.addLine(to: CGPoint(x: r.maxX, y: y)); y += s }
        c.setStrokeColor(look.grid); c.setLineWidth(1 / scale); c.strokePath()
    }
    private func ruler(_ c: CGContext) {
        let all = unit == .ft ? [152.4, 304.8, 609.6, 1524, 3048, 6096, 15240, 30480, 152_400, 304_800] : [100, 200, 500, 1000, 2000, 5000, 10_000, 20_000, 50_000, 100_000, 200_000]
        guard let l = all.last(where: { $0 * scale <= 150 }) ?? all.first else { return }
        let w = l * scale, y = bounds.maxY - 16, x = 16.0
        c.setFillColor(look.ground.copy(alpha: 0.8)!); c.fill(CGRect(x: x - 6, y: y - 20, width: w + 12, height: 28))
        c.setStrokeColor(look.ink); c.setLineWidth(1.5)
        c.addLines(between: [CGPoint(x: x, y: y - 5), CGPoint(x: x, y: y), CGPoint(x: x + w, y: y), CGPoint(x: x + w, y: y - 5)]); c.strokePath()
        Letters.draw(Lengths.text(l, unit), in: c, at: CGPoint(x: x + w / 2, y: y - 7), size: 11, side: .centre, colour: look.ink)
    }

    private func line(_ p: [V], _ c: CGContext, _ colour: CGColor, _ width: Double = 1.5, closed: Bool = false, dashed: Bool = false) {
        guard p.count > 1 else { return }
        c.saveGState(); defer { c.restoreGState() }
        c.setStrokeColor(colour); c.setLineWidth(width / scale)
        if dashed { c.setLineDash(phase: 0, lengths: [5 / scale, 3 / scale]) }
        c.addLines(between: p.map(\.point)); if closed { c.closePath() }; c.strokePath()
    }
    private func outline(_ id: Int, _ f: Floor, _ s: FloorShape, _ c: CGContext, _ colour: CGColor, dashed: Bool = false) {
        if f.wall(id) != nil, let w = s.walls[id] {
            c.addLines(between: w.outline.map(\.point)); c.closePath(); c.setFillColor(colour.copy(alpha: 0.35)!); c.fillPath()
            line(w.outline, c, colour, 2, closed: true)
        } else if let o = f.opening(id) {
            if let h = f.hole(o) { line(h, c, colour, 2, closed: true) }
            for l in f.swings(o) { line(l, c, colour, 1.5, closed: true, dashed: dashed) }
        } else if let t = f.thing(id) {
            guard t.isElectric ? model.showsElectric : model.showsThings else { return }
            line(t.footprint, c, colour, 2, closed: true, dashed: dashed)
        }
        else if let n = f.note(id) { line(box(n), c, colour, 1.5, closed: true) }
        else if let d = f.dimension(id) { if model.showsDimensions { painter.dimension(d, f, s, c, colour: colour) } }
        else if let a = f.area(of: id, s) { for l in a.loops { line(l, c, colour, 2.5, closed: true) } }
    }
    func box(_ n: Note) -> [V] {
        let lines = n.text.split(separator: "\n", omittingEmptySubsequences: false), w = max(n.size, lines.map { Letters.width(String($0), n.size / Letters.cap) }.max() ?? 0), h = Double(lines.count) * n.size * 1.7
        return [V(0, -n.size * 1.4), V(w, -n.size * 1.4), V(w, h - n.size * 1.4), V(0, h - n.size * 1.4)].map { n.at + $0.turned(n.angle) }
    }
    /// Places to take hold of the one object that is picked.
    private func grips(_ id: Int, _ f: Floor, _ s: FloorShape) -> [(Grab, V)] {
        if let w = f.wall(id) { return [(.wallEnd(id, .a), w.a), (.wallEnd(id, .b), w.b)] }
        if let o = f.opening(id), let w = f.wall(o.wall) { return [(.edge(id, .a), w.point(o.at - o.width / 2)), (.edge(id, .b), w.point(o.at + o.width / 2))] }
        if let t = f.thing(id) {
            guard t.isElectric ? model.showsElectric : model.showsThings else { return [] }
            return (t.isElectric ? [] : t.corners.enumerated().map { (.corner(id, $0.offset), $0.element) }) + [(.rotate(id), rotor(t))]
        }
        if let r = f.room(id), !r.isAsleep { return [(.label(id), r.at + V(0, 26 / scale))] }
        return []
    }
    private func rotor(_ t: Thing) -> V { t.at + V.direction(t.angle).right * (t.depth / 2 + 24 / scale) }
    private func handles(_ id: Int, _ f: Floor, _ s: FloorShape, _ c: CGContext) {
        if let t = f.thing(id), t.isElectric ? model.showsElectric : model.showsThings { line([t.at + V.direction(t.angle).right * (t.depth / 2), rotor(t)], c, look.mark, 1.2) }
        for (g, p) in grips(id, f, s) {
            let r = 5 / scale, b = CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)
            var isRound = false
            if case .rotate = g { isRound = true }
            if case .label = g { isRound = true }
            c.setFillColor(look.plate); c.setStrokeColor(look.mark); c.setLineWidth(1.6 / scale)
            if isRound { c.fillEllipse(in: b); c.strokeEllipse(in: b) } else { c.fill(b); c.stroke(b) }
        }
        if let w = f.wall(id) {
            // What each side measures, and which end is which
            for side in [1, -1] { for (p, q) in s.faces(w, side: side) where p.distance(q) * scale > 24 {
                let n = w.along.right * Double(side)
                label(text(p.distance(q)), (p + q) * 0.5 + n * (15 / scale), c, look.mark)
            } }
            for e in End.allCases { label(e == .a ? "A" : "B", w[e] + (e == .a ? -w.along : w.along) * (17 / scale), c, look.mark) }
        }
    }
    /// A small word on a ground of its own; as large at every zoom.
    private func label(_ s: String, _ p: V, _ c: CGContext, _ colour: CGColor) {
        let size = 12.0, w = Letters.width(s, size, bold: true) + 10
        c.saveGState(); defer { c.restoreGState() }
        c.translateBy(x: p.x, y: p.y); c.scaleBy(x: 1 / scale, y: 1 / scale)
        c.setFillColor(colour); c.addPath(CGPath(roundedRect: CGRect(x: -w / 2, y: -9, width: w, height: 18), cornerWidth: 5, cornerHeight: 5, transform: nil)); c.fillPath()
        Letters.draw(s, in: c, at: CGPoint(x: 0, y: 4.4), size: size, side: .centre, bold: true, colour: look.isDark ? Look.colour(0x101820) : Look.colour(0xFFFFFF))
    }
    private func text(_ mm: Double) -> String { Lengths.text(mm, unit) }

    /// What the tool in hand would do.
    private func tool(_ c: CGContext, _ f: Floor, _ s: FloorShape, _ painter: Painter) {
        guard let p = pointer else { return }
        let mark = look.mark
        func cross(_ q: V, _ strong: Bool) { let r = (strong ? 7 : 4) / scale; line([q - V(r, 0), q + V(r, 0)], c, mark, strong ? 2 : 1.2); line([q - V(0, r), q + V(0, r)], c, mark, strong ? 2 : 1.2) }
        switch model.tool {
        case .select, .picture: return
        case .wall:
            guard let h = hold else { return }
            for g in h.guides { line(g, c, mark, 1, dashed: true) }
            if let from = points.last?.point, let to = target(from) {
                if from.distance(to) >= 10 {
                    let n = (to - from).unit.right * (model.wallThickness / 2)
                    c.addLines(between: [from + n, to + n, to - n, from - n].map(\.point)); c.closePath(); c.setFillColor(mark.copy(alpha: 0.3)!); c.fillPath()
                    line([from + n, to + n, to - n, from - n], c, mark, 1.5, closed: true)
                    label(typed.isEmpty ? text(from.distance(to)) : typed + " ↩", (from + to) * 0.5 + (to - from).unit.right * (model.wallThickness / 2 + 16 / scale), c, mark)
                }
                cross(to, h.kind != .grid)
            } else { cross(h.point, h.kind != .grid) }
        case .room:
            guard let h = hold else { return }
            if let from = points.last?.point, let to = target(from) {
                let r = Geo.box([from, to]), t = model.wallThickness, o = r.insetBy(dx: -t, dy: -t), path = CGMutablePath()
                path.addRect(r); path.addRect(o)
                c.addPath(path); c.setFillColor(mark.copy(alpha: 0.35)!); c.fillPath(using: .evenOdd)
                if r.width * scale > 30, r.height * scale > 30 {
                    label(typed.isEmpty ? text(r.width) : typed + " ↩", V(r.midX, r.minY + 14 / scale), c, mark)
                    if typed.isEmpty { label(text(r.height), V(r.minX + 34 / scale, r.midY), c, mark); label(Lengths.area(r.width * r.height, unit), V(r.midX, r.midY), c, mark) }
                }
            }
            cross(h.point, h.kind != .grid)
        case .opening(let k):
            guard let o = newOpening(k, p) else { cross(p, false); return }
            painter.opening(o, f, c, colour: mark)
            if let h = f.hole(o) { line(h, c, mark, 2, closed: true) }
        case .thing(let k):
            let (t, guides) = newThing(k, p)
            c.saveGState(); c.setAlpha(0.75); painter.thing(t, c, 1.4 / scale, colour: mark); c.restoreGState()
            for g in guides { line(g, c, mark, 1, dashed: true) }
        case .dimension:
            guard let h = hold else { return }
            if points.count == 2 { painter.dimension(newDimension(p), f, s, c, colour: mark) } else {
                if let a = points.last?.point { line([a, h.point], c, mark); if a.distance(h.point) * scale > 20 { label(text(a.distance(h.point)), (a + h.point) * 0.5, c, mark) } }
                cross(h.point, h.kind == .corner)
            }
        case .scale:
            if let a = points.last?.point { line([a, p], c, mark); cross(a, true) }
            cross(p, true)
        case .note: cross(p, false)
        }
    }

    // MARK: What the tools make

    /// Where a wall or room goes from its last point: to the pointer, or as far as was typed.
    private func target(_ from: V) -> V? {
        guard let h = hold else { return nil }
        guard !typed.isEmpty else { return h.point }
        if model.tool == .room {
            let parts = typed.lowercased().replacingOccurrences(of: "×", with: "x").split(separator: "x", omittingEmptySubsequences: false).map(String.init), d = h.point - from
            guard (1...2).contains(parts.count), let w = Lengths.read(parts[0], unit, in: 100...100_000).value, let l = parts.count == 1 ? abs(d.y) : Lengths.read(parts[1], unit, in: 100...100_000).value else { return nil }
            return (from + V(d.x < 0 ? -w : w, d.y < 0 ? -l : l)).onGrid
        }
        guard let l = Lengths.read(typed, unit, in: Limits.wallLength).value, h.point.distance(from) > 0.01 else { return nil }
        return (from + (h.point - from).unit * l).onGrid
    }
    private func newOpening(_ k: Opening.Kind, _ p: V) -> Opening? {
        let f = model.floor, usual = Opening.usual(k)
        // The usual size, or as much as fits on a short wall
        guard let s = [usual.width, 760, 610, 400].filter({ $0 <= usual.width }).lazy.compactMap({ w in Snap.opening(p, width: w, reach: self.reach, f, self.model.shape).map { (w, $0) } }).first else { return nil }
        return Opening(id: 0, wall: s.1.wall, kind: k, at: s.1.at, width: s.0, hinge: hinge, side: s.1.side)
    }
    private func newThing(_ k: String, _ p: V) -> (Thing, [[V]]) {
        var t = Thing(id: 0, kind: k, at: p, angle: turned)
        guard model.snaps, !isFree else { return (t, []) }
        let f = model.floor, s = model.shape
        if turned == 0 { t = Snap.turned(t, reach: reach, s) }
        let r = Snap.thing(t, reach: reach * 1.5, f, s)
        return (r.thing, r.guides)
    }
    private func newDimension(_ p: V) -> Dimension {
        let a = points[0], b = points[1], n = (b.point - a.point).unit.right
        return Dimension(id: 0, from: a.anchor ?? .free(a.point), to: b.anchor ?? .free(b.point), place: ((p - a.point).dot(n) / 10).rounded() * 10)
    }
    private func seek(_ p: V) {
        pointer = p
        let f = model.floor, r = model.snaps && !isFree ? reach : 0.001
        switch model.tool {
        case .wall: hold = Snap.wall(p, reach: r, from: points.last?.point, step: step, f)
        case .room: hold = Snap.seen(p, reach: r, step: step, f, model.shape, withThings: false)
        case .dimension: hold = Snap.seen(p, reach: r, step: step, f, model.shape, withThings: model.showsThings)
        default: hold = nil
        }
        needsDisplay = true
    }

    // MARK: Clicks with a tool

    private func click(_ p: V, stay: Bool, twice: Bool) {
        seek(p)
        switch model.tool {
        case .select, .picture: break
        case .wall:
            guard let h = hold else { return }
            if twice, points.count > 0 { return finish() }
            guard let from = points.last?.point else { points = [h]; return }
            guard let to = target(from) else { return }
            wall(from, to, ends: typed.isEmpty && joins(h))
        case .room:
            guard let h = hold else { return }
            guard let from = points.last?.point else { points = [h]; return }
            if let to = target(from) { room(from, to) }
        case .opening(let k):
            guard let o = newOpening(k, p) else { return model.say("Click on a wall. A \(k.title.lowercased()) needs one that is long enough.") }
            if let id = model.add(o), !stay { model.tool = .select; model.pick([id]); model.tab = .selected }
        case .thing(let k):
            if let id = model.add(newThing(k, p).0), !stay { model.tool = .select; model.pick([id]); model.tab = .selected }
        case .dimension:
            guard let h = hold else { return }
            if points.count < 2 { if points.last?.point != h.point { points.append(h) } } else {
                let d = newDimension(p)
                points = []
                if let id = model.addDimension(d.from, d.to, place: d.place), !stay { model.tool = .select; model.pick([id]); model.tab = .selected }
            }
        case .note: model.addNote(p.onGrid)
        case .scale:
            let h = Catch(point: p, kind: .free)
            guard let a = points.last?.point else { points = [h]; return }
            guard a.distance(p) * scale > 10 else { return }
            model.span = PlanModel.Span(a: a, b: p)
            points = []
        }
        needsDisplay = true
    }
    private func joins(_ h: Catch) -> Bool { switch h.kind { case .end, .wall: true; default: false } }
    private func wall(_ from: V, _ to: V, ends: Bool) {
        guard from.distance(to) >= Limits.wallLength.lowerBound else { return }
        isDrawing = true
        guard model.addWall(from, to) != nil else { isDrawing = false; return }
        typed = ""
        // At another wall the line of walls is done
        points = ends ? [] : [Catch(point: to, kind: .end)]
        if let p = pointer { seek(p) }
    }
    private func room(_ from: V, _ to: V) {
        if model.addRoom(from, to) { points = []; typed = ""; model.tool = .select; model.tab = .selected }
    }
    /// Ends a line of walls.
    private func finish() { points = []; typed = ""; if let p = pointer { seek(p) } }
    /// Takes what was typed.
    private func take() {
        guard let from = points.last?.point else { return }
        guard let to = target(from) else {
            if !typed.isEmpty { if case .bad(let why) = Lengths.read(typed, unit) { model.say(why) } else { model.say(model.tool == .room ? "Write it like 4 x 3." : "That length is not possible.") } }
            return
        }
        if model.tool == .room { room(from, to) } else if typed.isEmpty { finish() } else {
            let f = model.floor
            wall(from, to, ends: f.walls.contains { Geo.distance(to, $0.a, $0.b) <= 0.5 })
        }
    }

    // MARK: Hitting

    /// The topmost object there. A room only when nothing else is there.
    func hit(_ p: V) -> Int? {
        let f = model.floor, s = model.shape, r = 5 / scale
        if model.tool != .select { return nil }
        if let n = f.notes.last(where: { Geo.contains(box($0), p) }) { return n.id }
        if model.showsElectric, let t = f.things.last(where: { $0.isElectric && $0.at.distance(p) <= max($0.width, $0.depth) / 2 + r }) { return t.id }
        if model.showsDimensions, let d = f.dimensions.last(where: { d in f.measure(d, s).map { Geo.distance(p, $0.lineFrom, $0.lineTo) <= r } ?? false }) { return d.id }
        if let o = f.openings.last(where: { o in f.hole(o).map { Geo.contains($0, p) } ?? false }) { return o.id }
        if model.showsThings, let t = f.things.filter({ !$0.isElectric }).reversed().sorted(by: { rank($0) > rank($1) }).first(where: { Geo.contains($0.footprint, p) }) { return t.id }
        if let w = f.walls.last(where: { Geo.contains(s.walls[$0.id]?.outline ?? [], p) }) ?? f.walls.last(where: { Geo.distance(p, $0.a, $0.b) <= max(r, $0.thickness / 2) }) { return w.id }
        return s.room(at: p).flatMap { f.room(of: s.rooms[$0])?.id }
    }
    private func rank(_ t: Thing) -> Int { t.kind == "rug" ? 0 : t.z > 1000 ? 2 : 1 }

    // MARK: Mouse

    private func place(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: model.tool == .select ? .arrow : model.tool == .picture ? .openHand : .crosshair) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseMoved(with e: NSEvent) { isFree = e.modifierFlags.contains(.option); if model.tool != .select { seek(toPlan(place(e))) } }
    override func mouseExited(with e: NSEvent) { pointer = nil; needsDisplay = true }

    override func mouseDown(with e: NSEvent) {
        window?.makeFirstResponder(self)
        isFree = e.modifierFlags.contains(.option)
        let v = place(e), p = toPlan(v), more = !e.modifierFlags.isDisjoint(with: [.shift, .command])
        hasMoved = false
        if model.tool == .picture { pressed = (.picture, p, v, false, nil); return }
        guard model.tool == .select else {
            click(p, stay: e.modifierFlags.contains(.shift), twice: e.clickCount > 1)
            // A room can also be drawn in one pull
            if model.tool == .room, points.count == 1 { pressed = (.room, p, v, false, nil) }
            return
        }
        let f = model.floor, s = model.shape
        if !more, let id = model.one, let g = grips(id, f, s).first(where: { let q = toView($0.1); return hypot(q.x - v.x, q.y - v.y) <= 9 }) {
            pressed = (g.0, p, v, true, id)
            return
        }
        let id = hit(p)
        guard let id, f.room(id) == nil else {
            // On a floor, or beside the plan: a pull picks everything in a frame
            pressed = (.frame, p, v, id.map(model.picked.contains) ?? false, id)
            return
        }
        let was = model.picked.contains(id)
        if more { model.toggle(id); if !model.picked.contains(id) { return } } else if !was { model.pick([id]) }
        model.tab = .selected
        if e.clickCount == 2 { model.wants = f.note(id) != nil ? .text : f.thing(id) != nil ? .name : .size; return }
        if model.one == id, let o = f.opening(id), let w = f.wall(o.wall) { pressed = (.opening(id, off: (p - w.a).dot(w.along) - o.at), p, v, was, id) }
        else if model.one == id, f.dimension(id) != nil { pressed = (.dimension(id), p, v, was, id) }
        else { pressed = (.things(model.picked), p, v, was, id) }
    }
    override func mouseDragged(with e: NSEvent) {
        guard let g = pressed else { return }
        isFree = e.modifierFlags.contains(.option)
        let v = place(e), p = toPlan(v)
        // A click with a trembling hand is still a click
        guard hasMoved || hypot(v.x - g.view.x, v.y - g.view.y) > 3 else { return }
        hasMoved = true
        drag(g.grab, from: g.at, to: p, fromView: g.view, toView: v)
        needsDisplay = true
    }
    private func drag(_ g: Grab, from a: V, to p: V, fromView: CGPoint, toView v: CGPoint) {
        guard let f = model.project.floor(model.floorID), let s = model.shapes[f.id] else { return }
        let r = model.snaps && !isFree ? reach : 0.001, step = step
        func even(_ d: V) -> V { V((d.x / step).rounded() * step, (d.y / step).rounded() * step) }
        switch g {
        case .frame: frameRect = CGRect(x: min(fromView.x, v.x), y: min(fromView.y, v.y), width: abs(fromView.x - v.x), height: abs(fromView.y - v.y))
        case .room: seek(p)
        case .things(let ids):
            var d = p - a
            if ids.count == 1, let t = f.thing(ids.first) {
                var n = t
                n.at = t.at + d
                if t.isElectric, r > 0.01 { n = Snap.turned(n, reach: r, s) }
                if r > 0.01 { n = Snap.thing(n, reach: r, f, s).thing }
                n.at = n.at.onGrid
                model.preview("Move \(Checks.title(t).lowercasedFirst)") { f in f.things[f.things.firstIndex { $0.id == t.id }!] = n }
                return
            }
            if ids.count == 1, let w = f.wall(ids.first) {
                // Only across itself; in even steps of that
                if f.isHeld(w.id) { let n = w.along.right; d = n * ((d.dot(n) / step).rounded() * step) } else {
                    let q = Snap.wall(w.a + d, reach: r, from: nil, step: step, f, ignoring: ids)
                    d = joins(q) || q.kind == .line ? q.point - w.a : even(d)
                }
                if model.preview("Move wall", { try $0.move(ids, by: d) }) { model.say("Moved by \(text(d.length))") }
                return
            }
            d = even(d)
            if model.preview("Move \(PlanModel.title(ids, f, s))", { try $0.move(ids, by: d) }) { model.say("Moved by \(text(d.length))") }
        case .opening(let id, let off):
            guard let o = f.opening(id), let w = f.wall(o.wall) else { return }
            // Along its wall as if held where it was taken; or over to another one
            let q = p - w.along * off
            guard let n = Snap.opening(q, width: o.width, reach: r, f, s, ignoring: id) else { return }
            model.preview("Move \(o.kind.title.lowercased())") { f in
                let i = f.openings.firstIndex { $0.id == id }!
                if n.wall != o.wall { f.openings[i].wall = n.wall; f.openings[i].side = n.side }
                f.openings[i].at = n.at
            }
        case .edge(let id, let e):
            guard let o = f.opening(id), let w = f.wall(o.wall) else { return }
            let fixed = o.at + (e == .a ? o.width / 2 : -o.width / 2), fine = isFree ? 1.0 : unit == .ft ? 25.4 : 10
            var width = ((e == .a ? fixed - (p - w.a).dot(w.along) : (p - w.a).dot(w.along) - fixed) / fine).rounded() * fine
            width = Grid.round(min(e == .a ? fixed : w.length - fixed, max(Limits.width.lowerBound, width)))
            if model.preview("Width", { f in let i = f.openings.firstIndex { $0.id == id }!; f.openings[i].width = width; f.openings[i].at = Grid.round(fixed + (e == .a ? -width : width) / 2) }) { model.say("Width \(text(width))") }
        case .wallEnd(let id, let e):
            guard let w = f.wall(id) else { return }
            let mine = Set(f.walls.filter { $0.a == w[e] || $0.b == w[e] }.map(\.id)), q = Snap.wall(p, reach: r, from: w[e.other], step: step, f, ignoring: mine).point
            if model.preview("Move corner", { try $0.move(corner: w[e], to: q) }), let n = model.floor.wall(id) { model.say("Middle line \(text(n.length))") }
        case .corner(let id, let k):
            guard let t = f.thing(id) else { return }
            let other = t.corners[(k + 2) % 4], u = V.direction(t.angle), n = u.right, d = p - other, fine = isFree ? 1.0 : unit == .ft ? 25.4 : 10
            // Corners go around: 0 upper left, 1 upper right, 2 lower right, 3 lower left
            let x = k == 1 || k == 2 ? 1.0 : -1, y = k >= 2 ? 1.0 : -1
            let width = max(50, (d.dot(u) * x / fine).rounded() * fine), depth = max(50, (d.dot(n) * y / fine).rounded() * fine)
            if model.preview("Size", { f in let i = f.things.firstIndex { $0.id == id }!; f.things[i].width = Grid.round(width); f.things[i].depth = Grid.round(depth); f.things[i].at = (other + u * (x * width / 2) + n * (y * depth / 2)).onGrid }) { model.say("\(text(width)) × \(text(depth))") }
        case .rotate(let id):
            guard let t = f.thing(id), p.distance(t.at) > 1 else { return }
            let raw = (p - t.at).degrees - 90, step = isFree ? 1.0 : 15, angle = Angle.whole((raw / step).rounded() * step)
            if model.preview("Turn", { f in f.things[f.things.firstIndex { $0.id == id }!].angle = angle }) { model.say("\(Lengths.plain(angle))°") }
        case .dimension(let id):
            guard let d = f.dimension(id), let m = f.measure(d, s) else { return }
            let n = (m.lineTo - m.lineFrom).unit.right, by = m.lineTo == m.lineFrom ? 0 : (p - a).dot(n)
            model.preview("Move dimension") { f in f.dimensions[f.dimensions.firstIndex { $0.id == id }!].place = Grid.round(((d.place + by) / step).rounded() * step) }
        case .label(let id):
            guard let q = f.room(id), let area = f.area(of: id, s) else { return }
            let to = (q.at + p - a).onGrid
            if area.contains(to) { model.preview("Move name") { f in f.rooms[f.rooms.firstIndex { $0.id == id }!].at = to } }
        case .picture:
            model.preview("Move picture") { f in if let at = f.underlay?.at { f.underlay!.at = (at + p - a).onGrid } }
        }
    }
    override func mouseUp(with e: NSEvent) {
        guard let g = pressed else { return }
        pressed = nil
        defer { needsDisplay = true }
        if case .room = g.grab { if hasMoved { click(toPlan(place(e)), stay: false, twice: false) }; return }
        if case .frame = g.grab {
            let more = !e.modifierFlags.isDisjoint(with: [.shift, .command])
            if let r = frameRect {
                frameRect = nil
                let a = toPlan(r.origin), found = inside(CGRect(x: a.x, y: a.y, width: r.width / scale, height: r.height / scale))
                model.pick(more ? model.picked.union(found) : found)
            } else { model.pick(g.id.map { [$0] } ?? []) }
            if !model.picked.isEmpty { model.tab = .selected }
            return
        }
        if hasMoved { model.keepDraft() } else if g.wasPicked, model.picked.count > 1, let id = g.id, e.modifierFlags.isDisjoint(with: [.shift, .command]) { model.pick([id]) }
    }
    private func inside(_ r: CGRect) -> Set<Int> {
        let f = model.floor, s = model.shape
        func all(_ p: [V]) -> Bool { !p.isEmpty && p.allSatisfy { r.contains($0.point) } }
        return Set(f.walls.filter { all([$0.a, $0.b]) }.map(\.id) + f.openings.filter { all(f.hole($0) ?? []) }.map(\.id) + f.things.filter { ($0.isElectric ? model.showsElectric : model.showsThings) && all($0.corners) }.map(\.id)
            + f.notes.filter { all(box($0)) }.map(\.id) + (model.showsDimensions ? f.dimensions.filter { d in f.measure(d, s).map { all([$0.lineFrom, $0.lineTo]) } ?? false }.map(\.id) : []))
    }
    override func rightMouseDragged(with e: NSEvent) { pan(e.deltaX, e.deltaY) }
    override func otherMouseDragged(with e: NSEvent) { pan(e.deltaX, e.deltaY) }
    private func pan(_ x: Double, _ y: Double) { origin.x += x; origin.y += y; isFitted = false; settle() }
    override func scrollWheel(with e: NSEvent) {
        let k = e.hasPreciseScrollingDeltas ? 1.0 : 12
        if e.modifierFlags.contains(.command) || !e.hasPreciseScrollingDeltas { return zoom(to: scale * exp(e.scrollingDeltaY * k * 0.006), around: place(e)) }
        pan(e.scrollingDeltaX, e.scrollingDeltaY)
    }
    override func magnify(with e: NSEvent) { zoom(to: scale * (1 + e.magnification), around: place(e)) }
    override func menu(for e: NSEvent) -> NSMenu? {
        window?.makeFirstResponder(self)
        guard model.draft == nil else { return nil }
        // While drawing, a right click ends the line
        guard model.tool == .select else { if points.isEmpty { model.tool = .select } else { finish() }; return nil }
        guard let id = hit(toPlan(place(e))) else { return nil }
        if !model.picked.contains(id) { model.pick([id]) }
        model.tab = .selected
        let m = NSMenu()
        for c in [Command.duplicate, .turn, .turnBack, .flip, .delete] where c.isPossible(model, typing: false) { m.addItem(c.item()) }
        return m.items.isEmpty ? nil : m
    }
    func validateMenuItem(_ item: NSMenuItem) -> Bool { true }

    /// From the library: `p` is in SwiftUI's window coordinates, which begin at the top.
    func carryNew(_ k: String, fromTop p: CGPoint, letGo: Bool) {
        guard let h = window?.contentView?.bounds.height else { return }
        if model.tool != .thing(k) { model.tool = .thing(k) }
        let v = convert(CGPoint(x: p.x, y: h - p.y), from: nil)
        if bounds.contains(v) { seek(toPlan(v)) } else { pointer = nil; needsDisplay = true }
        guard letGo else { return }
        if bounds.contains(v) { click(toPlan(v), stay: false, twice: false) } else { model.tool = .select; model.say("Let go over the plan.") }
    }

    // MARK: Keys

    override func keyDown(with e: NSEvent) {
        guard e.modifierFlags.isDisjoint(with: [.command, .control]) else { return super.keyDown(with: e) }
        let far = e.modifierFlags.contains(.shift), draws = (model.tool == .wall || model.tool == .room) && !points.isEmpty
        switch e.keyCode {
        case 123: return model.nudge(-1, 0, far: far)
        case 124: return model.nudge(1, 0, far: far)
        case 125: return model.nudge(0, 1, far: far)
        case 126: return model.nudge(0, -1, far: far)
        case 53:
            if !typed.isEmpty { typed = ""; needsDisplay = true } else if !points.isEmpty { finish() } else { model.escape() }
            return
        case 36, 76:
            if draws { take() } else if model.one != nil { model.tab = .selected; model.wants = model.floor.note(model.one) != nil ? .text : model.floor.wall(model.one) != nil || model.floor.opening(model.one) != nil ? .size : .name }
            needsDisplay = true
            return
        case 51, 117:
            if draws, !typed.isEmpty { typed.removeLast(); needsDisplay = true } else if model.tool == .select { model.delete() }
            return
        default: break
        }
        guard let s = e.characters, s.count == 1, let ch = s.lowercased().first else { return super.keyDown(with: e) }
        if draws, ch.isASCII && ch.isNumber || !typed.isEmpty && ".,'\"/ cminftx".contains(ch) {
            if typed.count < 30 { typed.append(ch); needsDisplay = true }
            return
        }
        if ch == " " {
            switch model.tool {
            case .opening: hinge = hinge.other
            case .thing: turned = Angle.whole(turned + 90)
            case .select: model.flip()
            default: break
            }
            needsDisplay = true
            return
        }
        if let t = Self.keys[ch], points.isEmpty { model.tool = model.tool == t ? .select : t; turned = 0; return }
        super.keyDown(with: e)
    }
    static let keys: [Character: Tool] = ["v": .select, "w": .wall, "r": .room, "d": .opening(.door), "f": .opening(.window), "o": .opening(.opening), "m": .dimension, "t": .note]

    // MARK: VoiceOver

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? {
        let f = model.floor
        return "Plan of \(f.name). \(f.walls.count) walls, \(model.shape.rooms.count) rooms, \(f.openings.count) doors and windows, \(f.things.count) things."
    }
    override func accessibilityChildren() -> [Any]? {
        guard let window else { return nil }
        let f = model.floor, s = model.shape
        func element(_ id: Int, _ words: String, _ around: [V]) -> NSAccessibilityElement {
            let b = Geo.box(around.map { V(toView($0)) }), e = ObjectElement()
            e.setAccessibilityParent(self)
            e.setAccessibilityRole(.button)
            e.setAccessibilityLabel(words)
            e.setAccessibilityFrame(window.convertToScreen(convert(b, to: nil)))
            e.press = { [weak model] in model?.tool = .select; model?.pick([id]); model?.tab = .selected }
            return e
        }
        var all: [NSAccessibilityElement] = []
        for a in s.rooms { if let r = f.room(of: a) { all.append(element(r.id, "Room \(r.name), \(Lengths.area(a.area, unit))", a.outer)) } }
        for w in f.walls { all.append(element(w.id, "Wall, middle line \(text(w.length))", s.walls[w.id]?.outline ?? [w.a, w.b])) }
        for o in f.openings { all.append(element(o.id, "\(o.kind.title), \(text(o.width))", f.hole(o) ?? [])) }
        for t in f.things where t.isElectric ? model.showsElectric : model.showsThings { all.append(element(t.id, "\(Checks.title(t)), \(text(t.width)) by \(text(t.depth))", t.corners)) }
        for n in f.notes { all.append(element(n.id, "Text: \(n.text)", box(n))) }
        if model.showsDimensions { for d in f.dimensions { if let m = f.measure(d, s) { all.append(element(d.id, "Dimension \(text(m.length))", [m.lineFrom, m.lineTo])) } } }
        return all
    }
    private final class ObjectElement: NSAccessibilityElement {
        var press: () -> Void = {}
        override func accessibilityPerformPress() -> Bool { press(); return true }
    }
}
