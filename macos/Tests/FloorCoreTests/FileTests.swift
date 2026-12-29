import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import FloorCore

func jpeg(_ w: Int, _ h: Int) -> Data {
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    c.setFillColor(CGColor(gray: 0.9, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
    let d = NSMutableData(), to = CGImageDestinationCreateWithData(d, UTType.jpeg.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(to, c.makeImage()!, nil); CGImageDestinationFinalize(to)
    return d as Data
}
/// Something of everything.
func fullProject() -> Project {
    var p = Template.house.make(.cm)
    p.titleBlock.title = "Test \"house\" \\ line\nand = more 🏠"; p.titleBlock.date = "2026-12-29"
    p.floors[0].walls[1].height = 2300.5
    p.floors[0].things[0].isMirrored = true; p.floors[0].things[0].name = "Höhe ≤ 5"; p.floors[0].things[0].colour = "A1B2C3"; p.floors[0].things[1].angle = 33.333
    var n = p.nextID
    func id() -> Int { defer { n += 1 }; return n }
    p.floors[0].dimensions += [Dimension(id: id(), from: .opening(p.floors[0].openings[0].id, .a, side: -1), to: .thing(p.floors[0].things[2].id, corner: 3), place: 123.456, direction: .horizontal), Dimension(id: id(), from: .free(V(1, 2.5)), to: .thing(p.floors[0].things[2].id, corner: 4), place: 0, direction: .vertical)]
    p.floors[0].rooms.append(Room(id: id(), name: "Gone", at: V(-9000, 0), isAsleep: true))
    p.floors[0].notes = [Note(id: id(), at: V(1, 1), text: "Two\nlines", size: 200, angle: 90)]
    var u = Underlay(image: jpeg(40, 30), wide: 40, high: 30, scale: 12.345678901)
    u.at = V(-5, 7); u.angle = 1.5; u.opacity = 0.35; u.isHidden = true
    p.floors[1].underlay = u
    return p
}

@Suite struct FileTests {
    private func text(_ p: Project) -> String { String(decoding: FileFormat.write(p), as: UTF8.self) }
    private func kind(_ s: String) -> Trouble.Kind? { do throws(Trouble) { _ = try FileFormat.read(Data(s.utf8)); return nil } catch { return error.kind } }

    @Test func everythingComesBack() throws {
        for p in [fullProject(), Project()] + Template.allCases.map({ $0.make(.m) }) {
            #expect(p.problem == nil)
            let d = FileFormat.write(p), q = try FileFormat.read(d)
            #expect(q == p && FileFormat.write(q) == d)
        }
    }
    @Test func whatTheDesignShowsCanBeRead() throws {
        let doc = try String(contentsOf: URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../docs/design.md"), encoding: .utf8)
        let from = doc.range(of: "```json\n")!.upperBound, to = doc.range(of: "```", range: from..<doc.endIndex)!.lowerBound
        let p = try FileFormat.read(Data(doc[from..<to].utf8))
        #expect(p.titleBlock.title == "Holiday flat" && p.floors[0].things.count == 1 && p.floors[0].openings[0].hinge == .a)
    }
    @Test func wrongFilesAreRefused() {
        let good = text(fullProject())
        #expect(kind(good) == nil)
        #expect(kind("") == .damaged && kind("hello") == .damaged && kind("{}") == .notOurs && kind("{\"format\": \"novrin-panel\", \"version\": 1}") == .notOurs)
        #expect(kind(good.replacingOccurrences(of: "\"version\": 1", with: "\"version\": 2")) == .newer)
        for (a, b) in [("\"thickness\": 360", "\"thickness\": 0"), ("\"thickness\": 360", "\"thickness\": 1e999"), ("\"thickness\": 360", "\"thickness\": NaN"), ("\"thickness\": 360", "\"thicknes\": 360"), ("\"kind\": \"door\"", "\"kind\": \"gate\""), ("\"kind\": \"fridge\"", "\"kind\": \"dragon\""),
                       ("\"wall\": 2,", "\"wall\": 99999,"), ("\"side\": 1", "\"side\": 0.5"), ("\"side\": 1", "\"side\": 3"), ("\"colour\": \"A1B2C3\"", "\"colour\": \"red\""), ("\"scale\": 12.345678901", "\"scale\": 0"), ("\"pixels\": [40, 30]", "\"pixels\": [41, 30]"), ("\"corner\": 3", "\"corner\": 5"), ("\"height\": 2300.5", "\"height\": \"2300\"")] {
            #expect(good.contains(a), "\(a)")
            let r = good.range(of: a)!
            #expect(kind(good.replacingCharacters(in: r, with: b)) == .damaged, "\(b)")
        }
        // Twice the same number
        var p = Project(); p.floors[0].walls = [Wall(id: 5, V(0, 0), V(1000, 0)), Wall(id: 5, V(0, 0), V(0, 1000))]
        #expect(kind(text(p)) == .damaged)
        p.floors[0].walls = (0...Limits.walls).map { Wall(id: $0 + 5, V(0, Double($0)), V(1000, Double($0))) }
        #expect(kind(text(p)) == .damaged)
        #expect(kind(String(repeating: "[", count: 100_000)) == .damaged)
    }
    /// Bytes changed, cut and doubled at random: never a crash, and what is read is always valid.
    @Test(arguments: 0..<6) func brokenBytes(_ part: Int) {
        var small = Template.room.make(.m); small.floors[0].underlay = Underlay(image: jpeg(8, 8), wide: 8, high: 8, scale: 10)
        let good = FileFormat.write(small)
        var d = Dice(UInt64(900 + part)), read = 0
        for _ in 0..<700 {
            var b = good
            for _ in 0..<Int.random(in: 1...3, using: &d) {
                let i = Int.random(in: 0..<b.count - 40, using: &d)
                switch Int.random(in: 0...3, using: &d) {
                case 0: b[i] = UInt8.random(in: 0...255, using: &d)
                case 1: b.removeSubrange(i..<i + Int.random(in: 1...30, using: &d))
                case 2: b.insert(contentsOf: b[i..<i + 20], at: i)
                default: b.replaceSubrange(i..<i + 1, with: Data(["9", "-", "1e9", "null", "\"", "}"].randomElement(using: &d)!.utf8))
                }
            }
            if let p = try? FileFormat.read(b) { read += 1; #expect(p.problem == nil); _ = Checks.run(p, [:]) }
        }
        #expect(read < 700)
    }
    @Test func pictures() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let big = dir.appending(path: "big.jpg"), bad = dir.appending(path: "bad.jpg"), pdf = dir.appending(path: "plan.pdf")
        try jpeg(6000, 3000).write(to: big)
        let u = try Pictures.underlay(big, wide: 8000)
        #expect(u.pixelsWide == 4096 && u.pixelsHigh == 2048 && near(u.scale * 4096, 8000, 0.001) && Pictures.open(u)?.width == 4096)
        try Data("nothing".utf8).write(to: bad)
        #expect(throws: Trouble.self) { try Pictures.underlay(bad, wide: 8000) }
        // A page of 200 × 100 points, black in the upper left corner
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 200, height: 100)
        let c = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
        c.beginPDFPage(nil); c.fill(CGRect(x: 0, y: 50, width: 100, height: 50)); c.endPDFPage(); c.closePDF()
        try (data as Data).write(to: pdf)
        let v = try Pictures.underlay(pdf, wide: 1000), i = Pictures.open(v)!
        #expect(v.pixelsWide == 3500 && v.pixelsHigh == 1750)
        let px = CGContext(data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 8, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        px.draw(i, in: CGRect(x: 0, y: 0, width: 2, height: 2))
        let b = px.data!.assumingMemoryBound(to: UInt8.self)
        #expect(b[0] < 60 && b[4] > 215 && b[8] > 215 && b[12] > 215, "\([b[0], b[4], b[8], b[12]])")
    }
    @Test func scaleOfAPicture() {
        var u = Underlay(image: Data(), wide: 100, high: 100, scale: 10)
        u.at = V(500, 500); u.angle = 30
        let p = u.toPlan(V(20, 30)), q = u.toPlan(V(80, 40))
        let done = u.setDistance(p, q, 3000)
        #expect(done)
        #expect(near(u.toPlan(V(20, 30)).distance(p), 0) && near(u.toPlan(V(20, 30)).distance(u.toPlan(V(80, 40))), 3000))
        let same = u.setDistance(p, p, 3000)
        #expect(!same)
        #expect(near(u.toPicture(u.toPlan(V(12, 34))).x, 12))
    }
}

@Suite struct StoreTests {
    private func folder() throws -> URL { let u = FileManager.default.temporaryDirectory.appending(path: "floor-" + UUID().uuidString); try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u }
    @Test func savingAndChangesFromOutside() throws {
        let dir = try folder(); defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "a.nfloor")
        var p = Template.room.make(.m)
        var s = try Store.save(p, to: url, over: .anything)
        p.titleBlock.title = "2"
        s = try Store.save(p, to: url, over: .known(s))
        #expect(try Store.load(url).0 == p)
        try Data("other".utf8).write(to: url)
        do throws(Trouble) { try Store.save(p, to: url, over: .known(s)); Issue.record("saved") } catch { #expect(error.kind == .changedOutside) }
        #expect(try Data(contentsOf: url) == Data("other".utf8))
        try FileManager.default.removeItem(at: url)
        do throws(Trouble) { try Store.save(p, to: url, over: .known(s)); Issue.record("saved") } catch { #expect(error.kind == .gone) }
        // Locked, and a folder without rights
        try Store.save(p, to: url, over: .anything)
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: url.path)
        #expect(throws: Trouble.self) { try Store.save(p, to: url, over: .anything) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path) == ["a.nfloor"], "nothing is left lying around")
    }
    @Test func aPlanThatIsNotValidIsNeverWritten() throws {
        let dir = try folder(); defer { try? FileManager.default.removeItem(at: dir) }
        var p = Template.room.make(.m); p.floors[0].things[0].width = .nan
        #expect(throws: Trouble.self) { try Store.save(p, to: dir.appending(path: "a.nfloor"), over: .anything) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).isEmpty)
    }
    @Test func recovery() throws {
        let dir = try folder(); defer { try? FileManager.default.removeItem(at: dir) }
        do {
            let r = Recovery(dir)!
            #expect(Recovery(dir) == nil, "only one at a time")
            try r.keep(Template.room.make(.m), path: "/x/y.nfloor", slot: "one"); try r.keep(Project(), path: nil, slot: "two"); try r.keep(Project(), path: nil, slot: "three"); r.forget("three")
        }
        try Data("broken".utf8).write(to: dir.appending(path: "bad.nfloor"))
        let r = Recovery(dir)!, l = r.left()
        #expect(l.kept.map(\.path).contains("/x/y.nfloor") && l.kept.count == 2 && l.unreadable.count == 1)
        #expect(FileManager.default.fileExists(atPath: dir.appending(path: "bad.unreadable").path))
    }
}
