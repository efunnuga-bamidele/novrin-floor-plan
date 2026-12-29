import CoreGraphics
import Foundation

/// The outline of one wall, cut to its neighbours.
public struct WallShape: Sendable {
    /// Always simple: both long sides keep their direction, and the ends never pass the middle.
    public let outline: [V]
    /// Where the two faces are seen to end. Side 1 is on the right when walking from `a` to `b`.
    let corners: [Corner: V]
    struct Corner: Hashable { let end: End, side: Int }
    public func corner(_ e: End, _ side: Int) -> V { corners[Corner(end: e, side: side)]! }
    /// The length of a face between its corners.
    public func length(side: Int) -> Double { corner(.a, side).distance(corner(.b, side)) }
}

/// An area that walls and columns close in.
public struct Area: Sendable, Equatable {
    /// The edge around it, and the edges of what stands in it.
    public let outer: [V], holes: [[V]]
    /// Square millimetres
    public let area: Double
    /// Along all faces, in millimetres.
    public let outline: Double
    init(_ f: Arrange.Free) {
        area = (Arrange.twice(f.outer) + f.holes.reduce(0) { $0 + Arrange.twice($1) }) / 2e6
        outer = FloorShape.simple(f.outer.map(\.v))
        holes = f.holes.map { FloorShape.simple($0.map(\.v)) }
        outline = ([outer] + holes).reduce(0) { $0 + Geo.outline($1) }
    }
    public var loops: [[V]] { [outer] + holes }
    public func contains(_ p: V) -> Bool { Geo.contains(outer, p) && !holes.contains { Geo.contains($0, p) } }
    /// Too small or too narrow for a room.
    var isGap: Bool { area < 50_000 || 2 * area / outline < 50 }
    func distance(_ p: V) -> Double { loops.reduce(Double.infinity) { m, l in l.indices.reduce(m) { min($0, Geo.distance(p, l[$1], l[($1 + 1) % l.count])) } } }
    /// A point well inside, for the name.
    public var middle: V {
        let b = Geo.box(outer)
        // The centre of the area, when it lies well inside
        var c = V.zero, twice = 0.0
        let o = outer[0]
        for i in outer.indices { let p = outer[i] - o, q = outer[(i + 1) % outer.count] - o, k = p.cross(q); c = c + (p + q) * (k / 3); twice += k }
        c = o + c * (1 / twice)
        var best = V(b.midX, b.midY), far = -1.0, step = V(b.width / 16, b.height / 16)
        func look(_ p: V) { if contains(p) { let d = distance(p); if d > far { far = d; best = p } } }
        for i in 1..<16 { for j in 1..<16 { look(V(b.minX + Double(i) * step.x, b.minY + Double(j) * step.y)) } }
        // Something thin and slanted: a step inwards from the longest edges
        if far < 0 {
            for i in outer.indices { let p = outer[i], q = outer[(i + 1) % outer.count]; for k in [1.0, 5, 20, 100] { look((p + q) * 0.5 + (q - p).unit.right * k) } }
        }
        for _ in 0..<6 {
            step = step * 0.5
            let m = best
            for i in -1...1 { for j in -1...1 { look(V(m.x + Double(i) * step.x, m.y + Double(j) * step.y)) } }
        }
        return contains(c) && distance(c) >= far * 0.7 ? c : best
    }
}

/// What follows from the walls and columns of a floor.
public struct FloorShape: Sendable {
    public private(set) var walls: [Int: WallShape] = [:]
    /// The triangles that close the outside of corners. The first point is the corner.
    private(set) var fills: [[V]] = []
    /// The body of all walls and columns: covered is on the right of the way.
    public private(set) var borders: [[V]] = []
    public private(set) var rooms: [Area] = []
    public private(set) var gaps: [Area] = []
    /// The rooms could not be found.
    public private(set) var hasFailed = false
    static let touch = 0.5

    public init(_ floor: Floor) { self.init(floor.solid) }
    init(_ s: Floor.Solid) {
        // What is no number, or beyond all limits, cannot be compared in 64 bits; the plan is refused after this
        func ok(_ p: V) -> Bool { abs(p.x) < Limits.reach * 1.1 && abs(p.y) < Limits.reach * 1.1 }
        guard s.walls.allSatisfy({ ok($0.a) && ok($0.b) && abs($0.thickness) <= Limits.thickness.upperBound }), s.columns.allSatisfy({ $0.footprint.allSatisfy(ok) }) else { hasFailed = true; return }
        let (shapes, fills) = Self.shapes(s.walls)
        walls = shapes
        self.fills = fills
        do throws(Arrange.Failure) {
            let a = try Arrange((s.walls.map { shapes[$0.id]!.outline } + fills + s.columns.map(\.footprint)).map { $0.map(P.init) })
            borders = a.borders.map { Self.simple($0.map(\.v)) }.filter { $0.count > 2 }
            for f in a.free { let r = Area(f); if r.outer.count < 3 { continue }; if r.isGap { gaps.append(r) } else { rooms.append(r) } }
            // An order that stays the same: from the top, then from the left
            rooms.sort { let p = $0.outer.min { $0.y != $1.y ? $0.y < $1.y : $0.x < $1.x }!, q = $1.outer.min { $0.y != $1.y ? $0.y < $1.y : $0.x < $1.x }!; return p.y != q.y ? p.y < q.y : p.x < q.x }
        } catch { hasFailed = true }
    }

