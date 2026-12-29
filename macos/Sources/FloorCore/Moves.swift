import Foundation

/// A change that is not possible, in words for the user.
public struct Refusal: Error, Equatable, Sendable { public let text: String; public init(_ t: String) { text = t } }

extension Floor {
    struct EndOf: Hashable { let wall: Int, end: End }
    private func ends(at p: V) -> [EndOf] { walls.flatMap { w in End.allCases.filter { w[$0] == p }.map { EndOf(wall: w.id, end: $0) } } }
    /// Whether two directions lie in one line, within a thousandth.
    private static func same(_ u: V, _ v: V) -> Bool { abs(u.cross(v)) < 0.001 }

    // MARK: Moving

    /// Walls that go on in a straight line belong together when one of them moves.
    private func run(_ id: Int) -> Set<Int> {
        var all: Set<Int> = [id], queue = [id]
        while let i = queue.popLast(), let w = wall(i) {
            for e in End.allCases { for o in ends(at: w[e]) where !all.contains(o.wall) { if let n = wall(o.wall), Self.same(n.along, w.along), abs((n[o.end.other] - w.a).cross(w.along)) < 1 { all.insert(o.wall); queue.append(o.wall) } } }
        }
        return all
    }
    /// A wall whose ends touch something moves only across itself.
    public func isHeld(_ id: Int) -> Bool {
        guard let w = wall(id) else { return false }
        return End.allCases.contains { e in ends(at: w[e]).count > 1 || walls.contains { $0.id != id && FloorShape.isOn(w[e], $0) } } || walls.contains { o in o.id != id && End.allCases.contains { FloorShape.isOn(o[$0], w) } }
    }
    /// Moves one wall with everything that hangs on it. The movement along itself is left out when it is held.
    public mutating func move(wall id: Int, by d: V) throws(Refusal) {
        guard let w = wall(id) else { return }
        let n = w.along.right
        try shift(run(id), by: isHeld(id) ? n * d.dot(n) : d)
    }
    /// Moves several walls as one piece. The walls around them follow.
    public mutating func move(walls ids: Set<Int>, by d: V) throws(Refusal) { try shift(ids, by: d) }

    private mutating func shift(_ group: Set<Int>, by d: V) throws(Refusal) {
        var new: [EndOf: V] = [:]
        for w in walls where group.contains(w.id) {
            for e in End.allCases where new[EndOf(wall: w.id, end: e)] == nil {
                let p = w[e], here = ends(at: p), mine = here.filter { group.contains($0.wall) }.compactMap { wall($0.wall)?.along }, others = here.filter { !group.contains($0.wall) }.compactMap { wall($0.wall)?.along }
                var q = p + d
                // All of the group at this point in one line, and the others too: the corner slides along the others
                let isLine = mine.allSatisfy { Self.same($0, mine[0]) }
                if let under = walls.first(where: { !group.contains($0.id) && FloorShape.isOn(p, $0) }) {
                    if isLine, let m = Geo.meet(p + d, mine[0], under.a, under.along) { q = m }
                    let t = (q - under.a).dot(under.along)
                    guard Geo.distance(q, under.a, under.b) <= FloorShape.touch, t >= 0, t <= under.length else { throw Refusal("The wall would leave the one it ends on.") }
                } else if let o = others.first, others.allSatisfy({ Self.same($0, o) }), isLine, let m = Geo.meet(p + d, mine[0], p, o) { q = m }
                for x in here { new[x] = q.onGrid }
            }
        }
        try follow(new)
    }
    /// Moves a corner, or a free end, with all walls that meet there.
    public mutating func move(corner p: V, to q: V) throws(Refusal) { try follow(Dictionary(uniqueKeysWithValues: ends(at: p).map { ($0, q.onGrid) }), mayTurn: true) }

    /// Gives the wall another length by moving its end `e`, together with the wall there.
    public mutating func set(length l: Double, of id: Int, moving e: End) throws(Refusal) {
        guard let w = wall(id) else { return }
        guard Limits.wallLength.contains(l) else { throw Refusal("A wall is at least 10 mm long.") }
        let p = w[e], d = (e == .b ? w.along : -w.along) * (l - w.length), here = ends(at: p).filter { $0.wall != id }
        if d.length < 0.0005 { return }
        let across = here.filter { !Self.same(wall($0.wall)!.along, w.along) }
        if let under = walls.first(where: { $0.id != id && FloorShape.isOn(p, $0) }) { return try shift(run(under.id), by: d) }
        guard let first = across.first else { return try follow(Dictionary(uniqueKeysWithValues: ends(at: p).map { ($0, (p + d).onGrid) })) }
        let all = run(first.wall)
        guard across.allSatisfy({ all.contains($0.wall) }) else { return try follow(Dictionary(uniqueKeysWithValues: ends(at: p).map { ($0, (p + d).onGrid) })) }
        // Moved so far across itself that the corner arrives where it should
        try shift(all, by: d)
    }
    /// Gives a face of the wall, as seen in the room, another length. Refuses when that is not exactly possible.
    public mutating func set(faceLength l: Double, of id: Int, side: Int, moving e: End) throws(Refusal) {
        var f = self
        for _ in 0..<4 {
            guard let w = f.wall(id) else { return }
            let parts = FloorShape(f).faces(w, side: side)
            guard parts.count == 1 else { throw Refusal("Other walls end on this side. Change the length of one of them, or of the middle line.") }
            let now = parts[0].0.distance(parts[0].1)
            if abs(now - l) < 0.005 { self = f; return }
            guard w.length + l - now >= Limits.wallLength.lowerBound else { throw Refusal("That is too short for this wall.") }
            try f.set(length: w.length + l - now, of: id, moving: e)
        }
        throw Refusal("This side cannot get exactly that length by moving this end. Try the other end, or the next wall.")
    }

