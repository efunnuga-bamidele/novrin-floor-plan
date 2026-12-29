import CoreGraphics
import CoreText
import Foundation

public enum PaperSize: String, CaseIterable, Sendable {
    case a4, a3, letter, tabloid
    /// Millimetres, upright
    public var size: CGSize { switch self { case .a4: CGSize(width: 210, height: 297); case .a3: CGSize(width: 297, height: 420); case .letter: CGSize(width: 215.9, height: 279.4); case .tabloid: CGSize(width: 279.4, height: 431.8) } }
    public var title: String { switch self { case .a4: "A4"; case .a3: "A3"; case .letter: "US Letter"; case .tabloid: "US Tabloid" } }
    var isInches: Bool { self == .letter || self == .tabloid }
}
public struct PaperOptions: Sendable, Equatable {
    public enum Turn: String, CaseIterable, Sendable { case auto, upright, lying; public var title: String { switch self { case .auto: "As it fits"; case .upright: "Upright"; case .lying: "Sideways" } } }
    public var paper = PaperSize.a4, turn = Turn.auto
    /// 50 means 1:50
    public var scale = 50
    /// Nil: all floors
    public var floor: Int?
    public var things = true, electric = true, dimensions = true, colours = true, underlay = false, roomList = true
    public init() {}
}

/// Pages in millimetres, y downwards. PDF, preview and printing are the same data.
public enum Paper {
    public static let scales = [20, 25, 48, 50, 75, 96, 100, 125, 150, 200, 250, 500]
    public static func title(_ scale: Int) -> String { scale == 48 ? "1:48 (¼″ to a foot)" : scale == 96 ? "1:96 (⅛″ to a foot)" : "1:\(scale)" }
    static let margin = 12.0, foot = 38.0, head = 9.0, lap = 10.0, ink = Look.paper.ink, faint = Look.paper.faint, mostPages = 60
    struct Page { let title, floor, scale: String; let lying: Bool; let draw: (CGContext, CGRect) -> Void }

    /// The area of a page for its content.
    static func area(_ paper: PaperSize, lying: Bool) -> CGSize {
        let s = lying ? CGSize(width: paper.size.height, height: paper.size.width) : paper.size
        return CGSize(width: s.width - 2 * margin, height: s.height - 2 * margin - foot - head)
    }
    /// How many pages side by side for a length on paper. They overlap.
    static func tiles(_ l: Double, _ page: Double) -> Int { l <= page ? 1 : 1 + Int(((l - page) / (page - lap) - 1e-9).rounded(.up)) }
    static func layout(_ box: CGRect, _ o: PaperOptions) -> (lying: Bool, across: Int, down: Int) {
        func way(_ lying: Bool) -> (lying: Bool, across: Int, down: Int) { let a = area(o.paper, lying: lying); return (lying, tiles(box.width / Double(o.scale), a.width), tiles(box.height / Double(o.scale), a.height)) }
        switch o.turn {
        case .upright: return way(false)
        case .lying: return way(true)
        case .auto: let u = way(false), l = way(true); return u.across * u.down < l.across * l.down || u.across * u.down == l.across * l.down && box.height >= box.width ? u : l
        }
    }
    /// The space around the plan, with room for the lines of dimensions and their text.
    static func box(_ f: Floor, _ s: FloorShape, _ o: PaperOptions) -> CGRect {
        var g = f
        if !o.things { g.things.removeAll { !$0.isElectric && !$0.isColumn } }
        if !o.electric { g.things.removeAll(where: \.isElectric) }
        if !o.dimensions { g.dimensions = [] }
        var b = g.box(s)
        if o.underlay, let u = f.underlay, !u.isHidden { b = b.union(Geo.box([V(0, 0), V(Double(u.pixelsWide), 0), V(Double(u.pixelsWide), Double(u.pixelsHigh)), V(0, Double(u.pixelsHigh))].map(u.toPlan))) }
        // Texts of dimensions grow with the scale
        for d in g.dimensions { for m in g.marks(d, s, .mm, letter: letter(o.scale)) { switch m.shape { case .line(let p, _): b = b.union(Geo.box(p)); case .text(let t, let at, let h, let a, _): let w = V.direction(a) * (Letters.width(t + "000", h / Letters.cap) / 2), up = V.direction(a).right * -h; b = b.union(Geo.box([at - w, at + w, at - w + up, at + w + up])); default: break } } }
        guard !b.isNull else { return CGRect(x: 0, y: 0, width: 1000, height: 1000) }
        return b.insetBy(dx: -Double(o.scale), dy: -Double(o.scale))
    }
    static func letter(_ scale: Int) -> Double { 2 * Double(scale) }

