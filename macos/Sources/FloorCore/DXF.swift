import Foundation

/// The floor as a DXF drawing in millimetres: text format R12 (AC1009), which nearly every drawing program reads.
public enum DXF {
    static let colours: [Layer: Int] = [.walls: 7, .doors: 30, .windows: 5, .things: 8, .electric: 1, .rooms: 3, .dimensions: 2, .texts: 7]
    /// Letter height of names and dimensions, in millimetres of the building.
    static let letter = 120.0

    public static func marks(_ f: Floor, _ shape: FloorShape, _ unit: LengthUnit) -> [Mark] {
        var all = f.cutBorders(shape).map { Mark(layer: .walls, shape: .line($0, closed: true)) }
        for o in f.openings { all += f.marks(o) }
        // A column is part of the walls
        for t in f.things where !t.isColumn { all += f.marks(t) }
        for a in shape.rooms {
            guard let r = f.room(of: a) else { continue }
            for (i, s) in [r.name, Lengths.area(a.area, unit)].enumerated() where !s.isEmpty { all.append(Mark(layer: .rooms, shape: .text(s, at: r.at + V(0, Double(i) * letter * 1.8), height: letter, angle: 0, side: .centre))) }
        }
        for d in f.dimensions { all += f.marks(d, shape, unit, letter: letter) }
        for n in f.notes { all += f.marks(n) }
        return all
    }

    public static func write(_ f: Floor, _ shape: FloorShape, _ unit: LengthUnit) -> Data {
        var out = ""
        func put(_ c: Int, _ s: String) { out += "\(c)\r\n\(s)\r\n" }
        func put(_ c: Int, _ d: Double) { let r = (d * 1e6).rounded() / 1e6; put(c, r == 0 ? "0.0" : "\(r)") }
        /// In a DXF y goes up.
        func put(_ c: Int, _ p: V) { put(c, p.x); put(c + 10, -p.y); put(c + 20, 0.0) }
        let marks = marks(f, shape, unit)
        var box = Geo.box(marks.flatMap { m -> [V] in switch m.shape { case .line(let p, _): p; case .arc(let o, let r, _, _): [o - V(r, r), o + V(r, r)]; case .text(_, let at, _, _, _): [at] } })
        if box.isNull { box = CGRect(x: 0, y: 0, width: 1000, height: 1000) }
        put(999, "Novrin Floor Plan. Units: millimetres. For planning only, check all measures on site.")
        put(0, "SECTION"); put(2, "HEADER")
        put(9, "$ACADVER"); put(1, "AC1009")
        put(9, "$INSUNITS"); put(70, "4")
        put(9, "$EXTMIN"); put(10, V(box.minX, box.maxY))
        put(9, "$EXTMAX"); put(10, V(box.maxX, box.minY))
        put(0, "ENDSEC")
        put(0, "SECTION"); put(2, "TABLES")
        put(0, "TABLE"); put(2, "LTYPE"); put(70, "2")
        put(0, "LTYPE"); put(2, "CONTINUOUS"); put(70, "0"); put(3, "Solid line"); put(72, "65"); put(73, "0"); put(40, 0.0)
        put(0, "LTYPE"); put(2, "DASHED"); put(70, "0"); put(3, "__ __ __"); put(72, "65"); put(73, "2"); put(40, 150.0); put(49, 100.0); put(49, -50.0)
        put(0, "ENDTAB")
        put(0, "TABLE"); put(2, "LAYER"); put(70, "\(Layer.allCases.count + 1)")
        for (n, c) in [("0", 7)] + Layer.allCases.map({ ($0.rawValue.uppercased(), colours[$0]!) }) { put(0, "LAYER"); put(2, n); put(70, "0"); put(62, "\(c)"); put(6, "CONTINUOUS") }
        put(0, "ENDTAB")
        put(0, "TABLE"); put(2, "STYLE"); put(70, "1")
        put(0, "STYLE"); put(2, "STANDARD"); put(70, "0"); put(40, 0.0); put(41, 1.0); put(50, 0.0); put(71, "0"); put(42, letter); put(3, "arial.ttf"); put(4, "")
        put(0, "ENDTAB"); put(0, "ENDSEC")
        put(0, "SECTION"); put(2, "ENTITIES")
        for m in marks {
            func start(_ kind: String) { put(0, kind); put(8, m.layer.rawValue.uppercased()); if m.isDashed { put(6, "DASHED") } }
            switch m.shape {
            case .line(let p, let closed):
                if p.count == 2, !closed { start("LINE"); put(10, p[0]); put(11, p[1]); continue }
                start("POLYLINE"); put(66, "1"); put(10, V.zero); put(70, closed ? "1" : "0")
                for q in p { put(0, "VERTEX"); put(8, m.layer.rawValue.uppercased()); put(10, q) }
                put(0, "SEQEND"); put(8, m.layer.rawValue.uppercased())
            case .arc(let o, let r, let from, let sweep):
                // Clockwise as seen here is backwards there
                start("ARC"); put(10, o); put(40, r); put(50, Angle.whole(-(from + sweep))); put(51, Angle.whole(-from))
            case .text(let s, let at, let h, let angle, let side):
                let begin = at - V.direction(angle) * (side == .left ? 0 : Letters.width(s, h / Letters.cap) * (side == .centre ? 0.5 : 1))
                start("TEXT"); put(10, begin); put(40, h); put(1, safe(s)); put(50, Angle.whole(-angle)); put(7, "STANDARD")
                if side != .left { put(72, side == .centre ? "1" : "2"); put(11, at) }
            }
        }
        put(0, "ENDSEC"); put(0, "EOF")
        return Data(out.utf8)
    }
    /// Only plain ASCII gets into the file, and nothing that a program takes for a sign of its own.
    static func safe(_ s: String) -> String {
        var o = ""
        for u in s.replacingOccurrences(of: "%%", with: "%%%%%%").utf16 {
            switch u {
            case 94: o += "^ "
            case 0..<32, 127: o += " "
            case 32...126: o.unicodeScalars.append(Unicode.Scalar(UInt8(u)))
            default: o += "\\U+" + String(format: "%04X", Int(u))
            }
        }
        return o
    }
}