    /// Without the points that lie on the way anyway.
    static func simple(_ p: [V]) -> [V] {
        var q = p, changed = true
        while changed, q.count > 3 {
            changed = false
            var i = 0
            while i < q.count, q.count > 3 {
                let a = q[(i + q.count - 1) % q.count], b = q[(i + 1) % q.count]
                if a != b, Geo.distance(q[i], a, b) < 0.004 { q.remove(at: i); changed = true } else { i += 1 }
            }
        }
        return q
    }

    // MARK: Outlines of walls

    /// Whether `p` lies on the middle line of the wall, but not at an end.
    static func isOn(_ p: V, _ w: Wall) -> Bool {
        let n = Geo.nearest(p, w.a, w.b)
        return n.point.distance(p) <= touch && p.distance(w.a) > touch && p.distance(w.b) > touch
    }

    private static func shapes(_ walls: [Wall]) -> ([Int: WallShape], [[V]]) {
        struct Arm { let wall: Int, end: End; let u: V; let half: Double; let through: Bool }
        var nodes: [V: [(Int, End)]] = [:], fills: [[V]] = []
        for (i, w) in walls.enumerated() { nodes[w.a, default: []].append((i, .a)); nodes[w.b, default: []].append((i, .b)) }
        typealias Corner = WallShape.Corner
        var body: [[Corner: V]] = Array(repeating: [:], count: walls.count), seen = body
        let boxes = walls.map { Geo.box([$0.a, $0.b]).insetBy(dx: -1, dy: -1) }
        for (node, ends) in nodes {
            var arms = ends.map { i, e in Arm(wall: i, end: e, u: e == .a ? walls[i].along : -walls[i].along, half: walls[i].thickness / 2, through: false) }
            for (i, w) in walls.enumerated() where boxes[i].contains(node.point) && isOn(node, w) {
                arms.append(Arm(wall: i, end: .a, u: w.along, half: w.thickness / 2, through: true))
                arms.append(Arm(wall: i, end: .b, u: -w.along, half: w.thickness / 2, through: true))
            }
            func square(_ a: Arm, right: Bool) -> V { node + a.u.right * (right ? a.half : -a.half) }
            func put(_ a: Arm, right: Bool, _ inner: V, _ visible: V) {
                guard !a.through else { return }
                // At the start the right hand is the right side of the wall, at its end it is the left one
                let c = Corner(end: a.end, side: (a.end == .a) == right ? 1 : -1)
                body[a.wall][c] = inner
                seen[a.wall][c] = visible
            }
            if arms.count == 1 { let a = arms[0]; for r in [true, false] { put(a, right: r, square(a, right: r), square(a, right: r)) }; continue }
            arms.sort { $0.u.degrees != $1.u.degrees ? $0.u.degrees < $1.u.degrees : ($0.wall, $0.through ? 1 : 0) < ($1.wall, $1.through ? 1 : 0) }
            for i in arms.indices {
                let a = arms[i], b = arms[(i + 1) % arms.count]
                if a.through, b.through, a.wall == b.wall { continue }
                let gap = Angle.whole(b.u.degrees - a.u.degrees), widest = 2 * max(a.half, b.half)
                /// A face, or for a wall that goes through its middle line, so that nothing can leak
                func line(_ m: Arm, right: Bool, inner: Bool) -> V { m.through ? walls[m.wall].a + m.u.right * (inner ? 0 : right ? m.half : -m.half) : square(m, right: right) }
                func meet(inner: Bool) -> V? {
                    let p = line(a, right: true, inner: inner), q = line(b, right: false, inner: inner)
                    if let m = Geo.meet(p, a.u, q, b.u) { return m }
                    return abs(gap - 180) < 90 && !a.through && !b.through && p.distance(q) < 0.01 ? p : nil
                }
                func fits(_ q: V, _ m: Arm) -> Bool {
                    if m.through { let w = walls[m.wall], t = (q - w.a).dot(w.along); return t > 0 && t < w.length }
                    let s = (q - node).dot(m.u)
                    return s >= -3 * widest && s <= min(3 * widest, walls[m.wall].length * 0.49)
                }
                if let q = meet(inner: true), fits(q, a), fits(q, b) {
                    let r = q.onGrid, v = (a.through || b.through ? meet(inner: false) : nil) ?? q
                    put(a, right: true, r, v)
                    put(b, right: false, r, v)
                } else {
                    let p = square(a, right: true), q = square(b, right: false)
                    // Inside a narrow corner the faces still meet, even if the outlines are not cut there
                    let v = gap < 180 ? meet(inner: false).flatMap { v in [a, b].allSatisfy { m in m.through || (0...walls[m.wall].length).contains((v - node).dot(m.u)) } ? v : nil } : nil
                    put(a, right: true, p, v ?? p)
                    put(b, right: false, q, v ?? q)
                    if gap > 180, !a.through, !b.through { fills.append([node, p, q]) }
                }
            }
        }
        var done: [Int: WallShape] = [:]
        for (i, w) in walls.enumerated() {
            func at(_ e: End, _ s: Int) -> V { body[i][Corner(end: e, side: s)] ?? w[e] + w.along.right * (Double(s) * w.thickness / 2) }
            for e in End.allCases { for s in [-1, 1] where seen[i][Corner(end: e, side: s)] == nil { seen[i][Corner(end: e, side: s)] = at(e, s) } }
            done[w.id] = WallShape(outline: [w.a, at(.a, 1), at(.b, 1), w.b, at(.b, -1), at(.a, -1)], corners: seen[i])
        }
        return (done, fills)
    }

