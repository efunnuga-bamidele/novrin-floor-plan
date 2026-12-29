import Foundation

/// Triangles with a colour each, ready for the 3D view. Here z goes up; millimetres.
public struct Mesh: Sendable {
    public struct Corner: Sendable { public let x, y, z, nx, ny, nz: Float; public let colour: UInt32 }
    public private(set) var corners: [Corner] = []
    public var isEmpty: Bool { corners.isEmpty }

    private mutating func triangle(_ a: (V, Double), _ b: (V, Double), _ c: (V, Double), _ n: (Double, Double, Double), _ colour: UInt32) {
        for (p, z) in [a, b, c] { corners.append(Corner(x: Float(p.x), y: Float(p.y), z: Float(z), nx: Float(n.0), ny: Float(n.1), nz: Float(n.2), colour: colour)) }
    }
    /// An upright body on a shape without hollows. `open` are sides that nobody sees.
    mutating func prism(_ shape: [V], _ z: Double, _ top: Double, _ colour: UInt32, open: Set<Int> = []) {
        guard shape.count > 2, top > z else { return }
        // Turning to the right as seen from above
        let isRight = Geo.area(shape) > 0
        for i in shape.indices where !open.contains(i) {
            let a = shape[i], b = shape[(i + 1) % shape.count], n = (b - a).unit.right * (isRight ? -1 : 1)
            if a == b { continue }
            triangle((a, z), (b, z), (b, top), (n.x, n.y, 0), colour)
            triangle((a, z), (b, top), (a, top), (n.x, n.y, 0), colour)
        }
        for i in 1..<shape.count - 1 {
            triangle((shape[0], top), (shape[i], top), (shape[i + 1], top), (0, 0, 1), colour)
            triangle((shape[0], z), (shape[i + 1], z), (shape[i], z), (0, 0, -1), colour)
        }
    }
}

/// The plan as bodies.
public enum Space {
    /// What is left of a length when pieces are taken out.
    static func without(_ holes: [(Double, Double)], from: Double, to: Double) -> [(Double, Double)] {
        holes.reduce([(from, to)]) { all, h in all.flatMap { p in [(p.0, min(p.1, h.0)), (max(p.0, h.1), p.1)] }.filter { $0.1 - $0.0 > 0.001 } }
    }
    /// The part of a shape without hollows between two distances along a wall.
    static func clip(_ shape: [V], from o: V, along u: V, _ low: Double, _ high: Double) -> [V] {
        func cut(_ p: [V], _ inside: (Double) -> Double) -> [V] {
            var q: [V] = []
            for i in p.indices {
                let a = p[i], b = p[(i + 1) % p.count], s = inside((a - o).dot(u)), t = inside((b - o).dot(u))
                if s >= 0 { q.append(a) }
                if (s > 0 && t < 0) || (s < 0 && t > 0) { q.append(a + (b - a) * (s / (s - t))) }
            }
            return q
        }
        var p = shape
        if low.isFinite { p = cut(p) { $0 - low } }
        if high.isFinite, p.count > 2 { p = cut(p) { high - $0 } }
        return p.count > 2 && abs(Geo.area(p)) > 0.01 ? p : []
    }
    static let wall: UInt32 = 0xF3EFE8, glass: UInt32 = 0x9CC4DC, frame: UInt32 = 0xFFFFFF, door: UInt32 = 0xC79A66

