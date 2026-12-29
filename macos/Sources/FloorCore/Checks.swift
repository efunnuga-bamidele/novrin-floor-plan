import CoreGraphics
import Foundation

public struct Finding: Hashable, Sendable, Identifiable {
    public enum Kind: Int, Sendable, Comparable { case mistake, look; public static func < (a: Kind, b: Kind) -> Bool { a.rawValue < b.rawValue } }
    public enum Rule: String, Sendable { case doorHitsThing, doorHitsDoor, doorHitsWall, thingInWall, noDoor, openingsMeet, openingAcrossWall, nearlyJoined, wallsOnEachOther, gap, failed }
    public let kind: Kind, rule: Rule
    public let text: String
    public let floor: Int
    /// What to show, and where.
    public let ids: [Int]
    public let at: V?
    public var id: String { "\(floor) \(rule.rawValue) \(ids) \(at.map { "\($0.x) \($0.y)" } ?? "")" }
}

/// Looks only at the drawing.
public enum Checks {
    /// Less than this is not a hit.
    static let slack = 5.0
    static let most = 500

    public static func run(_ p: Project, _ shapes: [Int: FloorShape]) -> [Finding] { p.floors.flatMap { f in run(f, shapes[f.id] ?? FloorShape(f), p.unit) } }

    public static func title(_ t: Thing) -> String { t.name.isEmpty ? Library.kind(t.kind)?.title ?? t.kind : t.name }
    /// `door between Bath and Hall`
    public static func title(_ o: Opening, _ f: Floor, _ s: FloorShape) -> String {
        let names = f.rooms(beside: o, s).sorted().compactMap { f.room(of: s.rooms[$0])?.name }, what = o.kind.title
        return names.count == 1 ? "\(what) of “\(names[0])”" : names.count == 2 ? "\(what) between “\(names[0])” and “\(names[1])”" : what
    }

