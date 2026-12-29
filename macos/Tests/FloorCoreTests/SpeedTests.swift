import CoreGraphics
import Foundation
import Testing
@testable import FloorCore

/// 300 walls, 150 doors and windows, 1,000 things.
func largePlan() -> Project {
    var p = Project(), n = 2
    func id() -> Int { defer { n += 1 }; return n }
    for y in 0...9 { for x in 0..<14 { p.floors[0].walls.append(Wall(id: id(), V(Double(x) * 4000, Double(y) * 4000), V(Double(x + 1) * 4000, Double(y) * 4000), thickness: y % 9 == 0 ? 300 : 120)) } }
    for x in 0...14 { for y in 0..<9 { p.floors[0].walls.append(Wall(id: id(), V(Double(x) * 4000, Double(y) * 4000), V(Double(x) * 4000, Double(y + 1) * 4000), thickness: x % 14 == 0 ? 300 : 120)) } }
    // Some more, slanted ones
    for i in 0..<25 { p.floors[0].walls.append(Wall(id: id(), V(Double(i % 13) * 4000 + 500, Double(i / 13) * 8000 + 700), V(Double(i % 13) * 4000 + 3300, Double(i / 13) * 8000 + 3100), thickness: 100)) }
    for w in p.floors[0].walls where w.id % 2 == 0 && w.length == 4000 { p.floors[0].openings.append(Opening(id: id(), wall: w.id, kind: w.id % 4 == 0 ? .door : .window, at: 2600, side: w.id % 3 == 0 ? 1 : -1)) }
    let kinds = ["desk", "officechair", "plant", "sofa2", "table", "chair", "cupboard", "socket", "ceilinglight"]
    for i in 0..<1000 { let r = i % 126, k = i / 126; p.floors[0].things.append(Thing(id: id(), kind: kinds[i % kinds.count], at: V(Double(r % 14) * 4000 + 800 + Double(k % 3) * 1150, Double(r / 14) * 4000 + 800 + Double(k / 3) * 1100))) }
    return p
}

@Suite(.serialized) struct SpeedTests {
    /// Generous limits, for a busy computer and a build that is not made fast. The times are printed.
    @Test func aLargePlanIsWorkedOnSmoothly() throws {
        var p = largePlan(), s: [Int: FloorShape] = [:]
        #expect(p.floors[0].walls.count == 300 && p.floors[0].things.count == 1000)
        _ = p.settle(from: nil, shapes: &s)
        #expect(p.problem == nil && s[1]!.rooms.count >= 126)
        let clock = ContinuousClock()
        func best(_ what: String, _ limit: Double, _ f: () throws -> Void) rethrows {
            let t = try (0..<5).map { _ in try clock.measure(f) }.min()!, ms = Double(t.components.attoseconds) / 1e15 + Double(t.components.seconds) * 1000
            print("    \(what): \(String(format: "%.1f", ms)) ms")
            #expect(ms < limit, "\(what)")
        }
        let wall = p.floors[0].walls[20].id, thing = p.floors[0].things[500].id
        best("a wall is moved", 3000) { var q = p, t = s; try! q.floors[0].move([wall], by: V(0, 50)); _ = q.settle(from: p, shapes: &t); _ = q.problem }
        best("a thing is moved", 300) { var q = p, t = s; try! q.floors[0].move([thing], by: V(50, 0)); _ = q.settle(from: p, shapes: &t); _ = q.problem }
        best("checks", 3000) { _ = Checks.run(p, s) }
        let c = CGContext(data: nil, width: 2400, height: 1600, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.scaleBy(x: 0.04, y: 0.04)
        best("drawing", 1500) { Painter(.light, .init(line: 25, letter: 250, unit: .m)).draw(p.floors[0], s[1]!, in: c) }
        try best("saving", 1500) { _ = try FileFormat.write(p) }
        best("3D bodies", 1500) { _ = Space.walls(p.floors[0], s[1]!) + Space.leaves(p.floors[0]) + Space.things(p.floors[0], electric: true) }
    }
}
