import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import Testing
@testable import FloorCore

func shapes(_ p: Project) -> [Int: FloorShape] { Dictionary(uniqueKeysWithValues: p.floors.map { ($0.id, FloorShape($0)) }) }

@Suite struct TemplateTests {
    @Test(arguments: Template.allCases) func templatesHaveNoFindings(_ t: Template) {
        let p = t.make(.m), s = shapes(p)
        #expect(p.problem == nil)
        #expect(Checks.run(p, s).map(\.text) == [])
        for f in p.floors { #expect(s[f.id]!.rooms.count == f.rooms.count && f.rooms.allSatisfy { !$0.isAsleep && !$0.name.hasPrefix("Room ") }) }
    }
    @Test func areasByHand() {
        // Worked out from the inside sizes
        func a(_ t: Template) -> [String: Double] { let p = t.make(.m); return Dictionary(Lists.rooms(p, shapes(p)).map { ($0.floor + " " + $0.name, ($0.area / 1000).rounded() / 1000) }, uniquingKeysWith: { a, _ in a }) }
        #expect(a(.room) == ["Ground floor Bedroom": 15.75])
        #expect(a(.flat) == ["Flat Living and kitchen": 28.8, "Flat Bedroom": 13.94, "Flat Hall": 4.25, "Flat Bath": 5.75])
        let h = a(.house)
        #expect(h["Ground floor Kitchen"] == 16.5 && h["Ground floor Living room"] == 26.95 && h["Ground floor WC"] == 3.2 && h["Ground floor Study"] == 12.76 && h["Ground floor Hall"] == 22 - 1.7 * 2.1)
    }
}

@Suite(.serialized) struct PaperTests {
    /// Draws a part of a page at `dpmm` points for a millimetre; for each row the first and last dark pixel and the longest dark run.
    private func rows(_ page: PDFPage, _ dpmm: Double, from top: Double, to bottom: Double) -> [(first: Int, last: Int, run: Int)] {
        let b = page.bounds(for: .mediaBox), k = dpmm * 25.4 / 72, w = Int((b.width * k).rounded()), h = Int(((bottom - top) * dpmm).rounded())
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        c.translateBy(x: 0, y: -(b.height * k - bottom * dpmm)); c.scaleBy(x: k, y: k)
        page.draw(with: .mediaBox, to: c)
        let d = c.data!.assumingMemoryBound(to: UInt8.self)
        var all: [(Int, Int, Int)] = [], y = 0
        while y < h {
            var x = 0, first = -1, last = -1, run = 0, longest = 0
            let r = d + y * w
            while x < w { if r[x] < 130 { if first < 0 { first = x }; last = x; run += 1; if run > longest { longest = run } } else { run = 0 }; x += 1 }
            all.append((first, last, longest)); y += 1
        }
        return all
    }
    /// A room of 4,200 × 3,200 outside 4,400 × 3,400: at 1:50 exactly 88 × 68 mm on paper, measured in the pixels of the PDF.
    @Test(arguments: [(20, PaperSize.a3), (50, .a4), (48, .letter), (100, .a4), (96, .tabloid)]) func trueToScale(_ scale: Int, _ paper: PaperSize) throws {
        var p = Project(floors: [oneRoom()])
        p.floors[0].name = ""
        var o = PaperOptions(); o.scale = scale; o.paper = paper; o.roomList = false; o.turn = .upright
        let pdf = PDFDocument(data: try Paper.pdf(p, shapes(p), o))!, page = pdf.page(at: 0)!
        #expect(pdf.pageCount == 1)
        let size = page.bounds(for: .mediaBox).size
        #expect(near(size.width, paper.size.width * 72 / 25.4, 0.01) && near(size.height, paper.size.height * 72 / 25.4, 0.01))
        let dpmm = 10.0, plan = rows(page, dpmm, from: Paper.margin + Paper.head, to: paper.size.height - Paper.margin - Paper.foot).enumerated().filter { $1.first >= 0 }
        let w = Double(plan.map(\.element.last).max()! - plan.map(\.element.first).min()! + 1) / dpmm, h = Double(plan.last!.offset - plan[0].offset + 1) / dpmm
        #expect(near(w, 4400 / Double(scale), 0.15) && near(h, 3400 / Double(scale), 0.15), "\(w) × \(h)")
        // The check line: the longest dark row at the foot, 100 mm or 4 inches
        let foot = paper.size.height - Paper.margin - Paper.foot, longest = Double(rows(page, dpmm, from: foot + 1, to: foot + 11).map(\.run).max()!) / dpmm
        #expect(near(longest, paper.isInches ? 101.6 : 100, 0.35), "\(longest)")
        let words = page.string ?? ""
        #expect(words.contains("planning only") && words.contains("qualified people") && words.contains("1:\(scale)") && words.contains("exactly \(paper.isInches ? "4 inches" : "100 mm")"))
    }
    /// Every part of a large plan is on some page, at the right place: marks are found again on all pages.
    @Test func severalPagesLoseNothing() throws {
        let p = Template.house.make(.m), s = shapes(p)
        var o = PaperOptions(); o.scale = 25; o.floor = p.floors[0].id; o.roomList = false
        let b = Paper.box(p.floors[0], s[p.floors[0].id]!, o), l = Paper.layout(b, o), a = Paper.area(o.paper, lying: l.lying)
        #expect(l.across * l.down > 1)
        #expect(Double(l.across) * a.width - Double(l.across - 1) * Paper.lap >= b.width / 25 && Double(l.down) * a.height - Double(l.down - 1) * Paper.lap >= b.height / 25)
        let pdf = PDFDocument(data: try Paper.pdf(p, s, o))!
        #expect(pdf.pageCount == l.across * l.down)
        let all = (0..<pdf.pageCount).map { pdf.page(at: $0)!.string ?? "" }
        #expect(all.allSatisfy { $0.contains("part ") && $0.contains("planning only") })
        for n in ["Kitchen", "Living room", "WC", "Study", "10.72 m", "8.72 m"] { #expect(all.contains { $0.contains(n) }, "\(n) in \(all.map { $0.prefix(150) })") }
        o.scale = 20; o.floor = nil; o.paper = .a4
        var huge = p; huge.floors[0].walls.append(Wall(id: 9999, V(0, 0), V(300_000, 200_000)))
        #expect(throws: Trouble.self) { try Paper.pdf(huge, shapes(huge), o) }
    }
    @Test func tiles() {
        #expect(Paper.tiles(100, 100) == 1 && Paper.tiles(100.1, 100) == 2 && Paper.tiles(190, 100) == 2 && Paper.tiles(190.1, 100) == 3)
        var o = PaperOptions()
        let p = Template.flat.make(.m), s = shapes(p)
        o.scale = Paper.best(p, s, o)
        #expect(o.scale == 75 && Paper.count(p, s, o) == 1, "\(o.scale)")
    }
    @Test func roomList() throws {
        let p = Template.house.make(.m), s = shapes(p)
        let words = PDFDocument(data: try Paper.pdf(p, s, PaperOptions()))!.string!
        for x in ["26.95", "16.50", "Parents", "Landing", "All floors", "living space by the rules"] { #expect(words.contains(x) || words.contains(x.replacingOccurrences(of: ".", with: ",")), "\(x) in \(words.suffix(1500))") }
        #expect(Lists.rows(p, s, comma: false)[1] == ["Ground floor", "Kitchen", "16.50", "17.00"])
        var q = p; q.unit = .ft
        #expect(Lists.rows(q, s, comma: false)[1] == ["Ground floor", "Kitchen", "177.6", "55.77"])
        let csv = String(decoding: Lists.csv([["=1+1", "a;b", "x\"y"], ["-5", "ok", " @x"]], comma: true).dropFirst(3), as: UTF8.self)
        #expect(csv == "'=1+1;\"a;b\";\"x\"\"y\"\r\n'-5;ok;' @x\r\n")
    }
    @Test func pictureOfTheFloor() throws {
        let p = Template.flat.make(.m), s = shapes(p), i = try #require(Paper.picture(p, p.floors[0], s[p.floors[0].id]!, PaperOptions(), pixels: 1200))
        #expect(max(i.width, i.height) >= 1200 && max(i.width, i.height) < 1300)
        #expect(Paper.picture(Project(), Project().floors[0], FloorShape(Floor(id: 1, name: "")), PaperOptions()) != nil)
    }
    /// For looking at: NOVRIN_PICTURES=folder swift test --filter forTheEye
    @Test(.enabled(if: ProcessInfo.processInfo.environment["NOVRIN_PICTURES"] != nil)) func forTheEye() throws {
        let to = URL(filePath: ProcessInfo.processInfo.environment["NOVRIN_PICTURES"]!)
        func save(_ i: CGImage, _ n: String) { let d = CGImageDestinationCreateWithURL(to.appending(path: n + ".png") as CFURL, "public.png" as CFString, 1, nil)!; CGImageDestinationAddImage(d, i, nil); CGImageDestinationFinalize(d) }
        for t in Template.allCases where t != .empty { let p = t.make(.m); for (i, f) in p.floors.enumerated() { save(Paper.picture(p, f, FloorShape(f), PaperOptions(), pixels: 1800)!, "\(t.rawValue)\(i)") } }
        var p = Project()
        for (i, k) in Library.all.enumerated() { p.floors[0].things.append(Thing(id: 100 + i, kind: k.id, at: V(Double(i % 11) * 3300, Double(i / 11) * 4800), width: k.group == .electric ? k.width * 6 : nil, depth: k.group == .electric ? k.depth * 6 : nil)) }
        save(Paper.picture(p, p.floors[0], FloorShape(p.floors[0]), PaperOptions(), pixels: 2400)!, "library")
        let h = Template.house.make(.m)
        try Paper.pdf(h, shapes(h), PaperOptions()).write(to: to.appending(path: "house.pdf"))
    }
    @Test func smallThings() {
        // Every kind draws within its own size, and has something to draw
        for k in Library.all { for (w, d) in [(k.width, k.depth), (100.0, 3000.0), (10, 10)] {
            let s = Symbol.of(k.id, w, d), b = Geo.box(s.lines.flatMap(\.points))
            #expect(!s.lines.isEmpty && b.minX >= -w / 2 - 0.01 && b.maxX <= w / 2 + 0.01 && b.minY >= -d / 2 - 0.01 && b.maxY <= d / 2 + 0.01, "\(k.id) \(w) \(d) \(b)")
            #expect(b.width > 0.5 * w || k.group == .electric, "\(k.id)")
        } }
    }
}

@Suite struct DXFTests {
    struct Entity { let kind: String; var codes: [(Int, String)]; func all(_ c: Int) -> [Double] { codes.filter { $0.0 == c }.compactMap { Double($0.1) } }; func text(_ c: Int) -> String? { codes.first { $0.0 == c }?.1 } }
    static func read(_ d: Data) -> (header: [String], entities: [Entity]) {
        let l = String(decoding: d, as: UTF8.self).components(separatedBy: "\r\n")
        var pairs: [(Int, String)] = []
        for i in stride(from: 0, to: l.count - 1, by: 2) { pairs.append((Int(l[i])!, l[i + 1])) }
        let start = pairs.firstIndex { $0.1 == "ENTITIES" }!
        var all: [Entity] = []
        for p in pairs[(start + 1)...] { if p.0 == 0 { all.append(Entity(kind: p.1, codes: [])) } else { all[all.count - 1].codes.append(p) } }
        return (pairs[..<start].map(\.1), all)
    }
    @Test func aRoomInMillimetres() {
        var f = oneRoom()
        f.openings = [Opening(id: 50, wall: 10, kind: .door, at: 1000, width: 900)]
        f.notes = [Note(id: 51, at: V(500, 700), text: "Ä%%c\nb")]
        let s = FloorShape(f), (head, e) = Self.read(DXF.write(f, s, .m))
        #expect(head.contains("AC1009") && ["WALLS", "DOORS", "WINDOWS", "THINGS", "ELECTRIC", "ROOMS", "DIMENSIONS", "TEXTS"].allSatisfy(head.contains))
        // The wall is open where the door is: one outline that goes around, and y is turned
        var loops: [[V]] = [], now: [V] = []
        for x in e { if x.kind == "POLYLINE", x.text(8) == "WALLS" { now = [] } else if x.kind == "VERTEX", x.text(8) == "WALLS" { now.append(V(x.all(10)[0], -x.all(20)[0])) } else if x.kind == "SEQEND", x.text(8) == "WALLS" { loops.append(now) } }
        #expect(loops.count == 1 && near(abs(Geo.area(loops[0])), 4400 * 3400 - 12e6 - 900 * 200, 1))
        #expect(loops[0].contains { near($0.x, 550) && near($0.y, 100) })
        let arc = e.first { $0.kind == "ARC" }!
        // Hinge at 550, 100; from shut (to the right) to open (down): 270° to 360° when y goes up
        #expect(arc.all(10) == [550] && arc.all(20) == [-100] && arc.all(40) == [900] && arc.all(50) == [270] && arc.all(51) == [0])
        #expect(e.filter { $0.kind == "TEXT" && $0.text(8) == "TEXTS" }.map { $0.text(1)! } == ["\\U+00C4%%%%%%c", "b"])
        #expect(e.last!.kind == "EOF")
    }
    @Test(arguments: Template.allCases) func templates(_ t: Template) {
        let p = t.make(.m)
        for f in p.floors { let (_, e) = Self.read(DXF.write(f, FloorShape(f), .m)); #expect(e.last!.kind == "EOF" && !String(decoding: DXF.write(f, FloorShape(f), .m), as: UTF8.self).contains("nan")) }
    }
}

@Suite struct SpaceTests {
    /// The volume from the triangles, by the rule that needs closed bodies.
    private func volume(_ m: Mesh) -> Double {
        var v = 0.0
        for i in stride(from: 0, to: m.corners.count, by: 3) { let (a, b, c) = (m.corners[i], m.corners[i + 1], m.corners[i + 2]); let n = Double((b.y - a.y) * (c.z - a.z) - (b.z - a.z) * (c.y - a.y)) * Double(a.nx) + Double((b.z - a.z) * (c.x - a.x) - (b.x - a.x) * (c.z - a.z)) * Double(a.ny) + Double((b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)) * Double(a.nz); v += abs(n) / 2 * (Double(a.x * a.nx) + Double(a.y * a.ny) + Double(a.z * a.nz)) / 3 }
        return v
    }
    @Test func aWallWithHoles() {
        var f = floor([(0, 0, 4000, 0, 200)])
        f.openings = [Opening(id: 1, wall: 10, kind: .door, at: 1000, width: 900, height: 2000), Opening(id: 2, wall: 10, kind: .window, at: 3000, width: 1000, height: 1200, sill: 900)]
        let v = volume(Space.walls(f, FloorShape(f)))
        #expect(near(v / 1e9, (4.0 * 2.5 - 0.9 * 2 - 1.2) * 0.2, 0.001), "\(v / 1e9)")
    }
    @Test func roomsAndColumns() {
        var f = oneRoom()
        #expect(near(volume(Space.walls(f, FloorShape(f))) / 1e9, (4.4 * 3.4 - 12) * 2.5, 0.001))
        f.things = [Thing(id: 1, kind: "column", at: V(2000, 1500))]
        #expect(near(volume(Space.walls(f, FloorShape(f))) / 1e9, (4.4 * 3.4 - 12 + 0.09) * 2.5, 0.001))
    }
    @Test func things() {
        for k in Library.all where !k.isColumn {
            var f = Floor(id: 1, name: ""); f.things = [Thing(id: 1, kind: k.id, at: V(3000, 2000), angle: 90)]
            let m = Space.things(f, electric: true)
            #expect(!m.isEmpty && m.corners.allSatisfy { abs(Double($0.x) - 3000) <= k.depth / 2 + 1 && abs(Double($0.y) - 2000) <= k.width / 2 + 1 && Double($0.z) >= k.z - 1 }, "\(k.id)")
        }
        let p = Template.house.make(.m)
        for f in p.floors { #expect(!Space.leaves(f).isEmpty && Space.leaves(f).corners.allSatisfy { $0.x.isFinite && $0.z >= 0 }) }
    }
}
