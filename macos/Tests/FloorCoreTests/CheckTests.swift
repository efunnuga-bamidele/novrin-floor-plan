import Foundation
import Testing
@testable import FloorCore

@Suite struct CheckTests {
    private func rules(_ f: Floor) -> Set<Finding.Rule> { Set(Checks.run(f, FloorShape(f), .m).map(\.rule)) }
    private func withDoor(_ side: Int = 1, at: Double = 1000, _ more: [Thing] = []) -> Floor {
        var f = oneRoom()
        f.openings = [Opening(id: 50, wall: 10, kind: .door, at: at, width: 900, side: side)]
        f.things = more
        return f
    }
    @Test func aGoodRoomHasNoFindings() { #expect(rules(withDoor()).isEmpty) }
    @Test func aRoomWithoutDoor() {
        var f = oneRoom()
        #expect(rules(f) == [.noDoor])
        f.openings = [Opening(id: 50, wall: 10, kind: .window, at: 1000)]
        #expect(rules(f) == [.noDoor])
        f.openings[0].kind = .opening
        #expect(rules(f).isEmpty)
        // The one behind has none
        f = floor(ring([(0, 0), (4200, 0), (4200, 3200), (0, 3200)]) + [(2100, 0, 2100, 3200, 100)])
        f.openings = [Opening(id: 50, wall: 13, kind: .door, at: 1000)]
        #expect(Checks.run(f, FloorShape(f), .m).filter { $0.rule == .noDoor }.count == 1)
    }
    @Test func aDoorAgainstFurniture() {
        // The door swings from x 550 to 1,450 and 900 deep below y 100; hinge at 550
        func box(_ x: Double, _ y: Double) -> [Thing] { [Thing(id: 60, kind: "box", at: V(x, y))] }
        #expect(rules(withDoor(1, box(1000, 1400))) == [.doorHitsThing])
        #expect(rules(withDoor(1, box(1050, 1500))).isEmpty, "just touching: 550 to 1,550, from y 1,000")
        #expect(rules(withDoor(1, box(1050, 1490))) == [.doorHitsThing])
        // Only the quarter circle counts: its corner at 45° is 636 away
        #expect(rules(withDoor(1, box(550 + 660 + 500, 100 + 660 + 500))).isEmpty && rules(withDoor(1, box(550 + 600 + 500, 100 + 600 + 500))) == [.doorHitsThing])
        #expect(rules(withDoor(-1, box(1000, 1200))).isEmpty, "it opens to the outside")
        #expect(rules(withDoor(1, [Thing(id: 60, kind: "rug", at: V(1300, 1100))])).isEmpty)
        #expect(rules(withDoor(1, [Thing(id: 60, kind: "wallcabinet", at: V(1000, 400), z: 2100)])).isEmpty)
        #expect(rules(withDoor(1, [Thing(id: 60, kind: "socket", at: V(1000, 180))])).isEmpty)
        #expect(rules(withDoor(1, [Thing(id: 60, kind: "column", at: V(1000, 700))])) == [.doorHitsWall])
    }
    @Test func doorsAgainstEachOther() {
        // Top wall near the left corner, and left wall near the same corner
        var f = withDoor(1, at: 600)
        f.openings[0].hinge = .b
        f.openings.append(Opening(id: 51, wall: 13, kind: .door, at: 3200 - 600, width: 900, hinge: .a))
        #expect(rules(f) == [.doorHitsDoor])
        f.openings[1].side = -1
        #expect(rules(f).isEmpty)
    }
    @Test func aDoorAgainstAWall() {
        // Hinge away from the corner, 100 mm to the side wall: no room for the leaf
        #expect(rules(withDoor(1, at: 550)).isEmpty)
        var f = oneRoom([(1300, 0, 1300, 1000, 100)])
        f.openings = [Opening(id: 50, wall: 10, kind: .door, at: 700, width: 900), Opening(id: 51, wall: 11, kind: .opening, at: 1500)]
        #expect(rules(f).isEmpty)
        f.openings[0].at = 850
        #expect(rules(f) == [.doorHitsWall, .openingAcrossWall])
    }
    @Test func thingsInWallsAndOpenings() {
        #expect(rules(withDoor(1, [Thing(id: 60, kind: "sofa2", at: V(3000, 545))])).isEmpty, "5 mm are allowed")
        #expect(rules(withDoor(1, [Thing(id: 60, kind: "sofa2", at: V(3000, 540))])) == [.thingInWall])
        #expect(rules(withDoor(1, [Thing(id: 60, kind: "sofa2", at: V(3000, 0))])) == [.thingInWall])
        var f = withDoor()
        f.openings.append(Opening(id: 51, wall: 10, kind: .window, at: 1500))
        #expect(rules(f) == [.openingsMeet])
        f.openings[1].sill = 2100
        #expect(rules(f).isEmpty)
    }
    @Test func walls() {
        var f = withDoor()
        f.walls.append(Wall(id: 20, V(2500, 3200), V(2500, 150), thickness: 100))
        #expect(rules(f) == [.nearlyJoined])
        f.walls[4] = Wall(id: 20, V(2500, 3200), V(2500, 1500), thickness: 100)
        #expect(rules(f).isEmpty)
        f.walls[4] = Wall(id: 20, V(2500, 3150), V(3500, 3150), thickness: 100)
        #expect(rules(f).contains(.wallsOnEachOther))
        f = floor(ring([(0, 0), (4200, 0), (4200, 3200), (0, 3200)]) + [(0, 1500, 4200, 1500, 100), (0, 1630, 4200, 1630, 100)])
        #expect(rules(f) == [.noDoor, .gap], "\(Checks.run(f, FloorShape(f), .m).map(\.text))")
    }
}
