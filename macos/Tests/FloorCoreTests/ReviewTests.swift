import Foundation
import Testing
@testable import FloorCore

/// Mistakes found by a reviewer; each of these failed before.
@Suite struct ReviewTests {
    private func rooms(_ old: Floor, _ all: [(V, V, Double)]) -> Floor {
        var f = old, n = 100
        for (p, q, t) in all { f.addRoom(p, q, thickness: t) { defer { n += 1 }; return n } }
        return f
    }
    private func lengths(_ f: Floor, _ w: Wall, _ side: Int) -> [Double] { FloorShape(f).faces(w, side: side).map { ($0.0.distance($0.1) * 1000).rounded() / 1000 } }

    @Test func aFaceIsMeasuredFromCornerToCorner() throws {
        // 4 × 3 m, and 3 × 3 m beside it, walls 200: 200 + 4,000 + 200 + 3,000 + 200 outside
        let f = rooms(Floor(id: 1, name: "Test"), [(V(0, 0), V(4000, 3000), 200), (V(4200, 0), V(7200, 3000), 200)])
        func left(_ w: Wall) -> Double { min(w.a.x, w.b.x) }
        let top: [Wall] = f.walls.filter { $0.a.y == -100 && $0.b.y == -100 }.sorted { left($0) < left($1) }
        #expect(top.count == 2)
        for (w, inside) in zip(top, [4000.0, 3000]) { #expect(lengths(f, w, 1) == [inside] && lengths(f, w, -1) == [7600], "\(lengths(f, w, 1)) \(lengths(f, w, -1))") }
        // One side of a room made of two walls
        var g = floor([(0, 0, 3000, 0, 200), (3000, 0, 6000, 0, 200), (6000, 0, 6000, 4000, 200), (6000, 4000, 0, 4000, 200), (0, 4000, 0, 0, 200)])
        #expect(lengths(g, g.walls[0], 1) == [5800] && lengths(g, g.walls[1], 1) == [5800] && lengths(g, g.walls[0], -1) == [6200])
        // Typed: the outer end works, the joint in the middle cannot change it
        let before = g
        #expect(throws: Refusal.self) { try g.set(faceLength: 5000, of: 10, side: 1, moving: .b) }
        #expect(g == before)
        try g.set(faceLength: 5000, of: 10, side: 1, moving: .a)
        #expect(lengths(g, g.walls[0], 1) == [5000] && g.walls[1] == before.walls[1])
        // A wall further on in the same line is not part of it
        let h = floor([(0, 0, 3000, 0, 200), (3300, 0, 6000, 0, 200)])
        #expect(lengths(h, h.walls[0], 1) == [3000] && lengths(h, h.walls[1], 1) == [2700])
    }
    @Test func aTypedRoomIsExactBesideAThickerWall() {
        for mirrored in [false, true] { for (thick, new) in [(300.0, 100.0), (100, 300), (240, 115)] {
            // An old wall over the first, or the last, 2 m of the top
            let y = -thick / 2, x = mirrored ? (2000.0, 5000.0) : (-1000, 2000)
            let f = rooms(floor([(x.0, y, x.1, y, thick)]), [(V(0, 0), V(4000, 3000), new)]), s = FloorShape(f)
            #expect(s.rooms.count == 1 && near(s.rooms[0].area, 12e6, 1) && near(s.rooms[0].outline, 14000), "\(thick) \(new) \(s.rooms.map(\.area))")
            #expect(!Checks.run(f, s, .m).contains { [.nearlyJoined, .wallsOnEachOther, .gap].contains($0.rule) })
        } }
        // Old walls of two thicknesses in one side, with a hole between them
        let f = rooms(floor([(-1000, -150, 1000, -150, 300), (3000, -50, 5000, -50, 100)]), [(V(0, 0), V(4000, 3000), 200)]), s = FloorShape(f)
        #expect(s.rooms.count == 1 && near(s.rooms[0].area, 12e6, 1), "\(s.rooms.map(\.area))")
    }
    @Test func randomTypedRoomsAreExact() {
        var d = Dice(77)
        for _ in 0..<300 {
            // Old walls outside of the room, on any of its sides, of any thickness
            var f = Floor(id: 1, name: "Test")
            let w = Double(Int.random(in: 20...60, using: &d)) * 100, h = Double(Int.random(in: 20...60, using: &d)) * 100
            for (i, side) in [0, 1, 2, 3].filter({ _ in Bool.random(using: &d) }).enumerated() {
                let t = Double(Int.random(in: 5...40, using: &d)) * 10, l = side % 2 == 0 ? w : h
                let from = Double(Int.random(in: 0...10, using: &d)) * 0.05 * l, to = from + Double(Int.random(in: 4...10, using: &d)) * 0.05 * l
                switch side {
                case 0: f.walls.append(Wall(id: 10 + i, V(from, -t / 2), V(to, -t / 2), thickness: t))
                case 1: f.walls.append(Wall(id: 10 + i, V(w + t / 2, from), V(w + t / 2, to), thickness: t))
                case 2: f.walls.append(Wall(id: 10 + i, V(from, h + t / 2), V(to, h + t / 2), thickness: t))
                default: f.walls.append(Wall(id: 10 + i, V(-t / 2, from), V(-t / 2, to), thickness: t))
                }
            }
            let g = rooms(f, [(V(0, 0), V(w, h), 100)]), s = FloorShape(g), here = s.rooms.filter { $0.contains(V(w / 2, h / 2)) }
            #expect(here.count == 1 && near(here.first?.area ?? 0, w * h, 1), "\(f.walls) \(w) \(h) \(here.map(\.area))")
        }
    }
    @Test func aFileMadeToTakeHoursEndsSoon() {
        // 10,000 thin round columns that do not touch: in a grid, and in one line
        for across in [100, 1] {
            var f = Floor(id: 1, name: "Test")
            f.things = (0..<10_000).map { Thing(id: $0 + 10, kind: "roundcolumn", at: V(Double($0 % across) * 11, Double($0 / across) * 11)) }
            for i in f.things.indices { (f.things[i].width, f.things[i].depth) = (10, 10) }
            #expect(f.things[0].isColumn)
            // With a hundredth of the usual limit, so that the test is quick. With the full one the finished app gives up after 0.6 s
            #expect(throws: Arrange.Failure.tooMany) { try Arrange(f.things.map { $0.footprint.map(P.init) }, mostWork: Arrange.mostWork / 100) }
        }
        #expect(Arrange.mostWork <= 100_000_000)
        // What is given up is said, never shown as a plan without rooms
        #expect(Checks.run(floor([(.nan, 0, 1, 0, 100)]), FloorShape(floor([(.nan, 0, 1, 0, 100)])), .m).contains { $0.rule == .failed })
    }
    @Test func aGapInOneLineIsFound() {
        var f = floor([(0, 0, 2000, 0, 200), (2050, 0, 4200, 0, 200), (4200, 0, 4200, 3200, 200), (4200, 3200, 0, 3200, 200), (0, 3200, 0, 0, 200)])
        #expect(FloorShape(f).rooms.isEmpty)
        #expect(Checks.run(f, FloorShape(f), .m).contains { $0.rule == .nearlyJoined && $0.text.contains("0.05 m") })
        f.walls[1].a = V(2300, 0)
        #expect(!Checks.run(f, FloorShape(f), .m).contains { $0.rule == .nearlyJoined })
        // Beside each other is not one before the other
        f = floor([(0, 0, 3000, 0, 100), (0, 150, 3000, 150, 100)])
        #expect(!Checks.run(f, FloorShape(f), .m).contains { $0.rule == .nearlyJoined })
    }
    @Test func theLimitsAFieldNamesAreTaken() {
        for r in [Limits.thickness, Limits.width, Limits.size, Limits.height, Limits.wallLength, Limits.letters, Limits.sill, Limits.z] { for u in LengthUnit.allCases { for x in [r.lowerBound, r.upperBound] {
            guard case .value(let v) = Lengths.read(Lengths.text(x, u, comma: false), u, in: r, comma: false) else { Issue.record("\(x) \(u)"); continue }
            #expect(r.contains(v) && abs(v - x) < 0.8)
        } } }
        if case .value = Lengths.read("5 mm", .ft, in: Limits.thickness, comma: false) { Issue.record("5 mm is too thin") }
    }
    @Test func aDoorIsNotPushedWithoutAWord() throws {
        var f = floor([(0, 0, 4200, 0, 200)])
        f.openings = [Opening(id: 50, wall: 10, kind: .door, at: 3500, width: 885)]
        let before = f
        #expect(throws: Refusal.self) { try f.set(length: 3500, of: 10, moving: .b) }
        #expect(throws: Refusal.self) { try f.move(corner: V(4200, 0), to: V(3500, 0)) }
        #expect(f == before)
        try f.set(length: 4000, of: 10, moving: .b)
        #expect(f.opening(50)!.at == 3500)
        // Turned around its other end: as far from there as before
        try f.move(corner: V(4000, 0), to: V(0, 4200))
        #expect(f.opening(50)!.at == 3500)
    }
    @Test func aSumWithSomethingMissingIsNotGiven() {
        var p = Project(floors: [floor(ring([(0, 0), (4200, 0), (4200, 3200), (0, 3200)])), Floor(id: 2, name: "Upper")])
        p.unit = .m
        var far = Floor(id: 2, name: "Upper")
        far.walls = [Wall(id: 90, V(.nan, 0), V(1, 0), thickness: 100)]
        let s = [1: FloorShape(p.floors[0]), 2: FloorShape(far)]
        #expect(s[2]!.hasFailed)
        let rows = Lists.sums(p, s)
        #expect(rows[1][1] == "1" && rows[2] == ["Upper", "not known", "not known"] && rows[3] == ["All floors", "not known", "not known"], "\(rows)")
    }
    @Test func farAwayIsRefusedWithoutACrash() {
        for x in [600_000.0, 5e6, 9e9, 1e300, .infinity, .nan] { #expect(FloorShape(floor(ring([(-x, -x), (x, -x), (x, x), (-x, x)]))).hasFailed) }
        #expect(!FloorShape(floor(ring([(-500_000, -500_000), (500_000, -500_000), (500_000, 500_000), (-500_000, 500_000)]))).hasFailed)
    }
    /// The most walls a plan may have still give all rooms.
    @Test func theLargestPlanStillHasItsRooms() {
        // 30 × 30 rooms from walls of one room's length, and a wall across some of them
        var l: [(Double, Double, Double, Double, Double)] = []
        for i in 0...30 { for j in 0..<30 { let a = Double(i) * 4000, b = Double(j) * 4000; l.append((b, a, b + 4000, a, 200)); l.append((a, b, a, b + 4000, 200)) } }
        for i in 0..<140 { let x = Double(i % 30) * 4000 + 1000, y = Double(i / 30) * 4000; l.append((x, y, x + 1500, y + 4000, 100)) }
        let start = ContinuousClock.now, s = FloorShape(floor(l))
        print("    \(l.count) walls, columns, \(s.rooms.count) rooms: \(start.duration(to: .now))")
        #expect(l.count == 2_000 && !s.hasFailed && s.rooms.count == 1_040)
    }
    @Test func aShortSlantedWallHasItsLengthToo() {
        for degrees in stride(from: 1.0, to: 90, by: 1) { for short in [50.0, 150, 300, 700] {
            let u = V.direction(degrees), n = u.right, a = V(1000, 1000), b = (a + u * short).onGrid, c = (a + u * 12_000).onGrid
            let d = (c + n * 4000).onGrid, e = (a + n * 4000).onGrid
            let f = floor([(a.x, a.y, b.x, b.y, 200), (b.x, b.y, c.x, c.y, 200), (c.x, c.y, d.x, d.y, 200), (d.x, d.y, e.x, e.y, 200), (e.x, e.y, a.x, a.y, 200)])
            // 50 mm are hidden in the corner of the thick wall: nothing to measure on the inside
            if short == 50 { #expect(lengths(f, f.walls[0], 1).isEmpty) }
            for w in short == 50 ? f.walls[1...1] : f.walls[0...1] { let l = lengths(f, w, 1); #expect(l.count == 1 && near(l.first ?? 0, 11_800, 0.05), "\(degrees)° \(short): \(l)") }
        } }
    }
    @Test func aSocketTurnsWithItsWallAsADoorDoes() throws {
        var f = floor([(0, 0, 4200, 0, 200)])
        f.things = [Thing(id: 60, kind: "socket", at: V(2000, 0))]
        f.things[0].at = V(2000, 100 + f.things[0].depth / 2)
        var p = Project(floors: [f]), s = p.shapes()
        let old = p
        try p.floors[0].move(corner: V(4200, 0), to: V(0, 4200))
        _ = p.settle(from: old, shapes: &s)
        let t = p.floors[0].things[0]
        #expect(near(t.at.y, 2000) && near(abs(t.at.x), 100 + t.depth / 2), "\(t.at)")
    }
}