    // MARK: Asking

    /// The parts of a face of a wall that can be seen, from corner to corner, as they are measured in the rooms.
    /// A face that goes on in the next wall of the same line is one length: that is what one measures there.
    public func faces(_ w: Wall, side: Int) -> [(V, V)] {
        let u = w.along, n = u.right * Double(side), o = w.a + n * (w.thickness / 2)
        var parts: [(Double, Double)] = []
        for l in borders { for i in l.indices {
            let p = l[i], q = l[(i + 1) % l.count], d = q - p
            // What is covered lies on the right of the way
            guard d.dot(u) * Double(side) < 0, abs(d.unit.cross(u)) < 0.001 else { continue }
            let s = (p - w.a).dot(u), t = (q - w.a).dot(u)
            let low = min(s, t), high = max(s, t)
            // It has to lie on this wall. Further on it may be a hair beside the line, since ends of walls are rounded
            func off(_ x: Double) -> Double { abs((p + d * ((x - s) / (t - s)) - o).dot(n)) }
            guard off(max(low, min(high, 0))) < 0.01, off(max(low, min(high, w.length))) < 0.01 else { continue }
            // Not what belongs only to another wall in the same line
            if min(high, w.length) - max(low, 0) > 0.01 { parts.append((low, high)) }
        } }
        return parts.sorted { $0.0 < $1.0 }.map { (o + u * $0.0, o + u * $0.1) }
    }
    public func room(at p: V) -> Int? { rooms.firstIndex { $0.contains(p) } }
}

extension Floor {
    /// Where a dimension holds on.
    public func point(_ a: Anchor, _ shape: FloorShape) -> V? {
        switch a {
        case .free(let p): return p
        case .wall(let id, let e, let side): return side == 0 ? wall(id)?[e] : shape.walls[id]?.corner(e, side)
        case .opening(let id, let e, let side):
            guard let o = opening(id), let w = wall(o.wall) else { return nil }
            return w.point(o.at + (e == .a ? -o.width / 2 : o.width / 2)) + w.along.right * (Double(side) * w.thickness / 2)
        case .thing(let id, let corner): guard let t = thing(id) else { return nil }; return corner == 4 ? t.at : t.corners[corner]
        }
    }
    /// The two points, the ends of the dimension line, and what is measured.
    public func measure(_ d: Dimension, _ shape: FloorShape) -> (from: V, to: V, lineFrom: V, lineTo: V, length: Double)? {
        guard let p = point(d.from, shape), let q = point(d.to, shape) else { return nil }
        var u: V
        switch d.direction {
        case .straight: u = (q - p).unit
        case .horizontal: u = V(q.x < p.x ? -1 : 1, 0)
        case .vertical: u = V(0, q.y < p.y ? -1 : 1)
        }
        if u == .zero { u = V(1, 0) }
        let n = u.right, l = p + n * d.place
        return (p, q, l, l + u * (q - p).dot(u), abs((q - p).dot(u)))
    }
    /// The hole in the wall, as seen from above.
    public func hole(_ o: Opening) -> [V]? {
        guard let w = wall(o.wall) else { return nil }
        let u = w.along, n = u.right * (w.thickness / 2), p = w.point(o.at - o.width / 2), q = w.point(o.at + o.width / 2)
        return [p - n, q - n, q + n, p + n]
    }
    /// The space that a door sweeps, one part for each leaf. Empty when it does not swing.
    public func swings(_ o: Opening, less: Double = 0) -> [[V]] {
        guard o.kind.swings, let w = wall(o.wall) else { return [] }
        let u = w.along, n = u.right * Double(o.side), face = n * (w.thickness / 2)
        func leaf(_ e: End, _ width: Double) -> [V] {
            let hinge = w.point(o.at + (e == .a ? -o.width / 2 : o.width / 2)) + face, shut = e == .a ? u : -u, r = width - less
            let h = hinge + (shut + n) * less
            return [h] + (0...12).map { i in let t = Double(i) * .pi / 24; return h + shut * (cos(t) * (r - less)) + n * (sin(t) * (r - less)) }
        }
        return o.kind == .double ? [leaf(.a, o.width / 2), leaf(.b, o.width / 2)] : [leaf(o.hinge, o.width)]
    }
}
