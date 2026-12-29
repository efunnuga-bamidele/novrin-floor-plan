import AppKit
import FloorCore
import Foundation
import Testing
@testable import NovrinFloorPlan

@MainActor private func square() -> PlanModel {
    let m = PlanModel(Template.empty.make(.m))
    m.thickness = 100
    m.addRoom(V(0, 0), V(4000, 3000))
    return m
}

@MainActor @Suite struct ModelTests {
    @Test func typingIsOneStepAndCountsFromTheBeginning() throws {
        let m = square(), before = m.project, w = m.floor.walls[0].id
        // “6”, “60”, “600” … as they are typed, some of them not possible
        for v in [60.0, 600, 6000] { m.edit("Length", key: "k") { try $0.set(length: v, of: w, moving: .b) } }
        #expect(abs(m.floor.wall(w)!.length - 6000) < 0.01)
        m.undo()
        #expect(m.project == before)
        m.redo()
        #expect(abs(m.floor.wall(w)!.length - 6000) < 0.01)
    }
    @Test func typedBackLeavesNoStep() {
        let m = square(), title = m.undoTitle, id = m.floor.rooms[0].id, name = m.floor.rooms[0].name
        m.pick([id])
        _ = m.change(room: id, "Name", key: "n") { $0.name = "A" }
        #expect(m.undoTitle == "Name")
        _ = m.change(room: id, "Name", key: "n") { $0.name = name }
        #expect(m.undoTitle == title)
    }
    @Test func whatIsRefusedChangesNothing() {
        let m = square(), before = m.project, r = m.revision
        let why = m.edit("Bad") { f in f.walls[0].thickness = .nan }
        #expect(why != nil && m.project == before && m.revision == r && m.said.hasPrefix("Not changed."))
        #expect(m.edit("Far") { try $0.move(Set($0.walls.map(\.id)), by: V(1e7, 0)) } != nil)
        #expect(m.edit("Bad") { $0.walls[0].a = V(.infinity, 0) } != nil && m.edit("Bad") { $0.walls[0].b = V(1e300, 0) } != nil)
        #expect(!m.preview("Bad") { $0.walls[0].b = V(0, .nan) })
        #expect(m.project == before)
    }
    /// Shapes on the screen always belong to the plan, through every kind of change and back.
    @Test func shapesFollowEveryStep() {
        let m = square()
        func same() -> Bool { let s = m.project.shapes(); return m.project.floors.allSatisfy { f in s[f.id]!.rooms.map(\.area) == m.shapes[f.id]?.rooms.map(\.area) } }
        m.addWall(V(2000, -50), V(2000, 3050)); #expect(same())
        m.addFloor(copyWalls: true); #expect(same())
        m.pick([m.floor.walls[0].id]); m.nudge(0, -1, far: true); m.nudge(0, -1, far: true); #expect(same())
        m.delete(); #expect(same())
        m.moveFloor(up: false); #expect(same())
        while m.undoTitle != nil { m.undo(); #expect(same()) }
        #expect(m.project.floors.count == 1 && m.floor.walls.isEmpty)
        while m.redoTitle != nil { m.redo(); #expect(same()) }
        #expect(m.project.floors.count == 2)
        m.deleteFloor(); #expect(same() && m.project.floors.count == 1)
    }
    @Test func aDragIsSeenBeforeItIsMade() {
        let m = square(), before = m.project, w = m.floor.walls.first { abs($0.along.x) < 0.01 }!.id, area = m.shape.rooms[0].area
        m.preview("Move") { try $0.move([w], by: V(500, 0)) }
        #expect(m.project == before && m.shape.rooms[0].area != area)
        m.escape()
        #expect(m.draft == nil && m.shape.rooms[0].area == area)
        m.preview("Move") { try $0.move([w], by: V(500, 0)) }
        let seen = m.shape.rooms[0].area
        m.keepDraft()
        #expect(m.shape.rooms[0].area == seen && m.undoTitle == "Move")
        m.undo()
        #expect(m.project == before)
    }
    @Test func nudgesAreOneStep() {
        let m = square()
        let t = m.add(Thing(id: 0, kind: "table", at: V(2000, 1500)))!
        m.pick([t])
        for _ in 0..<5 { m.nudge(1, 0, far: false) }
        #expect(m.floor.thing(t)!.at == V(2050, 1500))
        m.undo()
        #expect(m.floor.thing(t)!.at == V(2000, 1500))
        m.nudge(0, 1, far: true)
        #expect(m.floor.thing(t)!.at == V(2000, 1600))
    }
    @Test func aDoorStaysInItsWall() {
        let m = square(), w = m.floor.walls[0]
        let d = m.add(Opening(id: 0, wall: w.id, kind: .door, at: 500, width: 800))!
        m.change(opening: d, "Width") { $0.width = 2000 }
        let o = m.floor.opening(d)!
        #expect(o.width == 2000 && o.at >= 1000)
        #expect(m.change(opening: d, "Width") { $0.width = 5000 } != nil && m.floor.opening(d) == o)
        m.pick([w.id]); m.delete()
        #expect(m.floor.openings.isEmpty)
    }
    /// Found by a reviewer: the names went by the rooms of the plan that was left.
    @Test func goingBackPutsEveryNameInItsRoom() {
        for reads in [false, true] {
            var p = Project(floors: [Floor(id: 1, name: "Ground floor")]), shapes: [Int: FloorShape] = [:], n = 10
            func id() -> Int { n += 1; return n }
            p.floors[0].addRoom(V(0, 0), V(2000, 3000), thickness: 100, newID: id)
            p.floors[0].addRoom(V(2100, 0), V(6000, 3000), thickness: 100, newID: id)
            _ = p.settle(from: nil, shapes: &shapes)
            for i in p.floors[0].rooms.indices { p.floors[0].rooms[i].name = p.floors[0].rooms[i].at.x < 2050 ? "Bath" : "Living" }
            let m = PlanModel(p), middle = m.floor.walls.first { $0.a.x == 2050 && $0.b.x == 2050 }!.id, start = m.project
            func areas() -> [String: Double] { Dictionary(uniqueKeysWithValues: Lists.rooms(m.project, m.shapes).map { ($0.name, ($0.area / 1e4).rounded() / 100) }) }
            #expect(areas() == ["Bath": 6, "Living": 11.7])
            #expect(m.edit("Move") { try $0.move(wall: middle, by: V(2000, 0)) } == nil)
            #expect(m.edit("Delete") { $0.delete([middle]) } == nil && areas().count == 1)
            if reads { m.replace(start) } else { m.goBackToOpened() }
            #expect(areas() == ["Bath": 6, "Living": 11.7] && m.project == start, "\(areas())")
            m.undo()
            #expect(areas().count == 1)
        }
    }
    @Test func undoStopsAt200() {
        let m = square(), id = m.floor.rooms[0].id
        for i in 0..<250 { m.endStep(); m.change(room: id, "Name") { $0.name = "\(i)" } }
        var n = 0
        while m.undoTitle != nil { m.undo(); n += 1 }
        #expect(n == 200)
    }
    @Test func examplesBeginCleanInEveryUnit() async {
        for t in Template.allCases { for u in LengthUnit.allCases {
            let m = PlanModel(Template.empty.make(.m), showsStart: true)
            m.begin(t, u, date: "2026-12-29")
            #expect(!m.showsStart && m.undoTitle == nil && m.project.problem == nil && m.project.unit == u)
        } }
    }
}

@MainActor @Suite struct KeeperTests {
    private func folder() -> URL { let u = FileManager.default.temporaryDirectory.appendingPathComponent("floor-test-\(UUID().uuidString)"); try! FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u }
    private func until(_ s: Double = 8, _ c: () -> Bool) async -> Bool { let end = Date().addingTimeInterval(s); while !c(), Date() < end { try? await Task.sleep(for: .milliseconds(20)) }; return c() }

    @Test func aFileThatAnotherProgramChangedIsKept() async throws {
        let dir = folder(); defer { try? FileManager.default.removeItem(at: dir) }
        let m = square(), k = Keeper(m, recovery: nil), f = dir.appendingPathComponent("a.nfloor")
        k.pause = 0.05
        #expect(k.save(as: f))
        #expect(try Store.load(f).0 == m.project)
        try Data("x".utf8).write(to: f)
        m.addWall(V(1000, 0), V(1000, 3000))
        #expect(await until { k.problem?.kind == .changedOutside })
        #expect(try Data(contentsOf: f) == Data("x".utf8) && k.hasUnsaved)
        #expect(!k.saveNow())
        #expect(try Data(contentsOf: f) == Data("x".utf8))
        // Only when the user says so
        #expect(k.save(as: f) && k.problem == nil)
        #expect(try Store.load(f).0 == m.project)
    }
    @Test func theLastOfManyChangesIsSaved() async throws {
        let dir = folder(); defer { try? FileManager.default.removeItem(at: dir) }
        let m = square(), k = Keeper(m, recovery: nil), f = dir.appendingPathComponent("a.nfloor"), id = m.floor.rooms[0].id
        (k.pause, k.latest) = (0.05, 0.1)
        #expect(k.save(as: f))
        for i in 0..<60 { m.change(room: id, "Name") { $0.name = "Room \(i)" }; try await Task.sleep(for: .milliseconds(8)) }
        #expect(await until { !k.hasUnsaved })
        #expect(try Store.load(f).0 == m.project && m.floor.rooms[0].name == "Room 59")
    }
    /// Save As to a place that does not answer: the old file goes on being saved.
    @Test func afterAPlaceThatDoesNotAnswerTheOldFileIsSavedAgain() async throws {
        let dir = folder(); defer { try? FileManager.default.removeItem(at: dir) }
        let m = square(), k = Keeper(m, recovery: nil), f = dir.appendingPathComponent("a.nfloor")
        (k.pause, k.latest) = (0.05, 0.1)
        #expect(k.save(as: f))
        m.change(room: m.floor.rooms[0].id, "Name") { $0.name = "Before" }
        k.patience = 0
        #expect(!k.save(as: dir.appendingPathComponent("b.nfloor")) && k.url == f)
        k.patience = 10
        #expect(await until { (try? Store.load(f).0.floors[0].rooms[0].name) == "Before" })
        m.change(room: m.floor.rooms[0].id, "Name") { $0.name = "After" }
        #expect(await until { (try? Store.load(f).0.floors[0].rooms[0].name) == "After" })
    }
}
