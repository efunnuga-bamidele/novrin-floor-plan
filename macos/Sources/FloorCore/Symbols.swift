import CoreGraphics
import Foundation

/// How a thing looks from above, in millimetres from its middle. The back is at the top. All drawn for this app.
public struct Symbol: @unchecked Sendable {
    public struct Line: Sendable { public let points: [V], isClosed: Bool }
    /// What is filled.
    public private(set) var bodies: [[V]] = []
    public private(set) var lines: [Line] = []
    /// The same for the screen
    public let bodyPath: CGPath, linePath: CGPath
    private let w, d: Double

    // MARK: Pens. x and y go from 0 to w and d.

    private func p(_ x: Double, _ y: Double) -> V { V(x - w / 2, y - d / 2) }
    private static func round(_ a: V, _ b: V, _ r: Double) -> [V] {
        let r = min(r, (b.x - a.x) / 2, (b.y - a.y) / 2)
        guard r > 0.5 else { return [a, V(b.x, a.y), b, V(a.x, b.y)] }
        return [(V(b.x - r, a.y + r), 270.0), (V(b.x - r, b.y - r), 0), (V(a.x + r, b.y - r), 90), (V(a.x + r, a.y + r), 180)].flatMap { c, from in (0...6).map { c + V.direction(from + Double($0) * 15) * r } }
    }
    private static func oval(_ c: V, _ rx: Double, _ ry: Double, _ n: Int = 48) -> [V] { (0..<n).map { let t = 2 * Double.pi * Double($0) / Double(n); return c + V(cos(t) * rx, sin(t) * ry) } }
    private mutating func body(_ x: Double, _ y: Double, _ x2: Double, _ y2: Double, _ r: Double = 0) { let q = Self.round(p(x, y), p(x2, y2), r); bodies.append(q); lines.append(Line(points: q, isClosed: true)) }
    private mutating func body(_ q: [V]) { bodies.append(q); lines.append(Line(points: q, isClosed: true)) }
    private mutating func box(_ x: Double, _ y: Double, _ x2: Double, _ y2: Double, _ r: Double = 0) { if x2 > x, y2 > y { lines.append(Line(points: Self.round(p(x, y), p(x2, y2), r), isClosed: true)) } }
    private mutating func ring(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double? = nil) { lines.append(Line(points: Self.oval(p(x, y), rx, ry ?? rx), isClosed: true)) }
    private mutating func line(_ q: (Double, Double)...) { lines.append(Line(points: q.map { p($0.0, $0.1) }, isClosed: false)) }
    private mutating func arrow(_ q: [(Double, Double)], _ s: Double) {
        let v = q.map { p($0.0, $0.1) }, tip = v[v.count - 1], u = (tip - v[v.count - 2]).unit
        lines.append(Line(points: v, isClosed: false))
        lines.append(Line(points: [tip - u * s + u.right * (s * 0.5), tip, tip - u * s - u.right * (s * 0.5)], isClosed: false))
    }

    init(_ kind: String, _ w: Double, _ d: Double) {
        self.w = w; self.d = d
        bodyPath = CGMutablePath(); linePath = CGMutablePath()
        draw(kind)
        for b in bodies { (bodyPath as! CGMutablePath).addLines(between: b.map(\.point)); (bodyPath as! CGMutablePath).closeSubpath() }
        for l in lines { (linePath as! CGMutablePath).addLines(between: l.points.map(\.point)); if l.isClosed { (linePath as! CGMutablePath).closeSubpath() } }
    }

    private mutating func seats(_ n: Int, from x: Double, to x2: Double, _ y: Double, _ y2: Double) { let s = (x2 - x) / Double(n); for i in 0..<n { box(x + Double(i) * s, y, x + Double(i + 1) * s, y2, 40) } }
    private mutating func bed(_ pillows: Int) {
        body(0, 0, w, d, 30)
        let g = w * 0.05, s = (w - g) / Double(pillows)
        for i in 0..<pillows { box(g + Double(i) * s, g, Double(i + 1) * s, min(d * 0.22, 450), 60) }
        let y = d * 0.3
        line((0, y), (w, y)); line((0, y + d * 0.09), (w, y + d * 0.09))
    }
    private mutating func cross(_ x: Double, _ y: Double, _ x2: Double, _ y2: Double) { line((x, y), (x2, y2)); line((x2, y), (x, y2)) }
    private mutating func steps(_ x: Double, _ y: Double, _ x2: Double, _ y2: Double, down: Bool) {
        // About 270 mm each
        let l = down ? y2 - y : x2 - x, n = min(60, max(1, Int((l / 270).rounded())))
        for i in 1..<max(2, n) where i < n { let t = l * Double(i) / Double(n); if down { line((x, y + t), (x2, y + t)) } else { line((x + t, y), (x + t, y2)) } }
    }
    private mutating func letter(_ s: String) {
        // A few strokes, so that every program can draw them
        let u = min(w, d) * 0.2, c = (w / 2, d / 2)
        switch s {
        case "T": line((c.0 - u, c.1 - u), (c.0 + u, c.1 - u)); line((c.0, c.1 - u), (c.0, c.1 + u))
        case "N": line((c.0 - u, c.1 + u), (c.0 - u, c.1 - u), (c.0 + u, c.1 + u), (c.0 + u, c.1 - u))
        default: line((c.0 - u, c.1 - u), (c.0 + u, c.1 + u)); line((c.0 + u, c.1 - u), (c.0 - u, c.1 + u))
        }
    }

