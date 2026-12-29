import Foundation
import Testing
@testable import FloorCore

/// Areas against values worked out by hand; the sums are in docs/design.md.
@Suite struct HandTests {
    @Test func oneRoom() {
        let s = FloorShape(floor(ring([(0, 0), (4200, 0), (4200, 3200), (0, 3200)])))
        #expect(s.rooms.count == 1 && s.gaps.isEmpty)
        #expect(near(s.rooms[0].area, 12e6, 0.5) && near(s.rooms[0].outline, 14_000))
        #expect(s.rooms[0].outer.count == 4)
        // The outside is clean too: one border of four corners, 4,400 × 3,400
        #expect(s.borders.count == 2 && s.borders.contains { $0.count == 4 && near(Geo.area($0), 4400 * 3400, 0.5) })
    }
    @Test func twoRooms() {
        let s = FloorShape(floor(ring([(0, 0), (4200, 0), (4200, 3200), (0, 3200)]) + [(2100, 0, 2100, 3200, 100)]))
        #expect(s.rooms.count == 2 && s.rooms.allSatisfy { near($0.area, 5.85e6, 0.5) && near($0.outline, 9900) })
    }
    @Test func lShape() {
        let s = FloorShape(floor(ring([(0, 0), (3200, 0), (3200, 2000), (6200, 2000), (6200, 5200), (0, 5200)])))
        #expect(s.rooms.count == 1 && near(s.rooms[0].area, 24e6, 1) && near(s.rooms[0].outline, 22_000))
    }
    @Test func triangle() {
        let s = FloorShape(floor(ring([(0, 0), (4000, 0), (0, 3000)])))
        #expect(s.rooms.count == 1 && near(s.rooms[0].area, 4.86e6, 12) && near(s.rooms[0].outline, 10_800, 0.02))
    }
    @Test func column() {
        for (at, area, outline) in [(V(2000, 1500), 11.91e6, 15_200.0), (V(250, 1500), 11.91e6, 14_600), (V(150, 1500), 12e6 - 200 * 300, 14_400)] {
            let s = FloorShape(floor(ring([(0, 0), (4200, 0), (4200, 3200), (0, 3200)]), columns: [Thing(id: 1, kind: "column", at: at)]))
            #expect(s.rooms.count == 1 && near(s.rooms[0].area, area, 0.5) && near(s.rooms[0].outline, outline), "\(at) \(s.rooms.map { ($0.area, $0.outline) })")
        }
    }
    @Test func roomInRoom() {
        let s = FloorShape(floor(ring([(0, 0), (6200, 0), (6200, 5200), (0, 5200)]) + ring([(2000, 2000), (4000, 2000), (4000, 4000), (2000, 4000)], 100)))
        // 30 m² less the small room with its walls, 2.1 × 2.1; and 1.9 × 1.9 in it
        #expect(s.rooms.count == 2 && near(s.rooms[0].area, 30e6 - 2100 * 2100, 1) && near(s.rooms[1].area, 1900 * 1900, 1))
        #expect(near(s.rooms[0].outline, 22_000 + 8400) && s.rooms[0].holes.count == 1)
    }
    @Test func aWallThatStandsInTheRoom() {
        let s = FloorShape(floor(ring([(0, 0), (4200, 0), (4200, 3200), (0, 3200)]) + [(2000, 0, 2000, 1100, 100)]))
        // 1,000 × 100 of it are in the room
        #expect(s.rooms.count == 1 && near(s.rooms[0].area, 11.9e6, 1) && near(s.rooms[0].outline, 16_000))
    }
    @Test func differentThickness() {
        // 300 at the top and left, 100 at the bottom and right: inside 4,000 − 150 − 50 by 3,000 − 200
        let s = FloorShape(floor([(0, 0, 4000, 0, 300), (4000, 0, 4000, 3000, 100), (4000, 3000, 0, 3000, 100), (0, 3000, 0, 0, 300)]))
        #expect(s.rooms.count == 1 && near(s.rooms[0].area, 3800 * 2800, 1) && s.rooms[0].outer.count == 4)
        #expect(s.borders.allSatisfy { $0.count == 4 })
    }
    @Test func feet() {
        // 12′ × 10′ inside with walls of 6″: 120 ft²
        let t = 6 * 25.4, w = 12 * 304.8 + t, d = 10 * 304.8 + t
        let s = FloorShape(floor(ring([(0, 0), (w, 0), (w, d), (0, d)], t)))
        #expect(Lengths.area(s.rooms[0].area, .ft, comma: false) == "120.0 ft²" && Lengths.text(s.rooms[0].outline, .ft) == "44′")
    }
}

