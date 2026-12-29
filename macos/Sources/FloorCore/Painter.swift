import CoreGraphics
import Foundation

/// Colours of the drawing.
public struct Look: @unchecked Sendable {
    public let ground, plate, wall, ink, faint, grid, thing, mark, bad, electric, glass: CGColor
    public let isDark: Bool
    public static func colour(_ hex: UInt32, _ a: Double = 1) -> CGColor { CGColor(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: a) }
    private static func c(_ h: UInt32) -> CGColor { colour(h) }
    public static let light = Look(ground: c(0xEFEBE5), plate: c(0xFFFFFF), wall: c(0x3A3430), ink: c(0x1E1A17), faint: c(0x6B625A), grid: c(0xE0DAD1), thing: c(0xFBF8F3), mark: c(0x1667D9), bad: c(0xC22B20), electric: c(0xB3560A), glass: c(0xD6E8F2), isDark: false)
    public static let dark = Look(ground: c(0x17130F), plate: c(0x27211B), wall: c(0xD9CFC2), ink: c(0xF6F1EA), faint: c(0xB9ADA0), grid: c(0x241E18), thing: c(0x352D25), mark: c(0x6FB4FF), bad: c(0xFF8A7A), electric: c(0xFFB266), glass: c(0x3D5566), isDark: true)
    /// White paper, black ink
    public static let paper = Look(ground: c(0xFFFFFF), plate: c(0xFFFFFF), wall: c(0x3C3C3C), ink: c(0x000000), faint: c(0x4A4A4A), grid: c(0xE6E6E6), thing: c(0xFFFFFF), mark: c(0x000000), bad: c(0x000000), electric: c(0x9A3D00), glass: c(0xFFFFFF), isDark: false)
    /// A colour the user has chosen for a floor or a thing. On the dark window it is toned down, so that light letters stay readable.
    func own(_ s: String) -> CGColor? {
        guard let v = UInt32(s, radix: 16), !s.isEmpty else { return nil }
        guard isDark else { return Self.colour(v) }
        return Self.colour([16, 8, 0].reduce(0) { r, k in r | UInt32(Double(v >> UInt32(k) & 255) * 0.42) << UInt32(k) })
    }
}

/// Draws a floor. The context is in millimetres of the building, y downwards.
public struct Painter: Sendable {
    public struct Options: Sendable {
        /// Millimetres of the building for one thin line, and for capitals of names and dimensions.
        public var line: Double, letter: Double
        public var unit: LengthUnit
        public var things = true, electric = true, dimensions = true, names = true, areas = true, patterns = true, underlay = true
        public init(line: Double, letter: Double, unit: LengthUnit) { self.line = line; self.letter = letter; self.unit = unit }
    }
    public let look: Look
    public var options: Options
    public init(_ look: Look, _ options: Options) { self.look = look; self.options = options }

    static func path(_ loops: [[V]]) -> CGPath { let p = CGMutablePath(); for l in loops { p.addLines(between: l.map(\.point)); p.closeSubpath() }; return p }

    public func draw(_ f: Floor, _ shape: FloorShape, in c: CGContext, picture: CGImage? = nil, clip: CGRect? = nil, below: (Floor, FloorShape)? = nil) {
        let l = options.line
        c.setLineJoin(.round); c.setLineCap(.butt)
        var hasPicture = false
        if options.underlay, let u = f.underlay, !u.isHidden, let picture { draw(u, picture, c); hasPicture = true }
        for (i, a) in shape.rooms.enumerated() { floor(a, f.room(of: shape.rooms[i]), c, over: hasPicture) }
        // On the floors, or their colours would hide it
        if let below { ghost(below.0, below.1, in: c) }
        walls(f, shape, c)
        for o in f.openings { opening(o, f, c) }
        if options.things { for t in Self.sorted(f.things) where !t.isElectric { if clip == nil || clip!.intersects(Geo.box(t.corners)) { thing(t, c, l) } } }
        if options.electric { for t in f.things where t.isElectric { if clip == nil || clip!.intersects(Geo.box(t.corners)) { thing(t, c, l) } } }
        for n in f.notes { for m in f.marks(n) { mark(m, c, look.ink, l) } }
        if options.names { for a in shape.rooms { if let r = f.room(of: a) { name(r, a, c) } } }
        if options.dimensions { for d in f.dimensions { dimension(d, f, shape, c) } }
    }
    /// What hangs or lies low comes first.
    static func sorted(_ t: [Thing]) -> [Thing] { t.enumerated().sorted { ($0.element.kind == "rug" ? 0 : $0.element.z > 1000 ? 2 : 1, $0.offset) < ($1.element.kind == "rug" ? 0 : $1.element.z > 1000 ? 2 : 1, $1.offset) }.map(\.element) }