    static func floors(_ p: Project, _ o: PaperOptions) -> [Floor] { p.floors.filter { o.floor == nil || $0.id == o.floor } }
    /// The largest usual scale at which every floor fits on one page.
    public static func best(_ p: Project, _ shapes: [Int: FloorShape], _ o: PaperOptions) -> Int {
        let usual = o.paper.isInches && p.unit == .ft ? [48, 96, 200, 500] : [20, 25, 50, 75, 100, 150, 200, 250, 500]
        return usual.first { s in var q = o; q.scale = s; return floors(p, o).allSatisfy { f in let l = layout(box(f, shapes[f.id] ?? FloorShape(f), q), q); return l.across * l.down == 1 } } ?? 500
    }
    public static func count(_ p: Project, _ shapes: [Int: FloorShape], _ o: PaperOptions) -> Int { floors(p, o).reduce(0) { n, f in let l = layout(box(f, shapes[f.id] ?? FloorShape(f), o), o); return n + l.across * l.down } }

    public static func pdf(_ p: Project, _ shapes: [Int: FloorShape], _ o: PaperOptions) throws(Trouble) -> Data {
        let n = count(p, shapes, o)
        guard n <= mostPages else { throw Trouble(.disk, "At \(title(o.scale)) the plan would need \(n) pages. Please choose a smaller scale, such as \(title(best(p, shapes, o))).") }
        let pages = floors(p, o).flatMap { plan(p, $0, shapes[$0.id] ?? FloorShape($0), o) } + (o.roomList ? rooms(p, shapes, o) : [])
        let data = NSMutableData(), k = 72 / 25.4
        let info = [kCGPDFContextTitle: p.titleBlock.title.isEmpty ? "Floor plan" : p.titleBlock.title, kCGPDFContextCreator: "Novrin Floor Plan"] as CFDictionary
        guard let c = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: nil, info) else { throw Trouble(.disk, "The PDF could not be made.") }
        for (n, page) in pages.enumerated() {
            let s = page.lying ? CGSize(width: o.paper.size.height, height: o.paper.size.width) : o.paper.size
            var box = CGRect(x: 0, y: 0, width: s.width * k, height: s.height * k)
            c.beginPage(mediaBox: &box)
            c.translateBy(x: 0, y: box.height)
            c.scaleBy(x: k, y: -k)
            Letters.draw(page.title, in: c, box: CGRect(x: margin, y: margin - 1, width: s.width - 2 * margin, height: 6.5), largest: 5, smallest: 2.5, side: .left, bold: true, colour: ink)
            c.saveGState()
            page.draw(c, CGRect(x: margin, y: margin + head, width: s.width - 2 * margin, height: s.height - 2 * margin - foot - head))
            c.restoreGState()
            footer(p, page, c, CGRect(x: margin, y: s.height - margin - foot + 2, width: s.width - 2 * margin, height: foot - 2), "Page \(n + 1) of \(pages.count)", o)
            c.endPage()
        }
        c.closePDF()
        return data as Data
    }

    private static func footer(_ p: Project, _ page: Page, _ c: CGContext, _ r: CGRect, _ number: String, _ o: PaperOptions) {
        check(c, CGRect(x: r.minX, y: r.minY, width: r.width, height: 9), inches: o.paper.isInches)
        Letters.draw(Project.caution, in: c, box: CGRect(x: r.minX, y: r.minY + 9.5, width: r.width, height: 8), largest: 2.9, smallest: 1.9, side: .left, bold: true, colour: ink)
        let block = CGRect(x: r.minX, y: r.minY + 18.5, width: r.width, height: 14)
        c.setStrokeColor(ink); c.setLineWidth(0.25)
        c.stroke(block)
        let t = p.titleBlock, shares: [(String, String, Double)] = [("Title", t.title, 0.24), ("Floor", page.floor, 0.14), ("Scale", page.scale, 0.1), ("Place", t.place, 0.17), ("Drawn by", t.drawnBy, 0.12), ("Date", t.date, 0.1), ("Number", t.number, 0.07), ("Rev.", t.revision, 0.06)]
        var x = block.minX
        for (name, value, share) in shares {
            let w = block.width * share
            if x > block.minX { c.move(to: CGPoint(x: x, y: block.minY)); c.addLine(to: CGPoint(x: x, y: block.maxY)); c.strokePath() }
            Letters.draw(name, in: c, at: CGPoint(x: x + 1, y: block.minY + 2.8), size: 2, colour: faint)
            Letters.draw(value, in: c, box: CGRect(x: x + 1, y: block.minY + 3.4, width: w - 2, height: 10), largest: 3.6, smallest: 1.7, side: .left, colour: ink)
            x += w
        }
        Letters.draw(number + "  ·  Novrin Floor Plan", in: c, at: CGPoint(x: r.maxX, y: r.maxY + 0.3), size: 2.4, side: .right, colour: faint)
    }
    /// A line of exactly 100 mm, or 4 inches, to measure on the paper.
    static func check(_ c: CGContext, _ r: CGRect, inches: Bool) {
        let l = inches ? 101.6 : 100.0, n = inches ? 32 : 20, y = r.minY + 7
        c.setStrokeColor(ink); c.setLineWidth(0.2)
        for i in 0...n { let x = r.minX + l * Double(i) / Double(n), big = i % (inches ? 8 : 2) == 0; c.move(to: CGPoint(x: x, y: y)); c.addLine(to: CGPoint(x: x, y: y - (big ? 3 : 1.6))) }
        c.move(to: CGPoint(x: r.minX, y: y)); c.addLine(to: CGPoint(x: r.minX + l, y: y)); c.strokePath()
        Letters.draw("Measure on the paper: this line is exactly \(inches ? "4 inches" : "100 mm"). If not, print again at 100 %, without “fit to page”.", in: c, box: CGRect(x: r.minX + l + 4, y: r.minY, width: r.width - l - 4, height: 9), largest: 2.5, smallest: 1.8, side: .left, colour: ink)
    }

    // MARK: Plans

    static func plan(_ p: Project, _ f: Floor, _ s: FloorShape, _ o: PaperOptions) -> [Page] {
        let b = box(f, s, o), l = layout(b, o), a = area(o.paper, lying: l.lying), k = Double(o.scale), n = l.across * l.down
        var g = f
        if !o.colours { for i in g.rooms.indices { g.rooms[i].colour = "" }; for i in g.things.indices { g.things[i].colour = "" } }
        var q = Painter.Options(line: 0.15 * k, letter: letter(o.scale), unit: p.unit)
        q.things = o.things; q.electric = o.electric; q.dimensions = o.dimensions; q.underlay = o.underlay
        let painter = Painter(.paper, q), picture = o.underlay ? f.underlay.flatMap(Pictures.open) : nil
        var title = f.name.isEmpty ? "Plan" : f.name
        if s.hasFailed { title += " (rooms not found, areas are missing)" }
        return (0..<n).map { i in
            let col = i % l.across, row = i / l.across
            let part = n > 1 ? ", part \(i + 1) of \(n) (row \(row + 1) of \(l.down), column \(col + 1) of \(l.across))" : ""
            return Page(title: title + ", " + self.title(o.scale) + part, floor: f.name, scale: "1:\(o.scale)", lying: l.lying) { c, r in
                // The whole plan in the middle of all pages together
                let all = CGSize(width: Double(l.across) * a.width - Double(l.across - 1) * lap, height: Double(l.down) * a.height - Double(l.down - 1) * lap)
                let x = r.minX + (all.width - b.width / k) / 2 - Double(col) * (a.width - lap), y = r.minY + (n > 1 ? (all.height - b.height / k) / 2 : min(4, (all.height - b.height / k) / 2)) - Double(row) * (a.height - lap)
                c.saveGState()
                c.clip(to: r)
                c.translateBy(x: x - b.minX / k, y: y - b.minY / k)
                c.scaleBy(x: 1 / k, y: 1 / k)
                painter.draw(g, s, in: c, picture: picture)
                c.restoreGState()
                guard n > 1 else { return }
                // Where the next page begins
                c.setStrokeColor(faint); c.setLineWidth(0.1); c.setLineDash(phase: 0, lengths: [1.5, 1.5])
                if col > 0 { c.move(to: CGPoint(x: r.minX + lap, y: r.minY)); c.addLine(to: CGPoint(x: r.minX + lap, y: r.maxY)) }
                if col < l.across - 1 { c.move(to: CGPoint(x: r.maxX - lap, y: r.minY)); c.addLine(to: CGPoint(x: r.maxX - lap, y: r.maxY)) }
                if row > 0 { c.move(to: CGPoint(x: r.minX, y: r.minY + lap)); c.addLine(to: CGPoint(x: r.maxX, y: r.minY + lap)) }
                if row < l.down - 1 { c.move(to: CGPoint(x: r.minX, y: r.maxY - lap)); c.addLine(to: CGPoint(x: r.maxX, y: r.maxY - lap)) }
                c.strokePath()
                c.setLineDash(phase: 0, lengths: [])
                c.stroke(r)
            }
        }
    }

    // MARK: Rooms

    static func rooms(_ p: Project, _ shapes: [Int: FloorShape], _ o: PaperOptions) -> [Page] {
        var q = p
        q.floors = floors(p, o)
        let name = q.floors.count == 1 ? q.floors[0].name : "All"
        return table("Rooms", Lists.rows(q, shapes), [0.28, 0.4, 0.16, 0.16], o.paper, name) + table("Floor areas together", Lists.sums(q, shapes) + [["Measured between the faces of the walls. Free columns and walls standing in a room are taken off; furniture, stairs and slopes are not. This is not the living space by the rules of any country.", "", ""]], [0.6, 0.12, 0.28], o.paper, name)
    }
    /// Rows go on over as many pages as they need, and long cells wrap.
    private static func table(_ title: String, _ rows: [[String]], _ shares: [Double], _ paper: PaperSize, _ floor: String) -> [Page] {
        let a = area(paper, lying: false), widths = shares.map { $0 * a.width }, size = 3.2, step = size * 1.25, pad = 1.2
        func lines(_ row: [String], bold: Bool) -> [[String]] { zip(row, widths).map { Letters.wrap($0, width: $1 - 2 * pad, size: size, bold: bold).lines } }
        func height(_ c: [[String]]) -> Double { Double(max(1, c.map(\.count).max() ?? 1)) * step + 2 * pad }
        let top = lines(rows[0], bold: true)
        var pages: [[[[String]]]] = [[]], room = a.height - height(top)
        for row in rows.dropFirst() { let c = lines(row, bold: false), h = height(c); if h > room, !pages[pages.count - 1].isEmpty { pages.append([]); room = a.height - height(top) }; pages[pages.count - 1].append(c); room -= h }
        return pages.enumerated().map { i, cells in
            Page(title: title + (pages.count > 1 ? " (\(i + 1) of \(pages.count))" : ""), floor: floor, scale: "none", lying: false) { c, r in
                var y = r.minY
                for (n, row) in ([top] + cells).enumerated() {
                    let h = height(row)
                    var x = r.minX
                    if n == 0 { c.setFillColor(Look.paper.grid); c.fill(CGRect(x: r.minX, y: y, width: r.width, height: h)) }
                    c.setStrokeColor(ink); c.setLineWidth(0.15)
                    for (cell, w) in zip(row, widths) {
                        for (n2, l) in cell.enumerated() { Letters.draw(l, in: c, at: CGPoint(x: x + pad, y: y + pad + (Double(n2) + 0.8) * step), size: size, bold: n == 0, colour: ink) }
                        c.stroke(CGRect(x: x, y: y, width: w, height: h))
                        x += w
                    }
                    y += h
                }
                if rows.count == 1 { Letters.draw("There are no rooms yet.", in: c, at: CGPoint(x: r.minX, y: y + 6), size: 3.2, colour: faint) }
            }
        }
    }

    // MARK: Picture

    /// The floor on white, its longer side about `pixels` long.
    public static func picture(_ p: Project, _ f: Floor, _ s: FloorShape, _ o: PaperOptions, pixels: Double = 3000) -> CGImage? {
        var q = o
        let small = CGRect(x: 0, y: 0, width: 1000, height: 1000)
        q.scale = 50
        var b = box(f, s, q)
        if b.isNull { b = small }
        let long = max(b.width, b.height)
        // Letters about 1.3 % of the picture
        let letter = min(250, max(60, long * 0.009)), foot = long * 0.03
        let k = pixels / long, w = Int((b.width * k).rounded(.up)), h = Int(((b.height + foot) * k).rounded(.up))
        guard w > 0, h > 0, let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.setFillColor(Look.paper.ground); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        c.translateBy(x: 0, y: Double(h)); c.scaleBy(x: k, y: -k); c.translateBy(x: -b.minX, y: -b.minY)
        var x = Painter.Options(line: long / 2200, letter: letter, unit: p.unit)
        x.things = o.things; x.electric = o.electric; x.dimensions = o.dimensions; x.underlay = o.underlay
        var g = f
        if !o.colours { for i in g.rooms.indices { g.rooms[i].colour = "" }; for i in g.things.indices { g.things[i].colour = "" } }
        Painter(.paper, x).draw(g, s, in: c, picture: o.underlay ? f.underlay.flatMap(Pictures.open) : nil)
        Letters.draw(Project.caution, in: c, box: CGRect(x: b.minX, y: b.maxY, width: b.width, height: foot * 0.9), largest: foot * 0.4, smallest: foot * 0.18, colour: ink)
        return c.makeImage()
    }
}
