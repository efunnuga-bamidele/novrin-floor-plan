import Foundation

/// Where the pointer catches.
public struct Catch: Sendable, Equatable {
    public enum Kind: Sendable, Equatable { case end, wall(Int), corner, face, line, angle, grid, free }
    public var point: V
    public var kind: Kind
    /// Thin lines that show why.
    public var guides: [[V]] = []
    public var anchor: Anchor?
    public init(point: V, kind: Kind, guides: [[V]] = [], anchor: Anchor? = nil) { self.point = point; self.kind = kind; self.guides = guides; self.anchor = anchor }
}
public enum Snap {
    /// For the middle lines of walls. `from` is the point before, `step` the grid.
    public static func wall(_ p: V, reach r: Double, from: V?, step: Double, _ f: Floor, ignoring: Set<Int> = []) -> Catch {
        let walls = f.walls.filter { !ignoring.contains($0.id) }, ends = walls.flatMap { [$0.a, $0.b] }
        if let e = ends.min(by: { $0.distance(p) < $1.distance(p) }), e.distance(p) <= r, e != from { return Catch(point: e, kind: .end) }
        func on(_ q: V) -> Wall? { walls.first { Geo.distance(q, $0.a, $0.b) < 0.01 } }
        if let from, from.distance(p) > r {
            // Along the usual directions, 15° each
            let d = p - from, near = (d.degrees / 15).rounded() * 15, u = V.direction(near), off = abs(d.cross(u))
            if off <= max(r, d.length * 0.06) {
                let ray = [from, from + u * d.dot(u)]
                // To a wall that crosses the way
                let hits = walls.compactMap { w -> (V, Int)? in Geo.meet(from, u, w.a, w.along).flatMap { q in Geo.distance(q, w.a, w.b) < 0.01 && q.distance(p) <= r * 1.6 && q != from ? (q, w.id) : nil } }
                if let (q, id) = hits.min(by: { $0.0.distance(p) < $1.0.distance(p) }) { return Catch(point: q.onGrid, kind: .wall(id), guides: [ray]) }
                // As long as something else: in line with an end
                let lines = ends.compactMap { e -> V? in
                    let s = [Geo.meet(from, u, e, V(0, 1)), Geo.meet(from, u, e, V(1, 0))].compactMap { $0 }.min { $0.distance(p) < $1.distance(p) }
                    return s.flatMap { $0.distance(p) <= r && $0.distance(from) > 1 ? $0 : nil }
                }
                if let q = lines.min(by: { $0.distance(p) < $1.distance(p) }), let e = ends.first(where: { abs($0.x - q.x) < 0.01 || abs($0.y - q.y) < 0.01 }) { return Catch(point: q.onGrid, kind: .line, guides: [ray, [e, q]]) }
                let l = max(step, (d.dot(u) / step).rounded() * step)
                return Catch(point: (from + u * l).onGrid, kind: .angle, guides: [ray])
            }
        }
        if let w = walls.min(by: { Geo.distance(p, $0.a, $0.b) < Geo.distance(p, $1.a, $1.b) }), Geo.distance(p, w.a, w.b) <= max(r, w.thickness / 2) {
            // In steps from the start of that wall
            let s = min(w.length, max(0, ((p - w.a).dot(w.along) / step).rounded() * step))
            return Catch(point: w.point(s).onGrid, kind: .wall(w.id))
        }
        var q = V((p.x / step).rounded() * step, (p.y / step).rounded() * step), guides: [[V]] = []
        if let e = ends.min(by: { abs($0.x - p.x) < abs($1.x - p.x) }), abs(e.x - p.x) <= r * 0.7 { q.x = e.x; guides.append([e, q]) }
        if let e = ends.min(by: { abs($0.y - p.y) < abs($1.y - p.y) }), abs(e.y - p.y) <= r * 0.7 { q.y = e.y; guides.append([e, q]) }
        return Catch(point: q.onGrid, kind: guides.isEmpty ? .grid : .line, guides: guides.map { [$0[0], q] })
    }
    /// For what is measured between things that are seen: corners, faces of walls, doors, things.
    public static func seen(_ p: V, reach r: Double, step: Double, _ f: Floor, _ shape: FloorShape, withThings: Bool = true) -> Catch {
        var best: (Double, V, Anchor)?
        func offer(_ a: Anchor, _ bonus: Double = 0) { if let q = f.point(a, shape), q.distance(p) <= r, best == nil || q.distance(p) + bonus < best!.0 { best = (q.distance(p) + bonus, q, a) } }
        for w in f.walls where Geo.distance(p, w.a, w.b) <= w.thickness * 3 + r { for e in End.allCases { offer(.wall(w.id, e, side: 1)); offer(.wall(w.id, e, side: -1)); offer(.wall(w.id, e, side: 0), r * 0.3) } }
        if withThings {
            for o in f.openings { for e in End.allCases { for s in [-1, 1] { offer(.opening(o.id, e, side: s)) } } }
            for t in f.things where t.at.distance(p) <= hypot(t.width, t.depth) / 2 + r { for c in 0..<(t.isRound ? 0 : 4) { offer(.thing(t.id, corner: c), r * 0.1) }; offer(.thing(t.id, corner: 4), r * 0.2) }
        }
        if let b = best { return Catch(point: b.1, kind: .corner, anchor: b.2) }
        if let (q, d) = nearestFace(p, shape), d <= r { return Catch(point: q.onGrid, kind: .face, anchor: .free(q.onGrid)) }
        let q = V((p.x / step).rounded() * step, (p.y / step).rounded() * step).onGrid
        return Catch(point: q, kind: .grid, anchor: .free(q))
    }
    static func edges(_ shape: FloorShape) -> [(V, V)] { shape.borders.flatMap { l in l.indices.map { (l[$0], l[($0 + 1) % l.count]) } } }
    static func nearestFace(_ p: V, _ shape: FloorShape) -> (V, Double)? { edges(shape).map { e in let q = Geo.nearest(p, e.0, e.1).point; return (q, q.distance(p)) }.min { $0.1 < $1.1 } }