    /// Walls with their real holes, and columns.
    public static func walls(_ f: Floor, _ shape: FloorShape) -> Mesh {
        var m = Mesh()
        for w in f.walls {
            let top = w.height ?? f.height, mine = f.openings.filter { $0.wall == w.id }
            let marks = ([-.infinity, .infinity] + mine.flatMap { [$0.at - $0.width / 2, $0.at + $0.width / 2] }).sorted()
            for half in shape.halves(w) { for i in 1..<marks.count where marks[i] - marks[i - 1] > 0.001 {
                let part = clip(half, from: w.a, along: w.along, marks[i - 1], marks[i])
                guard !part.isEmpty else { continue }
                // The side on the middle line lies inside the wall
                let open = Set(part.indices.filter { k in [part[k], part[(k + 1) % part.count]].allSatisfy { abs(($0 - w.a).cross(w.along)) < 0.01 } })
                let holes = mine.filter { $0.at - $0.width / 2 < marks[i] - 0.0005 && $0.at + $0.width / 2 > marks[i - 1] + 0.0005 }.map { ($0.sill, $0.sill + $0.height) }
                for z in without(holes, from: 0, to: top) { m.prism(part, z.0, z.1, wall, open: open) }
            } }
        }
        let ends = f.walls.flatMap { w in [(w.a, w.height ?? f.height), (w.b, w.height ?? f.height)] }
        for t in shape.fills { m.prism(t, 0, ends.filter { $0.0 == t[0] }.map(\.1).min() ?? f.height, wall) }
        for t in f.things where t.isColumn { m.prism(t.footprint, t.z, t.z + t.height, tone(t)) }
        return m
    }
    /// Doors stand half open; windows have a frame.
    public static func leaves(_ f: Floor) -> Mesh {
        var m = Mesh()
        for o in f.openings {
            guard let w = f.wall(o.wall) else { continue }
            let u = w.along, n = u.right * Double(o.side), top = o.sill + o.height, a = o.at - o.width / 2, b = o.at + o.width / 2
            func bar(_ x: Double, _ y: Double, _ z: Double, _ z2: Double, _ thick: Double, _ colour: UInt32) { let p = w.point(x), q = w.point(y), k = n * (thick / 2); m.prism([p - k, q - k, q + k, p + k], z, z2, colour) }
            switch o.kind {
            case .opening: break
            case .window:
                let e = min(60, o.width / 5), h = min(60, o.height / 5)
                bar(a, b, o.sill, o.sill + h, 70, frame); bar(a, b, top - h, top, 70, frame); bar(a, a + e, o.sill + h, top - h, 70, frame); bar(b - e, b, o.sill + h, top - h, 70, frame)
                if o.width > 900 { bar(o.at - e / 2, o.at + e / 2, o.sill + h, top - h, 70, frame) }
            case .sliding:
                let way = (o.hinge == .a ? -1.0 : 1) * o.width * 0.7, k = n * (w.thickness / 2 + 25), t = n * 20, p = w.point(a + way) + k, q = w.point(b + way) + k
                m.prism([p - t, q - t, q + t, p + t], o.sill + 5, top, door)
            case .door, .double:
                func leaf(_ e: End, _ width: Double) {
                    let hinge = w.point(e == .a ? a : b) + n * (w.thickness / 2), shut = e == .a ? u : -u, d = (shut * 0.35 + n).unit, t = d.right * 20
                    m.prism([hinge - t, hinge + d * width - t, hinge + d * width + t, hinge + t], o.sill + 5, top, door)
                }
                if o.kind == .double { leaf(.a, o.width / 2); leaf(.b, o.width / 2) } else { leaf(o.hinge, o.width) }
            }
        }
        return m
    }
    private static func tone(_ t: Thing) -> UInt32 { UInt32(t.colour.isEmpty ? Library.kind(t.kind)?.tone ?? "C4C7CE" : t.colour, radix: 16) ?? 0xC4C7CE }
    private static func shade(_ c: UInt32, _ k: Double) -> UInt32 { [16, 8, 0].reduce(0) { $0 | UInt32(min(255, Double(c >> UInt32($1) & 255) * k)) << UInt32($1) } }