    /// The floor below, faintly.
    public func ghost(_ f: Floor, _ shape: FloorShape, in c: CGContext) {
        c.saveGState(); defer { c.restoreGState() }
        c.setAlpha(look.isDark ? 0.3 : 0.22)
        c.beginTransparencyLayer(auxiliaryInfo: nil)
        c.setFillColor(look.mark)
        c.addPath(Self.path(shape.borders)); c.fillPath(using: .evenOdd)
        for t in f.things where t.kind.hasPrefix("sta") || t.kind == "spiral" { for m in f.marks(t) { mark(m, c, look.mark, options.line) } }
        c.endTransparencyLayer()
    }
    private func draw(_ u: Underlay, _ i: CGImage, _ c: CGContext) {
        c.saveGState(); defer { c.restoreGState() }
        c.setAlpha(u.opacity)
        c.translateBy(x: u.at.x, y: u.at.y)
        c.rotate(by: u.angle * .pi / 180)
        c.scaleBy(x: u.scale, y: -u.scale)
        c.interpolationQuality = .medium
        c.draw(i, in: CGRect(x: 0, y: -Double(u.pixelsHigh), width: Double(u.pixelsWide), height: Double(u.pixelsHigh)))
    }

    // MARK: Floors

    private func floor(_ a: Area, _ r: Room?, _ c: CGContext, over: Bool) {
        let own = r.flatMap { look.own($0.colour) }, path = Self.path(a.loops)
        if own != nil || !over { c.saveGState(); c.setAlpha(over ? 0.5 : 1); c.addPath(path); c.setFillColor(own ?? look.plate); c.fillPath(using: .evenOdd); c.restoreGState() }
        guard options.patterns, let r, r.pattern != .plain else { return }
        c.saveGState(); defer { c.restoreGState() }
        c.addPath(path); c.clip(using: .evenOdd)
        c.setStrokeColor(look.ink); c.setAlpha(0.22); c.setLineWidth(options.line * 0.7)
        let b = Geo.box(a.outer)
        pattern(r.pattern, b, c)
    }
    private func pattern(_ p: Room.Pattern, _ b: CGRect, _ c: CGContext) {
        // Too fine to be seen, or far too many
        func ok(_ step: Double) -> Bool { step > options.line * 4 && (b.width + b.height) / step < 4000 }
        func grid(_ s: Double) {
            guard ok(s) else { return }
            var x = b.minX, y = b.minY
            while x < b.maxX { c.move(to: CGPoint(x: x, y: b.minY)); c.addLine(to: CGPoint(x: x, y: b.maxY)); x += s }
            while y < b.maxY { c.move(to: CGPoint(x: b.minX, y: y)); c.addLine(to: CGPoint(x: b.maxX, y: y)); y += s }
            c.strokePath()
        }
        switch p {
        case .plain: break
        case .tiles: grid(300)
        case .large: grid(600)
        case .planks:
            guard ok(140), b.width / 1200 * b.height / 140 < 60_000 else { return }
            var y = b.minY, n = 0
            while y < b.maxY {
                c.move(to: CGPoint(x: b.minX, y: y)); c.addLine(to: CGPoint(x: b.maxX, y: y))
                var x = b.minX + Double(n * 5 % 12) * 100
                while x < b.maxX { c.move(to: CGPoint(x: x, y: y)); c.addLine(to: CGPoint(x: x, y: y + 140)); x += 1200 }
                y += 140; n += 1
            }
            c.strokePath()
        case .herringbone:
            // Zigzag bands, 400 wide, with a line between them
            let w = 400.0, s = 120.0
            guard ok(s), b.width / w * b.height / s < 60_000 else { return }
            var x = b.minX, n = 0
            while x < b.maxX {
                c.move(to: CGPoint(x: x, y: b.minY)); c.addLine(to: CGPoint(x: x, y: b.maxY))
                var y = b.minY - w
                while y < b.maxY + w { c.move(to: CGPoint(x: x, y: n % 2 == 0 ? y : y + w)); c.addLine(to: CGPoint(x: x + w, y: n % 2 == 0 ? y + w : y)); y += s }
                x += w; n += 1
            }
            c.strokePath()
        case .carpet:
            let s = 160.0
            guard ok(s), b.width / s * b.height / s < 60_000 else { return }
            var y = b.minY + 60, n = 0
            while y < b.maxY { var x = b.minX + (n % 2 == 0 ? 60 : 140); while x < b.maxX { c.move(to: CGPoint(x: x, y: y)); c.addLine(to: CGPoint(x: x + 30, y: y + 12)); x += s }; y += s / 2; n += 1 }
            c.strokePath()
        }
    }

    // MARK: Walls and what is in them

    private func walls(_ f: Floor, _ shape: FloorShape, _ c: CGContext) {
        c.setFillColor(look.wall)
        if shape.hasFailed {
            for w in f.walls { if let o = shape.walls[w.id]?.outline { c.addPath(Self.path([o])); c.fillPath() } }
            for t in shape.fills { c.addPath(Self.path([t])); c.fillPath() }
        } else { c.addPath(Self.path(shape.borders)); c.fillPath(using: .evenOdd) }
    }
    public func opening(_ o: Opening, _ f: Floor, _ c: CGContext, colour: CGColor? = nil) {
        guard let h = f.hole(o) else { return }
        c.setFillColor(o.kind == .window ? look.glass : look.plate)
        c.addPath(Self.path([h])); c.fillPath()
        for m in f.marks(o) { mark(m, c, colour ?? look.ink, options.line) }
    }