    /// A thing with its back to the wall that is nearest, when that is near.
    public static func turned(_ t: Thing, reach r: Double, _ shape: FloorShape) -> Thing {
        guard Library.kind(t.kind)?.hasBack == true else { return t }
        let near = edges(shape).filter { $0.0.distance($0.1) > min(t.width / 2, 200) }.map { ($0, Geo.distance(t.at, $0.0, $0.1)) }.min { $0.1 < $1.1 }
        guard let (e, d) = near, d <= t.depth / 2 + r * 2.5 else { return t }
        // The wall is on the right of the way, so away from it is left
        let n = -(e.1 - e.0).unit.right
        guard (t.at - e.0).dot(n) > -t.depth else { return t }
        var c = t
        c.angle = Grid.round(V(n.y, -n.x).degrees)
        return c
    }
    /// Moves a thing so that its sides touch the faces of walls, or line up with other things.
    public static func thing(_ t: Thing, reach r: Double, _ f: Floor, _ shape: FloorShape, ignoring: Set<Int> = []) -> (thing: Thing, guides: [[V]]) {
        let u = V.direction(t.angle), v = u.right
        var c = t, guides: [[V]] = [], best: [(Double, [V])?] = [nil, nil]
        let half = [t.width / 2, t.depth / 2], axes = [u, v]
        func offer(_ i: Int, _ by: Double, _ g: [V]) { if abs(by) <= r, best[i] == nil || abs(by) < abs(best[i]!.0) - 0.01 { best[i] = (by, g) } }
        for (a, b) in edges(shape) where Geo.distance(t.at, a, b) <= hypot(t.width, t.depth) / 2 + r {
            let d = (b - a).unit, n = d.right
            for i in 0..<2 {
                let k = axes[i].dot(n)
                guard abs(k) > 0.99999 else { continue }
                // The side that looks to the wall; and the thing must be beside this piece of it
                let other = axes[1 - i], span = [(a - t.at).dot(other), (b - t.at).dot(other)].sorted()
                guard span[0] < half[1 - i], span[1] > -half[1 - i] else { continue }
                offer(i, (a - t.at).dot(axes[i]) - (k > 0 ? half[i] : -half[i]), [a, b])
            }
        }
        for o in f.things where o.id != t.id && !ignoring.contains(o.id) && !o.isRound && !t.isRound && o.isElectric == t.isElectric && o.at.distance(t.at) <= (hypot(t.width, t.depth) + hypot(o.width, o.depth)) / 2 + r {
            let ou = V.direction(o.angle)
            for i in 0..<2 {
                let along = abs(ou.dot(axes[i])), size = along > 0.99999 ? o.width / 2 : along < 0.00001 ? o.depth / 2 : -1
                guard size > 0 else { continue }
                let m = (o.at - t.at).dot(axes[i])
                for (side, mine) in [(m + size, -half[i]), (m - size, half[i]), (m + size, half[i]), (m - size, -half[i])] { let s = o.at + axes[i] * (side - m); offer(i, side - mine, [s - axes[1 - i] * 400, s + axes[1 - i] * 400]) }
            }
        }
        for i in 0..<2 { if let b = best[i] { c.at = c.at + axes[i] * b.0; guides.append(b.1) } }
        c.at = c.at.onGrid
        return (c, guides)
    }
    /// The wall under the pointer, and where on it an opening of this width goes.
    public static func opening(_ p: V, width: Double, reach r: Double, _ f: Floor, _ shape: FloorShape, ignoring: Int? = nil) -> (wall: Int, at: Double, side: Int)? {
        let near = f.walls.filter { $0.length >= width }.map { ($0, Geo.distance(p, $0.a, $0.b)) }.filter { $0.1 <= $0.0.thickness / 2 + r * 1.5 }.min { $0.1 < $1.1 }
        guard let (w, _) = near else { return nil }
        var s = (p - w.a).dot(w.along)
        let side = (p - w.a).dot(w.along.right) >= 0 ? 1 : -1
        // The free piece of the face it is on, less a hand's width; its middle; or against another opening
        var marks: [Double] = []
        for (a, b) in shape.faces(w, side: side) {
            let x = (a - w.a).dot(w.along), y = (b - w.a).dot(w.along)
            guard x <= s, s <= y else { continue }
            marks += [(x + y) / 2, x + 100 + width / 2, y - 100 - width / 2]
        }
        if let m = marks.min(by: { abs($0 - s) < abs($1 - s) }), abs(m - s) <= r { s = m } else { s = (s / 10).rounded() * 10 }
        return (w.id, Grid.round(min(w.length - width / 2, max(width / 2, s))), side)
    }
}
