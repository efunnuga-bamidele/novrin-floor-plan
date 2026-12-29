import Foundation

extension Project {
    /// After a change: names follow their rooms, electrical points their walls, and dimensions that hold on to nothing go.
    /// Gives back what the user should know.
    public mutating func settle(from old: Project?, shapes: inout [Int: FloorShape]) -> [String] {
        var said: [String] = []
        for i in floors.indices {
            let before = old?.floor(floors[i].id)
            if let before { floors[i].takeAlong(from: before) }
            let lost = floors[i].dropLoose()
            if lost > 0 { said.append(lost == 1 ? "A dimension that held on to it is gone too." : "\(lost) dimensions that held on to it are gone too.") }
            let id = floors[i].id
            if let before, before.solid == floors[i].solid, before.rooms == floors[i].rooms, shapes[id] != nil { continue }
            let was = before.flatMap { b in shapes[id].map { (b, $0) } }
            let shape = before?.solid == floors[i].solid ? shapes[id] ?? FloorShape(floors[i]) : FloorShape(floors[i])
            shapes[id] = shape
            var next = nextID
            said += floors[i].name(shape, from: was) { defer { next += 1 }; return next }
        }
        let there = Set(floors.map(\.id))
        shapes = shapes.filter { there.contains($0.key) }
        return said
    }
}
extension Project {
    /// The shapes of a plan that is settled already; floors that are as in `old` are not worked out again.
    public func shapes(like old: Project? = nil, _ known: [Int: FloorShape] = [:]) -> [Int: FloorShape] {
        Dictionary(uniqueKeysWithValues: floors.map { f in (f.id, old?.floor(f.id)?.solid == f.solid ? known[f.id] ?? FloorShape(f) : FloorShape(f)) })
    }
}
extension Floor {
    mutating func dropLoose() -> Int {
        guard !dimensions.isEmpty else { return 0 }
        let all = Set(ids), n = dimensions.count
        dimensions.removeAll { d in [d.from, d.to].contains { a in a.id.map { !all.contains($0) } ?? false } }
        return n - dimensions.count
    }
    static func isUsual(_ r: Room) -> Bool { r.colour.isEmpty && r.pattern == .plain && r.name.wholeMatch(of: /Room [0-9]+/) != nil }

    /// Gives every room exactly one name that is awake.
    mutating func name(_ shape: FloorShape, from old: (floor: Floor, shape: FloorShape)?, newID: () -> Int) -> [String] {
        // Without rooms the names wait where they are
        guard !shape.hasFailed else { return [] }
        var taken: [Int: Int] = [:], free = Set(shape.rooms.indices), said: [String] = []
        func take(_ i: Int, _ r: Int) { taken[i] = r; free.remove(r) }
        // The rooms the names had before
        var had: [Int: Area] = [:]
        if let old { for (i, r) in rooms.enumerated() where !r.isAsleep { if let was = old.floor.room(r.id), !was.isAsleep, let k = old.shape.room(at: was.at) { had[i] = old.shape.rooms[k] } } }
        for (i, a) in had.sorted(by: { $0.key < $1.key }) { if let r = free.first(where: { shape.rooms[$0] == a }), a.contains(rooms[i].at) { take(i, r) } }
        // Changed rooms: who covers whom, measured by the smaller one
        var pairs: [(name: Int, room: Int, share: Int, common: Double)] = []
        for (i, a) in had where taken[i] == nil { for r in free { let c = Self.common(a, shape.rooms[r]); if c > 0 { let s = Int((c / min(a.area, shape.rooms[r].area) * 25).rounded()); if s >= 2 { pairs.append((i, r, s, c)) } } } }
        pairs.sort { $0.share != $1.share ? $0.share > $1.share : $0.common != $1.common ? $0.common > $1.common : ($0.name, $0.room) < ($1.name, $1.room) }
        for p in pairs where taken[p.name] == nil && free.contains(p.room) { take(p.name, p.room) }
        // Names that are new here, then sleeping ones
        for asleep in [false, true] { for i in rooms.indices where taken[i] == nil && had[i] == nil && rooms[i].isAsleep == asleep { if let r = free.first(where: { shape.rooms[$0].contains(rooms[i].at) }) { take(i, r) } } }

        for i in rooms.indices {
            guard let r = taken[i] else {
                if !rooms[i].isAsleep, had[i] != nil, !Self.isUsual(rooms[i]), let k = shape.room(at: rooms[i].at), let other = taken.first(where: { $0.value == k })?.key { said.append("“\(rooms[i].name)” and “\(rooms[other].name)” are one room now.") }
                rooms[i].isAsleep = true
                continue
            }
            rooms[i].isAsleep = false
            let a = shape.rooms[r]
            // Off the wall that has come near
            if !a.contains(rooms[i].at) || a.distance(rooms[i].at) < 100 && had[i] != nil && had[i] != a { rooms[i].at = a.middle.onGrid }
        }
        rooms.removeAll { $0.isAsleep && Self.isUsual($0) }
        for r in free.sorted() {
            var n = 1
            while rooms.contains(where: { $0.name == "Room \(n)" }) { n += 1 }
            rooms.append(Room(id: newID(), name: "Room \(n)", at: shape.rooms[r].middle))
        }
        return said
    }
    /// About how much two areas have in common. Only for telling who is who.
    private static func common(_ a: Area, _ b: Area) -> Double {
        let x = Geo.box(a.outer).intersection(Geo.box(b.outer))
        guard !x.isNull, x.width > 0, x.height > 0 else { return 0 }
        let n = 24, w = x.width / Double(n), h = x.height / Double(n)
        var hits = 0
        for i in 0..<n { for j in 0..<n { let p = V(x.minX + (Double(i) + 0.5) * w, x.minY + (Double(j) + 0.5) * h); if a.contains(p), b.contains(p) { hits += 1 } } }
        return Double(hits) * w * h
    }
    /// The name that belongs to a room.
    public func room(of a: Area) -> Room? { rooms.first { !$0.isAsleep && a.contains($0.at) } }
    public func area(of id: Int, _ shape: FloorShape) -> Area? { room(id).flatMap { r in r.isAsleep ? nil : shape.rooms.first { $0.contains(r.at) } } }
    /// Rooms on the two sides of a door, and the doors of a room.
    public func rooms(beside o: Opening, _ shape: FloorShape) -> Set<Int> {
        guard let w = wall(o.wall) else { return [] }
        var all = Set<Int>()
        for t in [-0.35, 0, 0.35] { for s in [-1.0, 1] { if let r = shape.room(at: w.point(o.at + t * o.width) + w.along.right * (s * (w.thickness / 2 + 2))) { all.insert(r) } } }
        return all
    }
}