    // MARK: Things

    public func thing(_ t: Thing, _ c: CGContext, _ line: Double, colour: CGColor? = nil) {
        let s = Symbol.of(t)
        c.saveGState(); defer { c.restoreGState() }
        c.translateBy(x: t.at.x, y: t.at.y)
        c.rotate(by: t.angle * .pi / 180)
        if t.isMirrored { c.scaleBy(x: -1, y: 1) }
        if !t.isElectric, !t.isColumn, t.z < 1000 { c.addPath(s.bodyPath); c.setFillColor(look.own(t.colour) ?? look.thing); c.fillPath() }
        // Above the head: dashed
        if t.z >= 1000, !t.isElectric { c.setLineDash(phase: 0, lengths: [line * 5, line * 3]) }
        c.addPath(s.linePath)
        c.setStrokeColor(colour ?? (t.isElectric ? look.electric : t.isColumn ? look.plate : look.faint)); c.setLineWidth(line * (t.isElectric ? 1.4 : 1)); c.strokePath()
    }

    // MARK: Words

    func mark(_ m: Mark, _ c: CGContext, _ colour: CGColor, _ width: Double) {
        c.setStrokeColor(colour); c.setLineWidth(width)
        switch m.shape {
        case .line(let p, let closed):
            c.saveGState(); defer { c.restoreGState() }
            if m.isDashed { c.setLineDash(phase: 0, lengths: [width * 6, width * 4]) }
            c.addLines(between: p.map(\.point)); if closed { c.closePath() }; c.strokePath()
        case .arc(let o, let r, let start, let sweep):
            // In a context whose y goes down this is clockwise as seen
            c.addArc(center: o.point, radius: r, startAngle: start * .pi / 180, endAngle: (start + sweep) * .pi / 180, clockwise: false); c.strokePath()
        case .text(let s, let at, let h, let angle, let side):
            c.saveGState(); defer { c.restoreGState() }
            c.translateBy(x: at.x, y: at.y); c.rotate(by: angle * .pi / 180)
            Letters.draw(s, in: c, at: .zero, size: h / Letters.cap, side: side, colour: colour)
        }
    }
    public func dimension(_ d: Dimension, _ f: Floor, _ shape: FloorShape, _ c: CGContext, colour: CGColor? = nil) { for m in f.marks(d, shape, options.unit, letter: options.letter) { mark(m, c, colour ?? look.ink, options.line) } }

    /// Name and area of a room, as large as there is room for.
    public func label(_ r: Room, _ a: Area) -> (lines: [String], size: Double, box: CGRect) {
        var lines: [String] = r.name.isEmpty ? [] : [r.name]
        if options.areas { lines.append(Lengths.area(a.area, options.unit)) }
        guard !lines.isEmpty else { return ([], 1, .null) }
        // The free way to the left and right of the point
        var left = -Double.infinity, right = Double.infinity
        for l in a.loops { for i in l.indices { let p = l[i], q = l[(i + 1) % l.count]; if (p.y > r.at.y) != (q.y > r.at.y) { let x = p.x + (q.x - p.x) * (r.at.y - p.y) / (q.y - p.y); if x <= r.at.x { left = max(left, x) } else { right = min(right, x) } } } }
        let room = 2 * min(r.at.x - left, right - r.at.x) * 0.92, large = options.letter / Letters.cap
        var size = large
        let wide = lines.map { Letters.width($0, large, bold: true) }.max()!
        if room.isFinite, wide > room { size = max(large * 0.62, large * room / wide) }
        if room.isFinite, let n = lines.first, !r.name.isEmpty, Letters.width(n, size, bold: true) > max(room, size * 5) {
            var s = n
            while s.count > 1, Letters.width(s + "…", size, bold: true) > max(room, size * 5) { s.removeLast() }
            lines[0] = s + "…"
        }
        let w = lines.map { Letters.width($0, size, bold: true) }.max()!, h = Double(lines.count) * size * 1.25
        return (lines, size, CGRect(x: r.at.x - w / 2, y: r.at.y - h / 2, width: w, height: h))
    }
    private func name(_ r: Room, _ a: Area, _ c: CGContext) {
        let l = label(r, a)
        guard !l.lines.isEmpty else { return }
        // A quiet ground, so that lines of furniture do not run through the letters
        c.saveGState(); c.setAlpha(0.78); c.setFillColor(look.own(r.colour) ?? look.plate)
        c.addPath(CGPath(roundedRect: l.box.insetBy(dx: -l.size * 0.25, dy: -l.size * 0.05), cornerWidth: l.size * 0.25, cornerHeight: l.size * 0.25, transform: nil)); c.fillPath(); c.restoreGState()
        for (i, s) in l.lines.enumerated() { Letters.draw(s, in: c, at: CGPoint(x: r.at.x, y: l.box.minY + (Double(i) + 0.86) * l.size * 1.25), size: l.size, side: .centre, bold: i == 0 && !r.name.isEmpty, colour: i == 0 ? look.ink : look.ink) }
    }
}