    static func run(_ f: Floor, _ s: FloorShape, _ unit: LengthUnit) -> [Finding] {
        var all: [Finding] = []
        func say(_ k: Finding.Kind, _ r: Finding.Rule, _ t: String, _ ids: [Int], _ at: V?) { if all.count < most { all.append(Finding(kind: k, rule: r, text: t, floor: f.id, ids: ids, at: at)) } }
        if s.hasFailed { say(.mistake, .failed, "The rooms could not be found, because too many walls cross here. Areas are missing.", [], nil) }
        // Without outlines there is nothing to look at
        guard f.walls.allSatisfy({ s.walls[$0.id] != nil }) else { return all }
        let walls = Dictionary(uniqueKeysWithValues: f.walls.map { ($0.id, $0) })
        let outlines = f.walls.map { (wall: $0, outline: s.walls[$0.id]!.outline, box: Geo.box(s.walls[$0.id]!.outline)) }

        // Doors
        struct Door { let o: Opening, w: Wall; let sweep: [[V]]; let box: CGRect }
        let doors = f.openings.compactMap { o in walls[o.wall].map { w in let sw = f.swings(o, less: slack / 2); return Door(o: o, w: w, sweep: sw, box: Geo.box(sw.joined())) } }
        let swinging = doors.filter { !$0.sweep.isEmpty }
        func hit(_ a: [[V]], _ b: [V]) -> Bool { a.contains { Geo.overlap($0, b) } }
        let things = f.things.filter { !$0.isElectric }.map { (thing: $0, small: $0.outline(less: slack), near: $0.outline(less: slack / 2), box: Geo.box($0.footprint)) }
        for d in swinging {
            for t in things where !t.thing.isColumn && t.box.intersects(d.box) && t.thing.z + t.thing.height > 20 && t.thing.z < d.o.sill + d.o.height && hit(d.sweep, t.near) {
                say(.mistake, .doorHitsThing, "\(title(d.o, f, s)): it hits “\(title(t.thing))” when it opens.", [d.o.id, t.thing.id], d.w.point(d.o.at))
            }
            // Its own wall is behind it; a wall that ends there may be in the way
            if outlines.contains(where: { $0.wall.id != d.w.id && $0.box.intersects(d.box) && hit(d.sweep, $0.outline) }) || things.contains(where: { $0.thing.isColumn && $0.box.intersects(d.box) && hit(d.sweep, $0.near) }) {
                say(.mistake, .doorHitsWall, "\(title(d.o, f, s)): it hits a wall or column before it is open.", [d.o.id], d.w.point(d.o.at))
            }
        }
        for i in swinging.indices { for j in 0..<i where swinging[i].box.intersects(swinging[j].box) && swinging[i].sweep.contains(where: { hit(swinging[j].sweep, $0) }) {
            say(.mistake, .doorHitsDoor, "\(title(swinging[j].o, f, s)) and \(title(swinging[i].o, f, s)): the two doors hit each other.", [swinging[j].o.id, swinging[i].o.id], swinging[i].w.point(swinging[i].o.at))
        } }
        // Openings on each other, or where another wall stands
        for (i, d) in doors.enumerated() {
            for e in doors[..<i] where e.w.id == d.w.id && abs(e.o.at - d.o.at) < (e.o.width + d.o.width) / 2 - 0.5 && e.o.sill < d.o.sill + d.o.height && d.o.sill < e.o.sill + e.o.height {
                say(.mistake, .openingsMeet, "\(title(e.o, f, s)) and \(title(d.o, f, s)) lie on each other.", [e.o.id, d.o.id], d.w.point(d.o.at))
            }
            guard let h = f.hole(d.o) else { continue }
            let u = d.w.along, inner = [h[0] + u, h[1] - u, h[2] - u, h[3] + u], b = Geo.box(inner)
            for o in outlines where o.wall.id != d.w.id && o.box.intersects(b) && Geo.overlap(o.outline, inner) {
                // Another wall that lies along this one is a finding of its own
                if abs(o.wall.along.cross(u)) < 0.02 { continue }
                say(.mistake, .openingAcrossWall, "\(title(d.o, f, s)): another wall ends in it.", [d.o.id, o.wall.id], d.w.point(d.o.at))
                break
            }
        }
        // Things in walls
        for t in things where !t.thing.isColumn && t.thing.height > 20 {
            if outlines.contains(where: { $0.box.intersects(t.box) && t.thing.z < ($0.wall.height ?? f.height) && Geo.overlap($0.outline, t.small) }) { say(.mistake, .thingInWall, "“\(title(t.thing))” is partly in a wall.", [t.thing.id], t.thing.at) }
        }
        // Rooms
        var open = Set<Int>()
        for o in f.openings where o.kind != .window { open.formUnion(f.rooms(beside: o, s)) }
        for (i, r) in s.rooms.enumerated() where !open.contains(i) { let n = f.room(of: r); say(.mistake, .noDoor, "“\(n?.name ?? "A room")” has no door and no opening.", n.map { [$0.id] } ?? [], n?.at ?? r.middle) }
        for g in s.gaps { let m = g.middle; say(.look, .gap, "There is a small gap between walls (\(Lengths.area(g.area, unit)), about \(Lengths.text((2 * g.area / g.outline).rounded(), unit)) wide). It is not counted as a room.", [], m) }
        // Walls
        for w in f.walls { for e in End.allCases {
            let p = w[e], out = e == .b ? w.along : -w.along
            guard !f.walls.contains(where: { $0.id != w.id && ($0.a == p || $0.b == p) }) else { continue }
            let tip = p + out * 1
            guard !outlines.contains(where: { $0.wall.id != w.id && $0.box.insetBy(dx: -2, dy: -2).contains(tip.point) && (Geo.contains($0.outline, tip) || Geo.contains($0.outline, p)) }) else { continue }
            let reach = CGRect(x: p.x - 100, y: p.y - 100, width: 200, height: 200)
            // A wall beside this one is not meant, one in front of its end is, also in the same line
            func isAhead(_ o: Wall, _ outline: [V]) -> Bool {
                if abs(o.along.cross(w.along)) > 0.1 { return true }
                return [-0.45, 0, 0.45].contains { k in let q = p + out.right * (k * w.thickness); return outline.indices.contains { Geo.cross(q, q + out * 100, outline[$0], outline[($0 + 1) % outline.count]) } }
            }
            if let n = outlines.filter({ $0.wall.id != w.id && $0.box.intersects(reach) && isAhead($0.wall, $0.outline) }).map({ o in (o.wall, o.outline.indices.reduce(Double.infinity) { min($0, Geo.distance(p, o.outline[$1], o.outline[($1 + 1) % 6])) }) }).min(by: { $0.1 < $1.1 }), n.1 < 100 {
                say(.mistake, .nearlyJoined, "A wall ends \(Lengths.text(n.1, unit)) before another one. Rooms are open there.", [w.id, n.0.id], p)
            }
        } }
        for i in f.walls.indices { for j in 0..<i {
            let a = f.walls[i], b = f.walls[j]
            guard abs(a.along.cross(b.along)) < 0.01, abs((a.a - b.a).dot(b.along.right)) < (a.thickness + b.thickness) / 2 - 1 else { continue }
            let x = [(a.a - b.a).dot(b.along), (a.b - b.a).dot(b.along)].sorted()
            if min(x[1], b.length) - max(x[0], 0) > 1 { say(.look, .wallsOnEachOther, "Two walls lie on each other.", [b.id, a.id], (a.a + a.b) * 0.5) }
        } }
        return all.sorted { $0.kind < $1.kind }
    }
}