    /// Puts ends of walls elsewhere. Walls that end on a changed wall follow, and doors keep their place.
    private mutating func follow(_ given: [EndOf: V], mayTurn: Bool = false) throws(Refusal) {
        let old = Dictionary(uniqueKeysWithValues: walls.map { ($0.id, $0) })
        var new = old, moved = Set(given.keys)
        for (e, p) in given { new[e.wall]![e.end] = p }
        var queue = Set(given.keys.map(\.wall)).sorted(), rounds = 0
        while !queue.isEmpty {
            let id = queue.removeFirst(), was = old[id]!, now = new[id]!
            rounds += 1
            guard rounds <= walls.count * 4 + 8 else { throw Refusal("The walls hang together in a way that cannot move here.") }
            for w in walls where w.id != id { for e in End.allCases where !moved.contains(EndOf(wall: w.id, end: e)) && FloorShape.isOn(w[e], was) {
                let p = w[e], near = Geo.nearest(p, now.a, now.b)
                if near.point.distance(p) <= FloorShape.touch { continue }
                var q = now.a + (now.b - now.a) * ((p - was.a).dot(was.along) / was.length)
                if let m = Geo.meet(new[w.id]![e.other], w.along, now.a, now.along) { q = m }
                guard Geo.distance(q, now.a, now.b) <= FloorShape.touch else { throw Refusal("Another wall ends there.") }
                for o in ends(at: p) { new[o.wall]![o.end] = q.onGrid; moved.insert(o); if !queue.contains(o.wall) { queue.append(o.wall) } }
            } }
        }
        // What was joined stays joined, apart from the corner that was taken away on purpose
        for w in walls { for e in End.allCases {
            let me = EndOf(wall: w.id, end: e)
            if mayTurn, given[me] != nil { continue }
            for v in walls where v.id != w.id && (new[v.id] != v || new[w.id] != w) && FloorShape.isOn(w[e], v) {
                guard Geo.distance(new[w.id]![e], new[v.id]!.a, new[v.id]!.b) <= FloorShape.touch else { throw Refusal("Another wall ends there.") }
            }
        } }
        for (id, w) in new where w != old[id] {
            guard w.length >= Limits.wallLength.lowerBound, mayTurn && given.keys.contains(where: { $0.wall == id }) || w.along.dot(old[id]!.along) > 0 else { throw Refusal("There is no room for that: a wall would become too short.") }
            guard [w.a, w.b].allSatisfy({ abs($0.x) <= Limits.reach && abs($0.y) <= Limits.reach }) else { throw Refusal("That is too far away.") }
        }
        var doors = openings
        for i in doors.indices {
            guard let was = old[doors[i].wall], let now = new[doors[i].wall], was != now else { continue }
            let half = doors[i].width / 2
            guard now.length >= 2 * half else { throw Refusal("The \(doors[i].kind.title.lowercased()) would no longer fit into its wall.") }
            // In the same direction the door stays where it is; when the wall was turned around one end, it keeps its distance from there
            let isSame = Self.same(now.along, was.along) && now.along.dot(was.along) > 0
            let at = isSame ? (was.point(doors[i].at) - now.a).dot(now.along) : now.a == was.a ? doors[i].at : now.b == was.b ? now.length - (was.length - doors[i].at) : doors[i].at / was.length * now.length
            if isSame || now.a == was.a || now.b == was.b { guard at - half > -1, at + half < now.length + 1 else { throw Refusal("The \(doors[i].kind.title.lowercased()) is in the way. Move it first.") } }
            doors[i].at = Grid.round(min(now.length - half, max(half, at)))
        }
        walls = walls.map { new[$0.id]! }
        openings = doors
    }

    /// Electrical points on a face of a wall go where the face goes.
    mutating func takeAlong(from old: Floor) {
        let before = Dictionary(uniqueKeysWithValues: old.walls.map { ($0.id, $0) }), changed = walls.filter { before[$0.id] != nil && before[$0.id] != $0 }
        guard !changed.isEmpty else { return }
        for i in things.indices where things[i].isElectric && Library.kind(things[i].kind)!.hasBack && old.thing(things[i].id) == things[i] {
            let t = things[i], away = V.direction(t.angle).right, back = t.at - away * (t.depth / 2)
            for now in changed {
                let was = before[now.id]!, s = (back - was.a).dot(was.along), side = (back - was.a).dot(was.along.right) > 0 ? 1.0 : -1.0
                guard s >= 0, s <= was.length, abs(abs((back - was.a).dot(was.along.right)) - was.thickness / 2) < 5, away.dot(was.along.right) * side > 0.999 else { continue }
                // As doors do
                let x = Self.same(now.along, was.along) && now.along.dot(was.along) > 0 ? (was.point(s) - now.a).dot(now.along) : now.a == was.a ? s : now.b == was.b ? now.length - (was.length - s) : s / was.length * now.length
                let u = min(now.length, max(0, x)), n = now.along.right * side
                things[i].angle = Grid.round(Angle.whole(V(n.y, -n.x).degrees))
                things[i].at = (now.point(u) + n * (now.thickness / 2 + t.depth / 2)).onGrid
                break
            }
        }
    }
}