    /// Simple bodies for the things. `x`, `y` and `z` go from 0 to 1.
    public static func things(_ f: Floor, electric: Bool) -> Mesh {
        var m = Mesh()
        for t in f.things where !t.isColumn && (electric || !t.isElectric) {
            let c = tone(t), w = t.width, d = t.depth, h = t.height
            func at(_ x: Double, _ y: Double) -> V { t.place(V((x - 0.5) * w, (y - 0.5) * d)) }
            func box(_ x: Double, _ y: Double, _ x2: Double, _ y2: Double, _ z: Double, _ z2: Double, _ k: UInt32) { m.prism([at(x, y), at(x2, y), at(x2, y2), at(x, y2)], t.z + z * h, t.z + z2 * h, k) }
            func round(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double, _ z: Double, _ z2: Double, _ k: UInt32, _ n: Int = 20) { m.prism((0..<n).map { let a = 2 * Double.pi * Double($0) / Double(n); return at(x + cos(a) * rx, y + sin(a) * ry) }, t.z + z * h, t.z + z2 * h, k) }
            func legs(_ z: Double) { let a = min(0.12, 60 / w), b = min(0.12, 60 / d); for x in [0.03, 0.97 - a] { for y in [0.03, 0.97 - b] { box(x, y, x + a, y + b, 0, z, shade(c, 0.8)) } } }
            switch t.kind {
            case "sofa2", "sofa3", "armchair": box(0.1, 0.2, 0.9, 1, 0.1, 0.55, c); box(0, 0, 1, 0.26, 0.05, 1, shade(c, 0.92)); box(0, 0.26, 0.12, 1, 0.05, 0.75, shade(c, 0.92)); box(0.88, 0.26, 1, 1, 0.05, 0.75, shade(c, 0.92))
            case "cornersofa":
                let k = min(900, 0.6 * min(w, d)), a = k / w, b = k / d
                box(0, 0, 1, b, 0.1, 0.55, c); box(0, b, a, 1, 0.1, 0.55, c); box(0, 0, 1, b * 0.26, 0.1, 1, shade(c, 0.92)); box(0, b * 0.26, a * 0.26, 1, 0.1, 1, shade(c, 0.92))
            case "table", "coffeetable", "desk", "meeting": box(0, 0, 1, 1, 0.94, 1, c); legs(0.94)
            case "roundtable": round(0.5, 0.5, 0.5, 0.5, 0.94, 1, c, 32); round(0.5, 0.5, 0.06, 0.06, 0.04, 0.94, shade(c, 0.8)); round(0.5, 0.5, 0.25, 0.25, 0, 0.04, shade(c, 0.8))
            case "chair": box(0, 0.1, 1, 1, 0.48, 0.54, c); legs(0.48); box(0, 0, 1, 0.1, 0.48, 1, c)
            case "officechair": box(0.12, 0.15, 0.88, 0.92, 0.42, 0.52, c); box(0.18, 0, 0.82, 0.14, 0.5, 1, c); round(0.5, 0.52, 0.05, 0.05, 0.05, 0.42, shade(c, 0.7)); round(0.5, 0.52, 0.42, 0.42, 0, 0.05, shade(c, 0.7), 5)
            case "bed", "bed180", "singlebed", "cot":
                box(0, 0, 1, 1, 0.1, 0.6, shade(0xB98B5E, 1)); box(0.02, 0.03, 0.98, 0.98, 0.6, 1, c)
                let n = t.kind.hasPrefix("bed") ? 2 : 1
                for i in 0..<n { box((Double(i) + 0.1) / Double(n), 0.05, (Double(i) + 0.9) / Double(n), 0.2, 1, 1.18, 0xFFFFFF) }
                box(0, 0, 1, 0.03, 0, 1.8, 0xB98B5E)
            case "tvboard": box(0, 0, 1, 1, 0.1, 1, c); box(0.12, 0.3, 0.88, 0.42, 1.1, 2.6, 0x22252B)
            case "basecabinet", "dishwasher", "washer", "dryer", "island", "drawers", "nightstand": box(0.01, 0, 0.99, 0.96, 0, 0.955, c); box(0, 0, 1, 1, 0.955, 1, shade(c, 0.78))
            case "sinkcabinet": box(0.01, 0, 0.99, 0.96, 0, 0.955, c); box(0, 0, 1, 1, 0.955, 1, shade(c, 0.78)); box(0.08, 0.2, 0.56, 0.84, 1, 1.004, 0x8D939C); box(0.3, 0.06, 0.34, 0.12, 1, 1.3, 0x8D939C)
            case "hob": box(0.01, 0, 0.99, 0.96, 0, 0.955, c); box(0, 0, 1, 1, 0.955, 1, 0x22252B); for (x, y) in [(0.28, 0.28), (0.72, 0.28), (0.28, 0.72), (0.72, 0.72)] { round(x, y, 0.15, 0.15, 1, 1.004, 0x5B4040) }
            case "cornercabinet": let k = min(600, 0.6 * min(w, d)); box(0, 0, 1, k / d, 0, 1, c); box(0, k / d, k / w, 1, 0, 1, c)
            case "toilet": box(0, 0, 1, 0.28, 0, 1.9, c); round(0.5, 0.64, 0.4, 0.3, 0, 0.9, c); round(0.5, 0.64, 0.48, 0.36, 0.9, 1, shade(c, 0.93))
            case "basin": box(0, 0, 1, 1, 0.8, 1, c); box(0.35, 0, 0.65, 0.45, 0, 0.8, c); round(0.5, 0.56, 0.36, 0.3, 1, 1.004, shade(c, 0.82))
            case "bath": box(0, 0, 1, 1, 0, 1, c); box(0.05, 0.1, 0.95, 0.9, 1, 1.004, 0xBBD8E6)
            case "shower": box(0, 0, 1, 1, 0, 0.03, 0xF4F6F8); box(0.48, 0, 0.52, 0.04, 0.03, 1, 0x8D939C); box(0.4, 0.02, 0.6, 0.2, 0.98, 1, 0x8D939C)
            case "stairs": let n = max(2, Int((h / 185).rounded())); for i in 0..<n { box(0, 1 - Double(i + 1) / Double(n), 1, 1 - Double(i) / Double(n), max(0, Double(i - 1) / Double(n)), Double(i + 1) / Double(n), c) }
            case "stairsl":
                let k = min(900, 0.6 * min(w, d)), a = k / w, b = k / d, n = max(6, Int((h / 185).rounded())), one = max(1, Int((Double(n - 3) * (d - k) / (d - k + w - k)).rounded())), two = max(1, n - 3 - one)
                func z(_ i: Int) -> (Double, Double) { (max(0, Double(i - 1) / Double(one + two + 3)), Double(i + 1) / Double(one + two + 3)) }
                for i in 0..<one { let s = (1 - b) / Double(one); box(0, 1 - Double(i + 1) * s, a, 1 - Double(i) * s, z(i).0, z(i).1, c) }
                for (i, p) in [[at(a, b), at(0, b), at(0, b * 0.42)], [at(a, b), at(0, b * 0.42), at(0, 0), at(a * 0.42, 0)], [at(a, b), at(a * 0.42, 0), at(a, 0)]].enumerated() { m.prism(p, t.z + z(one + i).0 * h, t.z + z(one + i).1 * h, c) }
                for i in 0..<two { let s = (1 - a) / Double(two), j = one + 3 + i; box(a + Double(i) * s, 0, a + Double(i + 1) * s, b, z(j).0, z(j).1, c) }
            case "stairsu":
                let k = 0.47, y = min(k * w, d * 0.45) / d, n = max(5, Int((h / 185).rounded())), one = (n - 1) / 2, two = n - 1 - one, s = (1 - y) / Double(one), r = (1 - y) / Double(two), q = Double(n)
                for i in 0..<one { box(0, 1 - Double(i + 1) * s, k, 1 - Double(i) * s, max(0, Double(i - 1) / q), Double(i + 1) / q, c) }
                box(0, 0, 1, y, Double(one) / q, Double(one + 1) / q, c)
                for i in 0..<two { box(1 - k, y + Double(i) * r, 1, y + Double(i + 1) * r, Double(one + i) / q, Double(one + i + 2) / q, c) }
            case "spiral":
                let n = max(8, Int((h / 200).rounded()))
                round(0.5, 0.5, 0.05, 0.05, 0, 1, shade(c, 0.6))
                for i in 0..<n { let a = Double(i) * 330 / Double(n), e = 330 / Double(n), p = V.direction(a) * 0.5, q = V.direction(a + e) * 0.5; m.prism([at(0.5, 0.5), at(0.5 + p.x, 0.5 + p.y), at(0.5 + q.x, 0.5 + q.y)], t.z + (Double(i + 1) / Double(n) - 0.02) * h, t.z + Double(i + 1) / Double(n) * h, c) }
            case "plant", "tree": round(0.5, 0.5, 0.08, 0.08, 0, 0.4, 0x7A5A3C, 8); for (r, z, z2) in [(0.38, 0.3, 0.45), (0.5, 0.45, 0.75), (0.32, 0.75, 1.0)] { round(0.5, 0.5, r, r, z, z2, shade(c, 0.85 + z * 0.3), 12) }
            case "car": box(0, 0, 1, 1, 0.15, 0.6, c); box(0.08, 0.3, 0.92, 0.85, 0.6, 1, 0x3A4450); for y in [0.1, 0.75] { for x in [0.0, 0.88] { box(x, y, x + 0.12, y + 0.15, 0, 0.4, 0x22252B) } }
            case "bicycle": for y in [0.0, 0.62] { box(0.46, y, 0.54, y + 0.38, 0, 0.62, 0x22252B) }; box(0.45, 0.2, 0.55, 0.8, 0.5, 0.58, c); box(0, 0.26, 1, 0.3, 0.95, 1, c); box(0.4, 0.58, 0.6, 0.68, 0.85, 0.92, 0x22252B)
            default: if t.isRound { round(0.5, 0.5, 0.5, 0.5, 0, 1, c, 28) } else { box(0, 0, 1, 1, 0, 1, c) }
            }
        }
        return m
    }
}
extension Mesh {
    public static func + (a: Mesh, b: Mesh) -> Mesh { var m = a; m.corners += b.corners; return m }
}