    private mutating func draw(_ kind: String) {
        let m = min(w, d)
        switch kind {
        case "sofa2", "sofa3", "armchair":
            body(0, 0, w, d, 80)
            let arm = min(180, w * 0.14), back = min(240, d * 0.28)
            line((arm, d), (arm, back), (w - arm, back), (w - arm, d))
            seats(kind == "sofa3" ? 3 : kind == "sofa2" ? 2 : 1, from: arm, to: w - arm, back, d - 20)
        case "cornersofa":
            let t = min(900, 0.6 * m), b = t * 0.26
            body([p(0, 0), p(w, 0), p(w, t), p(t, t), p(t, d), p(0, d)])
            line((w, b), (b, b), (b, d))
            box(b, b, t, t, 40); seats(max(1, Int((w - t) / 700)), from: t, to: w, b, t)
            let n = max(1, Int((d - t) / 700)), s = (d - t) / Double(n)
            for i in 0..<n { box(b, t + Double(i) * s, t, t + Double(i + 1) * s, 40) }
        case "coffeetable", "table", "meeting", "island": body(0, 0, w, d, 40); box(m * 0.05, m * 0.05, w - m * 0.05, d - m * 0.05, 30)
        case "roundtable": body(Self.oval(.zero, w / 2, d / 2)); ring(w / 2, d / 2, w * 0.45, d * 0.45)
        case "tvboard": body(0, 0, w, d); box(w * 0.12, d * 0.25, w * 0.88, d * 0.42)
        case "shelf": body(0, 0, w, d); cross(0, 0, w, d)
        case "wardrobe": body(0, 0, w, d); line((w * 0.03, d * 0.5), (w * 0.97, d * 0.5)); for i in 1..<12 { let x = w * Double(i) / 12; line((x - w * 0.012, d * 0.2), (x + w * 0.012, d * 0.8)) }
        case "chair": body(0, d * 0.1, w, d, 70); box(0, 0, w, d * 0.14, 30)
        case "officechair": body(w * 0.12, d * 0.15, w * 0.88, d * 0.92, 90); box(w * 0.18, 0, w * 0.82, d * 0.15, 30); box(0, d * 0.3, w * 0.12, d * 0.75, 30); box(w * 0.88, d * 0.3, w, d * 0.75, 30)
        case "rug": body(0, 0, w, d); box(m * 0.06, m * 0.06, w - m * 0.06, d - m * 0.06)
        case "fireplace": body(0, 0, w, d, 40); ring(w / 2, d * 0.3, m * 0.14); line((w * 0.15, d * 0.85), (w * 0.85, d * 0.85))
        case "piano": body(0, 0, w, d); box(w * 0.04, d * 0.6, w * 0.96, d); for i in 1..<14 { let x = w * (0.04 + 0.92 * Double(i) / 14); line((x, d * 0.6), (x, d)) }
        case "bed", "bed180": bed(2)
        case "singlebed": bed(1)
        case "cot": body(0, 0, w, d); box(w * 0.07, d * 0.035, w * 0.93, d * 0.965); box(w * 0.2, d * 0.07, w * 0.8, d * 0.22, 40)
        case "nightstand": body(0, 0, w, d); ring(w / 2, d / 2, m * 0.28)
        case "drawers", "cupboard": body(0, 0, w, d); line((0, d * 0.88), (w, d * 0.88)); line((w * 0.4, d * 0.94), (w * 0.6, d * 0.94))
        case "basecabinet": body(0, 0, w, d); line((0, d * 0.94), (w, d * 0.94))
        case "cornercabinet": let t = min(600, 0.6 * m); body([p(0, 0), p(w, 0), p(w, t), p(t, t), p(t, d), p(0, d)]); line((0, 0), (t, t))
        case "sinkcabinet": body(0, 0, w, d); box(w * 0.08, d * 0.2, w * 0.56, d * 0.84, 50); ring(w * 0.32, d * 0.52, m * 0.05); for i in 0..<4 { line((w * (0.66 + 0.08 * Double(i)), d * 0.25), (w * (0.66 + 0.08 * Double(i)), d * 0.8)) }; line((w * 0.32, d * 0.08), (w * 0.32, d * 0.3))
        case "hob": body(0, 0, w, d); for (x, y, r) in [(0.28, 0.28, 0.13), (0.72, 0.28, 0.17), (0.28, 0.7, 0.17), (0.72, 0.7, 0.13)] { ring(w * x, d * y, m * r) }
        case "dishwasher": body(0, 0, w, d); line((0, d * 0.94), (w, d * 0.94)); ring(w / 2, d * 0.47, m * 0.3); cross(w / 2 - m * 0.2, d * 0.47 - m * 0.2, w / 2 + m * 0.2, d * 0.47 + m * 0.2)
        case "fridge": body(0, 0, w, d); line((0, d * 0.9), (w, d * 0.9)); for a in [0.0, 60, 120] { let u = V.direction(a) * (m * 0.24); line((w / 2 - u.x, d * 0.45 - u.y), (w / 2 + u.x, d * 0.45 + u.y)) }
        case "tallcabinet": body(0, 0, w, d); cross(0, 0, w, d)
        case "wallcabinet": body(0, 0, w, d); line((0, d), (w, 0))
        case "toilet": body(0, 0, w, d * 0.3, 30); body(Self.oval(p(w / 2, d * 0.64), w * 0.48, d * 0.36)); ring(w / 2, d * 0.66, w * 0.33, d * 0.26)
        case "bidet": body(Self.round(p(0, 0), p(w, d), w * 0.45)); ring(w / 2, d * 0.58, w * 0.33, d * 0.3); ring(w / 2, d * 0.16, m * 0.05)
        case "basin": body(0, 0, w, d, m * 0.2); ring(w / 2, d * 0.56, w * 0.38, d * 0.33); ring(w / 2, d * 0.56, m * 0.05); line((w / 2, d * 0.08), (w / 2, d * 0.35))
        case "bath": body(0, 0, w, d, 40); box(w * 0.04, d * 0.09, w * 0.96, d * 0.91, d * 0.35); ring(w * 0.16, d / 2, m * 0.05)
        case "shower": body(0, 0, w, d); cross(0, 0, w, d); ring(w / 2, d / 2, m * 0.06)
        case "washer": body(0, 0, w, d, 20); ring(w / 2, d * 0.52, m * 0.32); line((0, d * 0.12), (w, d * 0.12)); ring(w / 2, d * 0.52, m * 0.05)
        case "dryer": body(0, 0, w, d, 20); ring(w / 2, d * 0.52, m * 0.32); line((0, d * 0.12), (w, d * 0.12)); line((w * 0.35, d * 0.52), (w * 0.65, d * 0.52))
        case "radiator": body(0, 0, w, d); let n = min(60, max(2, Int(w / 80))); for i in 1..<n { line((w * Double(i) / Double(n), 0), (w * Double(i) / Double(n), d)) }
        case "boiler": body(Self.oval(.zero, w / 2, d / 2)); ring(w / 2, d / 2, w * 0.12, d * 0.12)
        case "desk": body(0, 0, w, d); box(w * 0.32, d * 0.12, w * 0.68, d * 0.2); box(w * 0.34, d * 0.55, w * 0.66, d * 0.78, 10)
        case "printer": body(0, 0, w, d, 20); box(w * 0.15, d * 0.15, w * 0.85, d * 0.6); box(w * 0.22, d * 0.68, w * 0.78, d * 0.92)
        case "stairs":
            body(0, 0, w, d); steps(0, 0, w, d, down: true); arrow([(w / 2, d * 0.97), (w / 2, d * 0.04)], m * 0.18)
        case "stairsl":
            let t = min(900, 0.6 * m)
            body([p(0, 0), p(w, 0), p(w, t), p(t, t), p(t, d), p(0, d)])
            steps(0, t, t, d, down: true); steps(t, 0, w, t, down: false)
            line((t, t), (0, t)); line((t, t), (0, t * 0.42)); line((t, t), (t * 0.42, 0)); line((t, t), (t, 0))
            arrow([(t / 2, d * 0.98), (t / 2, t / 2), (w * 0.97, t / 2)], t * 0.18)
        case "stairsu":
            let t = w * 0.47, y = min(t, d * 0.45)
            body(0, 0, w, d); line((t, y), (t, d)); line((w - t, y), (w - t, d)); line((0, y), (w, y)); steps(0, y, t, d, down: true); steps(w - t, y, w, d, down: true)
            arrow([(t / 2, d * 0.98), (t / 2, y / 2), (w - t / 2, y / 2), (w - t / 2, d * 0.97)], t * 0.18)
        case "spiral":
            body(Self.oval(.zero, w / 2, d / 2)); ring(w / 2, d / 2, m * 0.07)
            for i in 0..<16 { let u = V.direction(Double(i) * 22.5); line((w / 2 + u.x * m * 0.07, d / 2 + u.y * m * 0.07), (w / 2 + u.x * w / 2, d / 2 + u.y * d / 2)) }
        case "column": body(0, 0, w, d)
        case "roundcolumn": body(Self.oval(.zero, w / 2, d / 2))
        case "plant", "tree":
            // Leaves around a middle
            body((0..<72).map { let t = Double($0) * .pi / 36, k = 0.9 + 0.1 * cos(t * 9); return V(cos(t) * w / 2 * k, sin(t) * d / 2 * k) })
            for i in 0..<9 { let u = V.direction(Double(i) * 40); line((w / 2, d / 2), (w / 2 + u.x * w * 0.38, d / 2 + u.y * d * 0.38)) }
        case "car":
            body(0, 0, w, d, w * 0.25); box(w * 0.1, d * 0.42, w * 0.9, d * 0.8, w * 0.14)
            line((w * 0.1, d * 0.3), (w * 0.9, d * 0.3)); line((w * 0.1, d * 0.3), (w * 0.17, d * 0.44)); line((w * 0.9, d * 0.3), (w * 0.83, d * 0.44))
        case "bicycle": ring(w / 2, d * 0.19, w * 0.06, d * 0.19); ring(w / 2, d * 0.81, w * 0.06, d * 0.19); line((w / 2, d * 0.19), (w / 2, d * 0.81)); line((0, d * 0.28), (w, d * 0.28)); ring(w / 2, d * 0.62, w * 0.1, d * 0.05)
        case "box": body(0, 0, w, d); line((0, 0), (w, d))
        case "socket", "socket2", "cooker":
            // A half circle that is open to the room
            let arc = (0...12).map { V.direction(180 - Double($0) * 15) }, n = kind == "socket2" ? 2 : 1
            for i in 0..<n { let r = w * (n == 2 ? 0.34 : 0.46), y = d * (n == 2 && i == 1 ? 0.42 : 0.1); lines.append(Line(points: arc.map { p(w / 2, y) + V($0.x * r, $0.y * r) }, isClosed: false)) }
            line((w * 0.04, d * 0.1), (w * 0.96, d * 0.1)); line((w / 2, 0), (w / 2, d * 0.1))
            if kind == "cooker" { line((w * 0.3, d * 0.3), (w * 0.7, d * 0.3)) }
        case "switch": ring(w / 2, d * 0.3, m * 0.2); line((w * 0.62, d * 0.44), (w * 0.95, d * 0.95), (w * 0.7, d)); line((w / 2, 0), (w / 2, d * 0.1))
        case "ceilinglight": ring(w / 2, d / 2, w / 2, d / 2); let k = 0.3536; line((w * (0.5 - k), d * (0.5 - k)), (w * (0.5 + k), d * (0.5 + k))); line((w * (0.5 + k), d * (0.5 - k)), (w * (0.5 - k), d * (0.5 + k)))
        case "walllight": line((0, d * 0.05), (w, d * 0.05)); ring(w / 2, d * 0.55, m * 0.42); let k = m * 0.297; line((w / 2 - k, d * 0.55 - k), (w / 2 + k, d * 0.55 + k)); line((w / 2 + k, d * 0.55 - k), (w / 2 - k, d * 0.55 + k))
        case "data": box(0, 0, w, d); letter("N")
        case "aerial": box(0, 0, w, d); letter("T")
        case "board": body(0, 0, w, d); line((0, d), (w, 0))
        case "smoke": ring(w / 2, d / 2, w / 2, d / 2); ring(w / 2, d / 2, w * 0.18, d * 0.18)
        default: body(0, 0, w, d)
        }
    }

    // MARK: Kept

    private struct Key: Hashable { let kind: String, w, d: Double }
    private final class Shelf: @unchecked Sendable { let lock = NSLock(); var kept: [Key: Symbol] = [:] }
    private static let shelf = Shelf()
    public static func of(_ t: Thing) -> Symbol { of(t.kind, t.width, t.depth) }
    public static func of(_ kind: String, _ w: Double, _ d: Double) -> Symbol {
        let k = Key(kind: kind, w: w, d: d)
        shelf.lock.lock(); defer { shelf.lock.unlock() }
        if let s = shelf.kept[k] { return s }
        let s = Symbol(kind, w, d)
        if shelf.kept.count > 3000 { shelf.kept = [:] }
        shelf.kept[k] = s
        return s
    }
}
