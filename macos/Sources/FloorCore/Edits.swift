import Foundation

extension Floor {
    /// Four walls around an inside of exactly this size. Where a wall already has its face there, it is used, and what goes on from it is as thick as it is.
    public mutating func addRoom(_ p: V, _ q: V, thickness t: Double, newID: () -> Int) {
        let a = V(min(p.x, q.x), min(p.y, q.y)).onGrid, b = V(max(p.x, q.x), max(p.y, q.y)).onGrid
        // Clockwise: top, right, bottom, left. The inside is on the right.
        let c = [a, V(b.x, a.y), b, V(a.x, b.y)], old = walls
        func side(_ i: Int) -> (u: V, out: V, l: Double, there: [Wall]) {
            let u = (c[(i + 1) % 4] - c[i]).unit, out = -u.right, l = c[i].distance(c[(i + 1) % 4])
            let there = old.filter { w in
                guard abs(w.along.cross(u)) < 1e-6, abs((w.a - c[i]).dot(out) - w.thickness / 2) < 1 else { return false }
                let s = [(w.a - c[i]).dot(u), (w.b - c[i]).dot(u)]
                return s.max()! > 1 && s.min()! < l - 1
            }
            return (u, out, l, there)
        }
        let s = (0..<4).map(side)
        /// How far out the middle line is at this place of a side, and how thick a wall there is: as the nearest one in the same line
        func line(_ i: Int, _ x: Double) -> (out: Double, thickness: Double) {
            func away(_ w: Wall) -> Double { let y = [(w.a - c[i]).dot(s[i].u), (w.b - c[i]).dot(s[i].u)].sorted(); return max(y[0] - x, x - y[1], 0) }
            guard let w = s[i].there.min(by: { away($0) < away($1) }) else { return (t / 2, t) }
            return ((w.a - c[i]).dot(s[i].out), w.thickness)
        }
        /// Along side `i`, from its corner: where the middle lines of the sides before and after are
        func ends(_ i: Int) -> (Double, Double) { let j = (i + 3) % 4, k = (i + 1) % 4; return (-line(j, s[j].l).out, s[i].l + line(k, 0).out) }
        for i in 0..<4 {
            let u = s[i].u
            // What is there already is left out
            var parts = [ends(i)]
            for w in s[i].there {
                let x = [(w.a - c[i]).dot(u), (w.b - c[i]).dot(u)].sorted()
                parts = parts.flatMap { p in [(p.0, min(p.1, x[0])), (max(p.0, x[1]), p.1)] }.filter { $0.1 - $0.0 > 1 }
            }
            for x in parts { let m = line(i, (x.0 + x.1) / 2), o = c[i] + s[i].out * m.out, w = Wall(id: newID(), (o + u * x.0).onGrid, (o + u * x.1).onGrid, thickness: m.thickness); if w.length >= Limits.wallLength.lowerBound { walls.append(w) } }
        }
    }
    /// Takes objects out, and what cannot be without them.
    public mutating func delete(_ gone: Set<Int>) {
        walls.removeAll { gone.contains($0.id) }
        let left = Set(walls.map(\.id))
        openings.removeAll { gone.contains($0.id) || !left.contains($0.wall) }
        things.removeAll { gone.contains($0.id) }
        notes.removeAll { gone.contains($0.id) }
        dimensions.removeAll { gone.contains($0.id) }
    }
    /// Copies of the objects, moved by `d`. Doors are copied only with their wall, or along it.
    public mutating func duplicate(_ ids: Set<Int>, by d: V, newID: () -> Int) -> Set<Int> {
        var new: [Int: Int] = [:]
        for w in walls where ids.contains(w.id) { let i = newID(); new[w.id] = i; walls.append(Wall(id: i, w.a + d, w.b + d, thickness: w.thickness, height: w.height)) }
        for o in openings where ids.contains(o.id) || new[o.wall] != nil {
            var at = o.at
            if new[o.wall] == nil {
                // Beside the first one, where there is room
                guard let l = wall(o.wall)?.length else { continue }
                at = o.at + o.width + 100
                if at + o.width / 2 > l { at = o.at - o.width - 100 }
                if at - o.width / 2 < 0 { continue }
            }
            let i = newID()
            new[o.id] = i
            openings.append(Opening(id: i, wall: new[o.wall] ?? o.wall, kind: o.kind, at: at, width: o.width, height: o.height, sill: o.sill, hinge: o.hinge, side: o.side))
        }
        for t in things where ids.contains(t.id) {
            let i = newID()
            new[t.id] = i
            var c = Thing(id: i, kind: t.kind, at: t.at + d, angle: t.angle, width: t.width, depth: t.depth, height: t.height, z: t.z)
            c.isMirrored = t.isMirrored; c.name = t.name; c.colour = t.colour
            things.append(c)
        }
        for n in notes where ids.contains(n.id) { let i = newID(); new[n.id] = i; notes.append(Note(id: i, at: n.at + d, text: n.text, size: n.size, angle: n.angle)) }
        return Set(new.values)
    }
    /// Moves everything that is named; doors along their wall.
    public mutating func move(_ ids: Set<Int>, by d: V) throws(Refusal) {
        let mine = Set(walls.lazy.map(\.id).filter(ids.contains))
        if mine.count == 1, ids.count == 1 { return try move(wall: mine.first!, by: d) }
        if !mine.isEmpty { try move(walls: mine, by: d) }
        for i in openings.indices where ids.contains(openings[i].id) && !mine.contains(openings[i].wall) {
            guard let w = wall(openings[i].wall) else { continue }
            let half = openings[i].width / 2
            openings[i].at = Grid.round(min(w.length - half, max(half, openings[i].at + d.dot(w.along))))
        }
        for i in things.indices where ids.contains(things[i].id) { things[i].at = (things[i].at + d).onGrid }
        for i in notes.indices where ids.contains(notes[i].id) { notes[i].at = (notes[i].at + d).onGrid }
        for i in dimensions.indices {
            // Free points go along only with their dimension
            guard ids.contains(dimensions[i].id) else { continue }
            if case .free(let p) = dimensions[i].from { dimensions[i].from = .free((p + d).onGrid) }
            if case .free(let p) = dimensions[i].to { dimensions[i].to = .free((p + d).onGrid) }
        }
    }
    /// Turns things around the middle of all of them.
    public mutating func turn(_ ids: Set<Int>, by degrees: Double) {
        let mine = things.filter { ids.contains($0.id) }
        guard !mine.isEmpty else { return }
        let b = Geo.box(mine.flatMap(\.corners)), m = mine.count == 1 ? mine[0].at : V(b.midX, b.midY)
        for i in things.indices where ids.contains(things[i].id) { things[i].at = (m + (things[i].at - m).turned(degrees)).onGrid; things[i].angle = Grid.round(Angle.whole(things[i].angle + degrees)) }
        for i in notes.indices where ids.contains(notes[i].id) { notes[i].angle = Grid.round(Angle.whole(notes[i].angle + degrees)) }
    }
    /// What is around everything that is drawn.
    public func box(_ shape: FloorShape) -> CGRect {
        var r = Geo.box(shape.borders.joined())
        if shape.borders.isEmpty { r = Geo.box(shape.walls.values.flatMap(\.outline)) }
        for t in things { r = r.union(Geo.box(t.corners)) }
        for o in openings { for s in swings(o) { r = r.union(Geo.box(s)) } }
        for n in notes {
            let lines = n.text.split(separator: "\n", omittingEmptySubsequences: false), w = lines.map { Letters.width(String($0), n.size / Letters.cap) }.max() ?? 0, h = Double(lines.count) * n.size * 1.7
            r = r.union(Geo.box([V(0, -n.size * 1.4), V(w, -n.size * 1.4), V(w, h - n.size), V(0, h - n.size)].map { n.at + $0.turned(n.angle) }))
        }
        for d in dimensions { if let m = measure(d, shape) { r = r.union(Geo.box([m.from, m.to, m.lineFrom, m.lineTo]).insetBy(dx: -250, dy: -250)) } }
        return r
    }
}
extension Project {
    /// A new floor above all others, empty or with the walls, stairs and columns of the top one.
    public mutating func addFloor(copyWalls: Bool) -> Int {
        var next = nextID
        func newID() -> Int { defer { next += 1 }; return next }
        var f = Floor(id: newID(), name: floors.count == 1 ? "Upper floor" : "Floor \(floors.count + 1)")
        if let top = floors.last {
            f.height = top.height
            if copyWalls {
                f.walls = top.walls
                f.things = top.things.filter { $0.isColumn || $0.kind.hasPrefix("sta") || $0.kind == "spiral" }
                f.walls = f.walls.map { Wall(id: newID(), $0.a, $0.b, thickness: $0.thickness, height: $0.height) }
                f.things = f.things.map { t in var c = Thing(id: newID(), kind: t.kind, at: t.at, angle: t.angle, width: t.width, depth: t.depth, height: t.height, z: t.z); c.isMirrored = t.isMirrored; c.colour = t.colour; return c }
            }
        }
        floors.append(f)
        return f.id
    }
}