@Suite struct AwkwardTests {
    let square = ring([(0, 0), (4200, 0), (4200, 3200), (0, 3200)])
    @Test func openCornerIsNoRoom() {
        #expect(FloorShape(floor(Array(square.dropLast()))).rooms.isEmpty)
        // 3 mm short of the other wall
        #expect(FloorShape(floor([(0, 0, 4200, 0, 200), (4200, 0, 4200, 3200, 200), (4200, 3200, 0, 3200, 200), (0, 3200, 0, 103, 200)])).rooms.isEmpty)
    }
    @Test func crossingWalls() {
        // Walls that stick out over the corners, and a cross in the middle
        let s = FloorShape(floor([(-500, 0, 4700, 0, 200), (4200, -500, 4200, 3700, 200), (4700, 3200, -500, 3200, 200), (0, 3700, 0, -500, 200), (2100, -300, 2100, 3500, 100), (-300, 1600, 4500, 1600, 100)]))
        #expect(s.rooms.count == 4 && s.rooms.allSatisfy { near($0.area, 1950 * 1450, 0.5) })
    }
    @Test func wallsOnEachOther() {
        // The same wall twice, one half on another, one turned round, one thinner on a thicker
        let s = FloorShape(floor(square + square.map { ($0.2, $0.3, $0.0, $0.1, $0.4) } + [(1000, 0, 5000, 0, 200), (0, 0, 4200, 0, 120)]))
        #expect(s.rooms.count == 1 && near(s.rooms[0].area, 12e6, 0.5))
    }
    @Test func nearlyOnEachOther() {
        // A wall turned by a hair on another one: no room between them, and nothing leaks
        let s = FloorShape(floor(square + [(0, 0.004, 4200, -0.003, 200), (0, 1, 4200, 0, 200)]))
        #expect(s.rooms.count == 1 && near(s.rooms[0].area, 12e6, 4000))
    }
    @Test func sharpCorners() {
        for degrees in [3.0, 8, 15, 30, 50, 89, 91, 135, 170, 176, 179.5] {
            let p = V(0, 0), q = V(6000, 0), r = V.direction(degrees) * 5000
            let s = FloorShape(floor([(p.x, p.y, q.x, q.y, 200), (r.x, r.y, p.x, p.y, 120), (q.x, q.y, r.x, r.y, 80)]))
            // The same triangle by its sides, each moved inwards by half its wall
            let a = q.distance(r), b = p.distance(r), c = p.distance(q), whole = abs((q - p).cross(r - p)) / 2
            // Barycentric: moving each side by d takes (d·side)/(2·area) from the scale
            let k = 1 - (40 * a + 60 * b + 100 * c) / (2 * whole)
            // A room only when it is large and wide enough
            let isRoom = k > 0 && whole * k * k >= 50_000 && 2 * whole * k / (a + b + c) >= 50
            #expect(!s.hasFailed && s.rooms.count == (isRoom ? 1 : 0), "\(degrees): \(s.rooms.map(\.area))")
            if let room = s.rooms.first { #expect(near(room.area, whole * k * k, 60), "\(degrees)") }
        }
    }
    @Test func outlinesAreSimple() {
        var dice = Dice(5)
        for _ in 0..<300 {
            let c = V(0, 0), n = Int.random(in: 1...5, using: &dice)
            var lines = (0..<n).map { _ in let e = V.direction(.random(in: 0..<360, using: &dice)) * .random(in: 60...3000, using: &dice); return Bool.random(using: &dice) ? (c.x, c.y, e.x, e.y, Double.random(in: 40...500, using: &dice)) : (e.x, e.y, c.x, c.y, Double.random(in: 40...500, using: &dice)) }
            if Bool.random(using: &dice) { let u = V.direction(.random(in: 0..<360, using: &dice)); lines.append((-u.x * 900, -u.y * 900, u.x * 700, u.y * 700, 240)) }
            let f = floor(lines), s = FloorShape(f)
            #expect(!s.hasFailed)
            for w in f.walls {
                let o = s.walls[w.id]!.outline
                for i in 0..<6 { for j in 0..<6 where (i + 1) % 6 != j && (j + 1) % 6 != i && i != j { #expect(!Geo.cross(o[i], o[(i + 1) % 6], o[j], o[(j + 1) % 6])) } }
                #expect(abs(Geo.area(o)) > 0.2 * w.length * w.thickness)
                // All of the wall is covered, all along
                for k in 0...20 { let p = w.a + (w.b - w.a) * (0.001 + 0.998 * Double(k) / 20); #expect(s.borders.reduce(0) { $0 + (Geo.contains($1, p) ? (Geo.area($1) > 0 ? 1 : -1) : 0) } > 0) }
            }
        }
    }
    @Test func tooManyCrossingsSaySo() {
        var lines: [(Double, Double, Double, Double, Double)] = []
        for i in 0..<400 { let k = Double(i) * 50; lines.append(i % 2 == 0 ? (0, k, 50_000, k, 20) : (k, 0, k, 50_000, 20)) }
        let s = FloorShape(floor(lines))
        #expect(s.hasFailed && s.rooms.isEmpty)
    }
    @Test func visibleCorners() {
        let f = floor(square + [(2100, 0, 2100, 3200, 100)]), s = FloorShape(f), w = f.walls[4]
        // From face to face, although the wall runs to the middle of the others
        #expect(near(s.walls[w.id]!.length(side: 1), 3000) && near(s.walls[w.id]!.length(side: -1), 3000))
        // Walked clockwise, the inside is on the right
        #expect(near(s.walls[10]!.length(side: 1), 4000) && near(s.walls[10]!.length(side: -1), 4400))
        #expect(s.faces(f.walls[0], side: 1).map { $0.0.distance($0.1) }.map { ($0 * 100).rounded() / 100 } == [1950, 1950])
        #expect(s.faces(f.walls[0], side: -1).map { $0.0.distance($0.1) }.map { ($0 * 100).rounded() / 100 } == [4400])
    }
}

/// In a closed outer wall, rooms and gaps together are exactly the inside without the walls.
@Suite struct RandomTests {
    @Test(arguments: 0..<60) func straightPlans(_ seed: Int) {
        var dice = Dice(UInt64(seed) + 1)
        let w = 12_000.0, h = 9000.0
        var lines = ring([(0, 0), (w, 0), (w, h), (0, h)], 300)
        for _ in 0..<Int.random(in: 2...14, using: &dice) {
            let t = [80.0, 100, 115, 175, 240].randomElement(using: &dice)!, x = (Double.random(in: 300...w - 300, using: &dice) / 50).rounded() * 50, y = (Double.random(in: 300...h - 300, using: &dice) / 50).rounded() * 50
            // Between other walls, across them, or loose in a room
            let a = Bool.random(using: &dice) ? 0 : (Double.random(in: 0...1, using: &dice) * 60).rounded() / 60, b = Bool.random(using: &dice) ? 1 : (Double.random(in: 0...1, using: &dice) * 60).rounded() / 60
            guard abs(b - a) * h > 100 else { continue }
            lines.append(Bool.random(using: &dice) ? (x, a * h, x, b * h, t) : (a * w, y, b * w, y, t))
        }
        let f = floor(lines), s = FloorShape(f)
        // Plain rectangles, longer by half a wall at both ends of the outer ones only
        let raw = f.walls.enumerated().map { i, l -> [V] in let u = l.along, n = u.right * (l.thickness / 2), e = u * (i < 4 ? 150 : 0); return [l.a - e - n, l.b + e - n, l.b + e + n, l.a - e + n] }
        let (covered, free) = Strips.areas(raw), found = (s.rooms + s.gaps).reduce(0) { $0 + $1.area }
        #expect(!s.hasFailed)
        // Loose corners of two walls get their tip only in the app; compare its own outlines then
        let own = Strips.areas(f.walls.map { s.walls[$0.id]!.outline })
        #expect(near(found, own.between, 60), "\(found) \(own.between)")
        #expect(found <= free + 60 && free - found < 200_000, "\(free) \(found)")
        #expect(near(s.borders.reduce(0) { $0 + Geo.area($1) }, own.covered, 60) && own.covered >= covered - 60)
        check(s, f)
    }
    @Test(arguments: 0..<60) func slantedPlans(_ seed: Int) {
        var dice = Dice(UInt64(seed) + 1000)
        let w = 12_000.0, h = 9000.0
        var lines = ring([(0, 0), (w, 0), (w, h), (0, h)], 300)
        for _ in 0..<Int.random(in: 2...12, using: &dice) {
            func on(_ i: Int) -> V { let l = lines[i], t = Double.random(in: 0.1...0.9, using: &dice); return V(l.0 + (l.2 - l.0) * t, l.1 + (l.3 - l.1) * t).onGrid }
            let a = on(.random(in: 0..<lines.count, using: &dice)), b = on(.random(in: 0..<lines.count, using: &dice))
            if a.distance(b) > 300 { lines.append((a.x, a.y, b.x, b.y, .random(in: 60...250, using: &dice).rounded())) }
        }
        let f = floor(lines), s = FloorShape(f), own = Strips.areas(f.walls.map { s.walls[$0.id]!.outline }), found = (s.rooms + s.gaps).reduce(0) { $0 + $1.area }
        #expect(!s.hasFailed)
        // The triangles at blunt corners are not in the outlines
        #expect(found <= own.between + 100 && own.between - found < 60_000, "\(own.between) \(found)")
        check(s, f)
    }
    /// Walls that cross at tiny angles, close to each other: here plain rounding creeps along the grid and finds no end.
    @Test(arguments: 0..<120) func nearlyParallelBundles(_ seed: Int) {
        var dice = Dice(UInt64(seed) + 5000)
        var lines = ring([(0, 0), (12_000, 0), (12_000, 9000), (0, 9000)], 300)
        let y = Double.random(in: 1000...8000, using: &dice), slope = Double.random(in: -300...300, using: &dice), wild = [0.01, 1, 40, 400][seed % 4]
        for _ in 0..<Int.random(in: 3...12, using: &dice) { lines.append((0, y + .random(in: -wild...wild, using: &dice), 12_000, y + slope + .random(in: -wild...wild, using: &dice), [80.0, 100, 115].randomElement(using: &dice)!)) }
        let f = floor(lines), s = FloorShape(f), own = Strips.areas(f.walls.map { s.walls[$0.id]!.outline }), found = (s.rooms + s.gaps).reduce(0) { $0 + $1.area }
        #expect(!s.hasFailed && near(found, own.between, 200), "\(own.between) \(found)")
        #expect(s.rooms.count >= 2)
    }
    func check(_ s: FloorShape, _ f: Floor) {
        let raster = Raster(f.walls.map { s.walls[$0.id]!.outline }, step: 20)
        for r in s.rooms where r.area > 400_000 && r.area / r.outline > 100 {
            let m = r.middle
            #expect(r.contains(m) && r.distance(m) > 5)
            #expect(s.rooms.filter { $0.contains(m) }.count == 1)
            var rough = raster.area(from: m), step = 20.0
            // A slit narrower than a cell can only be seen by a finer raster
            if abs(rough - r.area) >= r.outline * step + 5000 { step = 5; rough = Raster(f.walls.map { s.walls[$0.id]!.outline }, step: step).area(from: m) }
            // The raster is wrong by at most about its step along the edge
            #expect(abs(rough - r.area) < r.outline * step + 5000, "\(rough) \(r.area) \(r.outer) \(f.walls.map { ($0.a, $0.b, $0.thickness) })")
        }
    }
    @Test func turningAndMovingChangesNothing() {
        var dice = Dice(77)
        let lines = ring([(0, 0), (9000, 0), (9000, 7000), (0, 7000)], 240) + [(4000, 0, 4000, 7000, 115), (4000, 3000, 9000, 3000, 100), (0, 4000, 4000, 4000, 100)]
        let base = FloorShape(floor(lines)).rooms.map(\.area).sorted()
        #expect(base.count == 4)
        for _ in 0..<40 {
            let d = Double.random(in: 0..<360, using: &dice), o = V(.random(in: -400_000...400_000, using: &dice), .random(in: -400_000...400_000, using: &dice))
            let s = FloorShape(floor(lines.map { let p = V($0.0, $0.1).turned(d) + o, q = V($0.2, $0.3).turned(d) + o; return (p.x, p.y, q.x, q.y, $0.4) }))
            #expect(s.rooms.count == 4 && zip(s.rooms.map(\.area).sorted(), base).allSatisfy { near($0, $1, 60) }, "\(d) \(o)")
        }
    }
    @Test func threeHundredWallsAreQuick() {
        var lines = ring([(0, 0), (60_000, 0), (60_000, 40_000), (0, 40_000)], 300)
        for i in 1..<15 { lines.append((Double(i) * 4000, 0, Double(i) * 4000, 40_000, 200)) }
        for i in 0..<15 { for j in 1..<20 { lines.append((Double(i) * 4000, Double(j) * 2000, Double(i + 1) * 4000, Double(j) * 2000, 100)) } }
        let f = floor(lines), start = Date(), s = FloorShape(f), time = Date().timeIntervalSince(start)
        print("     \(lines.count) walls, \(s.rooms.count) rooms: \(Int(time * 1000)) ms")
        #expect(s.rooms.count == 300)
        #expect(time < 2)
    }
}
