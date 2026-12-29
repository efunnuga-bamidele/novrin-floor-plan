import Foundation
import Testing
@testable import FloorCore

/// The usual room: middle lines 4,200 × 3,200. Walls 10 top, 11 right, 12 bottom, 13 left.
func oneRoom(_ more: [(Double, Double, Double, Double, Double)] = []) -> Floor { floor(ring([(0, 0), (4200, 0), (4200, 3200), (0, 3200)]) + more) }
func areas(_ f: Floor) -> [Double] { FloorShape(f).rooms.map(\.area) }

@Suite struct MoveTests {
    @Test func aRectangleStaysOne() throws {
        var f = oneRoom()
        try f.move(wall: 11, by: V(500, 300))
        // Only across itself
        #expect(f.wall(11) == Wall(id: 11, V(4700, 0), V(4700, 3200)) && f.wall(10)!.b == V(4700, 0) && f.wall(12)!.a == V(4700, 3200))
        #expect(near(areas(f)[0], 4500 * 3000, 1))
        try f.move(wall: 10, by: V(0, -1000))
        #expect(near(areas(f)[0], 4500 * 4000, 1))
    }
    @Test func aFreeWallMovesFreely() throws {
        var f = floor([(0, 0, 1000, 0, 100)])
        try f.move(wall: 10, by: V(500, 300))
        #expect(f.walls[0].a == V(500, 300) && f.walls[0].b == V(1500, 300) && !f.isHeld(10))
    }
    @Test func aWallInBetweenFollows() throws {
        // 14 from top to bottom; it moves sideways, and grows when the top goes up
        var f = oneRoom([(2100, 0, 2100, 3200, 100)])
        try f.move(wall: 14, by: V(400, 77))
        #expect(f.wall(14) == Wall(id: 14, V(2500, 0), V(2500, 3200), thickness: 100))
        try f.move(wall: 10, by: V(9, -800))
        #expect(f.wall(14)!.a == V(2500, -800) && f.wall(14)!.b == V(2500, 3200))
        #expect(areas(f).count == 2)
        // The right wall cannot go past it, and nothing has changed then
        let before = f
        #expect(throws: Refusal.self) { try f.move(wall: 11, by: V(-1800, 0)) }
        #expect(f == before)
        #expect(throws: Refusal.self) { try f.move(wall: 14, by: V(5000, 0)) }
        #expect(f == before)
    }
    @Test func aSlantedNeighbourKeepsItsDirection() throws {
        // 3 : 4 : 5; the bottom one goes down by 300, so the slanted one gets longer in its own direction
        var f = floor(ring([(0, 0), (4000, 0), (0, 3000)]))
        let u = f.wall(11)!.along
        try f.move(wall: 10, by: V(0, -300))
        #expect(abs(f.wall(11)!.along.cross(u)) < 1e-5 && near(f.wall(10)!.b.x, 4400) && f.wall(10)!.b.y == -300 && f.wall(12)!.b == V(0, -300))
    }
    @Test func wallsInOneLineMoveTogether() throws {
        var f = floor([(0, 0, 2000, 0, 200), (2000, 0, 4200, 0, 200), (4200, 0, 4200, 3200, 200), (4200, 3200, 0, 3200, 200), (0, 3200, 0, 0, 200)])
        try f.move(wall: 10, by: V(0, 200))
        #expect(f.wall(11)!.a == V(2000, 200) && f.wall(11)!.b == V(4200, 200) && f.wall(12)!.a == V(4200, 200))
    }
    @Test func doorsKeepTheirPlaceInTheRoom() throws {
        var f = oneRoom()
        f.openings = [Opening(id: 50, wall: 10, kind: .door, at: 3000), Opening(id: 51, wall: 12, kind: .window, at: 1000)]
        // 12 runs from right to left, so its window stands 3,200 from the left
        try f.move(wall: 13, by: V(-600, 0))
        #expect(f.opening(50)!.at == 3600 && f.opening(51)!.at == 1000)
        try f.move(wall: 11, by: V(500, 0))
        #expect(f.opening(50)!.at == 3600 && f.opening(51)!.at == 1500)
        // The corner stops at the door; it is never pushed along without a word
        #expect(throws: Refusal.self) { try f.move(wall: 13, by: V(3500, 0)) }
        try f.move(wall: 13, by: V(3100, 0))
        #expect(f.opening(50)!.at == 500)
    }
    @Test func corners() throws {
        var f = oneRoom()
        try f.move(corner: V(4200, 3200), to: V(5000, 4000.0004))
        #expect(f.wall(11)!.b == V(5000, 4000) && f.wall(12)!.a == V(5000, 4000) && areas(f).count == 1)
        #expect(throws: Refusal.self) { try f.move(corner: V(0, 0), to: V(4200, 0)) }
    }
    @Test func typedLengths() throws {
        var f = oneRoom()
        try f.set(length: 5000, of: 10, moving: .b)
        #expect(f.wall(10)!.length == 5000 && f.wall(12)!.length == 5000 && f.wall(11)!.a == V(5000, 0))
        try f.set(length: 4000, of: 10, moving: .a)
        #expect(f.wall(10)!.a == V(1000, 0) && f.wall(13)!.a == V(1000, 3200))
        #expect(throws: Refusal.self) { try f.set(length: 5, of: 10, moving: .a) }
        #expect(throws: Refusal.self) { try f.set(length: 1e9, of: 10, moving: .a) }
        // Inside: exactly 12 m²
        try f.set(faceLength: 4000, of: 10, side: 1, moving: .b)
        try f.set(faceLength: 3000, of: 11, side: 1, moving: .b)
        #expect(near(areas(f)[0], 12e6, 1) && f.wall(10)!.length == 4200)
        // Outside
        try f.set(faceLength: 5000, of: 10, side: -1, moving: .b)
        #expect(f.wall(10)!.length == 4800)
        // A side with a wall in it has two lengths
        var g = oneRoom([(2100, 0, 2100, 3200, 100)])
        #expect(throws: Refusal.self) { try g.set(faceLength: 4000, of: 10, side: 1, moving: .b) }
        try g.set(faceLength: 5000, of: 10, side: -1, moving: .b)
        #expect(g.wall(10)!.length == 4800)
    }
    @Test func theLengthOfAWallInBetweenMovesTheOtherWall() throws {
        var f = oneRoom([(2100, 0, 2100, 3200, 100)])
        try f.set(length: 4000, of: 14, moving: .b)
        #expect(f.wall(12)!.a.y == 4000 && f.wall(14)!.b == V(2100, 4000) && areas(f).count == 2)
        try f.set(faceLength: 3000, of: 14, side: 1, moving: .b)
        #expect(f.wall(14)!.length == 3200)
    }
    @Test func aRoomUsesTheWallsThatAreThere() {
        var f = Floor(id: 1, name: ""), n = 10
        f.addRoom(V(0, 0), V(4000, 3000), thickness: 200) { defer { n += 1 }; return n }
        #expect(f.walls.count == 4 && near(areas(f)[0], 12e6, 1))
        // Beside it: the wall between is shared
        f.addRoom(V(4200, 0), V(7200, 3000), thickness: 200) { defer { n += 1 }; return n }
        #expect(f.walls.count == 7 && FloorShape(f).rooms.map { ($0.area / 1e6).rounded() } == [12, 9])
        // Smaller, against the bottom
        f.addRoom(V(0, 3200), V(2000, 5000), thickness: 200) { defer { n += 1 }; return n }
        #expect(f.walls.count == 10 && near(areas(f)[2], 3.6e6, 1) && near(areas(f)[0], 12e6, 1))
        #expect(!Checks.run(f, FloorShape(f), .m).contains { $0.rule == .wallsOnEachOther || $0.rule == .nearlyJoined || $0.rule == .gap })
    }
    @Test func electricalPointsGoWithTheirWall() throws {
        let old = { var f = oneRoom(); f.things = [Thing(id: 70, kind: "socket", at: V(1000, 180)), Thing(id: 71, kind: "sofa2", at: V(2000, 550)), Thing(id: 72, kind: "ceilinglight", at: V(2000, 180))]; return f }()
        var f = old
        try f.move(wall: 10, by: V(0, -500))
        f.takeAlong(from: old)
        #expect(f.thing(70)!.at == V(1000, -320) && f.thing(71)!.at == V(2000, 550) && f.thing(72)!.at == V(2000, 180))
        // A thicker wall takes it along too
        f = old
        f.walls[0].thickness = 400
        f.takeAlong(from: old)
        #expect(f.thing(70)!.at == V(1000, 280))
    }
    @Test func copies() {
        var f = oneRoom(), n = 100
        f.openings = [Opening(id: 50, wall: 10, kind: .door, at: 1000)]
        f.things = [Thing(id: 51, kind: "bed", at: V(1500, 1500), angle: 90)]
        let new = f.duplicate([10, 51], by: V(0, 9000)) { defer { n += 1 }; return n }
        #expect(new.count == 3 && f.openings.count == 2 && f.openings[1].wall == 100 && f.things[1].at == V(1500, 10500) && f.things[1].angle == 90)
        #expect(f.duplicate([50], by: .zero) { defer { n += 1 }; return n }.count == 1 && f.openings[2].at == 1985)
        f.delete([10])
        #expect(f.openings.map(\.wall) == [100] && f.walls.count == 4)
    }
    /// Grids of rooms; walls are moved at random. What was joined stays joined, no room is lost, and the plan is always valid.
    @Test(arguments: 1...60) func random(_ seed: Int) throws {
        var d = Dice(UInt64(seed)), id = 10
        func newID() -> Int { defer { id += 1 }; return id }
        var p = Project()
        var xs = [0.0], ys = [0.0]
        for _ in 0..<Int.random(in: 2...4, using: &d) { xs.append(xs.last! + Double(Int.random(in: 20...50, using: &d)) * 100) }
        for _ in 0..<Int.random(in: 2...3, using: &d) { ys.append(ys.last! + Double(Int.random(in: 20...50, using: &d)) * 100) }
        let slant = seed % 3 == 0 ? 17.0 : 0
        func add(_ a: V, _ b: V) { p.floors[0].walls.append(Wall(id: newID(), a.turned(slant), b.turned(slant), thickness: [100, 200, 300].randomElement(using: &d)!)) }
        // Long walls outside and across, short ones between them: corners and T-pieces
        for y in ys { add(V(0, y), V(xs.last!, y)) }
        for (i, x) in xs.enumerated() { if i == 0 || i == xs.count - 1 || Bool.random(using: &d) { add(V(x, 0), V(x, ys.last!)) } else { for k in 1..<ys.count { add(V(x, ys[k - 1]), V(x, ys[k])) } } }
        for w in p.floors[0].walls where w.length > 1500 && Bool.random(using: &d) { p.floors[0].openings.append(Opening(id: newID(), wall: w.id, kind: .door, at: w.length / 3)) }
        var shapes: [Int: FloorShape] = [:]
        _ = p.settle(from: nil, shapes: &shapes)
        let rooms = (xs.count - 1) * (ys.count - 1)
        #expect(shapes[1]!.rooms.count == rooms)
        let names = Set(p.floors[0].rooms.map(\.name))
        var refused = 0
        for _ in 0..<25 {
            let old = p, w = p.floors[0].walls.randomElement(using: &d)!
            let by = V(Double(Int.random(in: -900...900, using: &d)), Double(Int.random(in: -900...900, using: &d)))
            do { try p.floors[0].move(wall: w.id, by: by) } catch { refused += 1; #expect(p == old) }
            #expect(p.problem == nil)
            _ = p.settle(from: old, shapes: &shapes)
            let f = p.floors[0]
            // Every end still touches another wall
            for x in f.walls { for e in End.allCases { #expect(f.walls.contains { $0.id != x.id && Geo.distance(x[e], $0.a, $0.b) <= 0.5 }) } }
            let there = shapes[1]!.rooms.count + shapes[1]!.gaps.count
            #expect(there == rooms || !Checks.run(f, shapes[1]!, .m).isEmpty, "\(there) of \(rooms)")
            #expect(Set(shapes[1]!.rooms.compactMap { f.room(of: $0)?.id }).count == shapes[1]!.rooms.count)
        }
        #expect(refused < 25)
        #expect(names.count == rooms)
    }
}

@Suite struct NameTests {
    private func start(_ f: Floor) -> (Project, [Int: FloorShape]) {
        var p = Project(floors: [f]), s: [Int: FloorShape] = [:]
        _ = p.settle(from: nil, shapes: &s)
        return (p, s)
    }
    @Test func namesFollowSleepAndComeBack() throws {
        var (p, s) = start(oneRoom([(1500, 0, 1500, 3200, 100)]))
        #expect(p.floors[0].rooms.map(\.name) == ["Room 1", "Room 2"])
        p.floors[0].rooms[0].name = "Bath"
        p.floors[0].rooms[1].name = "Hall"
        let two = p
        // Without the wall the larger one stays
        p.floors[0].delete([14])
        #expect(p.settle(from: two, shapes: &s) == ["“Bath” and “Hall” are one room now."])
        #expect(s[1]!.rooms.count == 1 && p.floors[0].room(of: s[1]!.rooms[0])?.name == "Hall" && p.floors[0].rooms.first { $0.name == "Bath" }!.isAsleep)
        // Another wall in the same place: it wakes
        let one = p
        p.floors[0].walls.append(Wall(id: 99, V(1500, 0), V(1500, 3200)))
        _ = p.settle(from: one, shapes: &s)
        #expect(Set(p.floors[0].rooms.map(\.name)) == ["Bath", "Hall"] && p.floors[0].rooms.allSatisfy { !$0.isAsleep })
        // Undo brings back exactly what was
        var back = two
        _ = back.settle(from: p, shapes: &s)
        #expect(back == two)
    }
    @Test func aNameGoesWithAMovedRoom() throws {
        var (p, s) = start(oneRoom())
        p.floors[0].rooms[0].name = "Study"
        let old = p
        try p.floors[0].move(walls: [10, 11, 12, 13], by: V(3000, 0))
        _ = p.settle(from: old, shapes: &s)
        #expect(p.floors[0].rooms.count == 1 && p.floors[0].rooms[0].name == "Study" && s[1]!.rooms[0].contains(p.floors[0].rooms[0].at))
    }
    @Test func usualNamesDoNotPileUp() {
        var (p, s) = start(oneRoom([(1500, 0, 1500, 3200, 100)]))
        let old = p
        p.floors[0].delete([14])
        #expect(p.settle(from: old, shapes: &s).isEmpty && p.floors[0].rooms.count == 1)
    }
    @Test func dimensionsFollowAndGo() throws {
        var (p, s) = start(oneRoom())
        p.floors[0].dimensions = [Dimension(id: 60, from: .wall(10, .a, side: 1), to: .wall(10, .b, side: 1), place: -500), Dimension(id: 61, from: .free(V(0, 0)), to: .free(V(300, 400)), place: 0)]
        #expect(p.floors[0].measure(p.floors[0].dimensions[0], s[1]!)!.length == 4000 && p.floors[0].measure(p.floors[0].dimensions[1], s[1]!)!.length == 500)
        var old = p
        try p.floors[0].move(wall: 11, by: V(250, 0))
        _ = p.settle(from: old, shapes: &s)
        #expect(p.floors[0].measure(p.floors[0].dimensions[0], s[1]!)!.length == 4250)
        old = p
        p.floors[0].delete([10])
        #expect(p.settle(from: old, shapes: &s).first == "A dimension that held on to it is gone too." && p.floors[0].dimensions.map(\.id) == [61] && p.problem == nil)
    }
    @Test func newFloorHasItsOwnNumbers() {
        var (p, s) = start(oneRoom())
        p.floors[0].things = [Thing(id: 80, kind: "stairs", at: V(1000, 2000)), Thing(id: 81, kind: "bed", at: V(3000, 2000))]
        let old = p, id = p.addFloor(copyWalls: true)
        _ = p.settle(from: old, shapes: &s)
        #expect(p.problem == nil && p.floor(id)!.walls.count == 4 && p.floor(id)!.things.map(\.kind) == ["stairs"] && s[id]!.rooms.count == 1)
    }
}

@Suite struct SnapTests {
    @Test func wallsCatchEndsAnglesAndWalls() {
        let f = oneRoom()
        #expect(Snap.wall(V(4230, 20), reach: 50, from: nil, step: 100, f).point == V(4200, 0))
        // Straight down from a point on the top wall, to the bottom one
        let c = Snap.wall(V(2120, 3190), reach: 60, from: V(2100, 0), step: 100, f)
        #expect(c.point == V(2100, 3200) && c.kind == .wall(12))
        // On a wall, in steps from its start
        #expect(Snap.wall(V(1230, 30), reach: 50, from: nil, step: 100, f) == Catch(point: V(1200, 0), kind: .wall(10)))
        #expect(Snap.wall(V(8011, 7960), reach: 30, from: nil, step: 100, f).point == V(8000, 8000))
        // 1,234 to the right becomes 1,200, level
        #expect(Snap.wall(V(9234, 8030), reach: 40, from: V(8000, 8000), step: 100, f).point == V(9200, 8000))
    }
    @Test func thingsLieAgainstWalls() {
        let f = oneRoom(), s = FloorShape(f)
        var t = Thing(id: 1, kind: "sofa2", at: V(3600, 1500))
        t = Snap.turned(t, reach: 50, s)
        #expect(t.angle == 90, "back to the right wall")
        t = Snap.thing(t, reach: 60, f, s).thing
        #expect(t.at.x == 4100 - 450 && t.at.y == 1500)
        // Into the corner
        t.at = V(3630, 930)
        #expect(Snap.thing(t, reach: 60, f, s).thing.at == V(3650, 900))
    }
    @Test func doorsGoToTheMiddleOrTheCorner() {
        let f = oneRoom(), s = FloorShape(f)
        #expect(Snap.opening(V(2080, 90), width: 885, reach: 60, f, s)! == (10, 2100, 1))
        #expect(Snap.opening(V(630, -90), width: 885, reach: 60, f, s)!.side == -1)
        #expect(Snap.opening(V(650, 90), width: 885, reach: 60, f, s)! == (10, 642.5, 1))
        #expect(Snap.opening(V(2100, 1500), width: 885, reach: 60, f, s) == nil)
    }
    @Test func measuringCatchesWhatIsSeen() {
        let f = oneRoom(), s = FloorShape(f)
        let c = Snap.seen(V(110, 95), reach: 40, step: 100, f, s)
        #expect(c.point == V(100, 100) && c.kind == .corner)
        #expect(Snap.seen(V(1512, 95), reach: 40, step: 100, f, s).point == V(1512, 100))
    }
}
