import Foundation
import ImageIO

/// What went wrong, in words for the user.
public struct Trouble: Error, Equatable, LocalizedError, Sendable {
    public enum Kind: Equatable, Sendable { case damaged, newer, notOurs, changedOutside, gone, disk, slow }
    public let kind: Kind
    public let text: String
    public init(_ kind: Kind, _ text: String) { self.kind = kind; self.text = text }
    public var errorDescription: String? { text }
}

/// The documented JSON of a plan, see docs/design.md.
public enum FileFormat {
    public static let word = "novrin-floor-plan", version = 1, ending = "nfloor"
    static let largest = 64 << 20

    // MARK: Writing

    /// One object on one line. What has its usual value is left out.
    private struct Line {
        var fields: [String] = []
        mutating func put(_ key: String, _ s: String) { if !s.isEmpty { fields.append("\"\(key)\": \(JSON.quote(s))") } }
        mutating func put(_ key: String, _ n: Double?) { if let n { fields.append("\"\(key)\": \(number(n))") } }
        mutating func put(_ key: String, _ n: Int) { fields.append("\"\(key)\": \(n)") }
        mutating func put(_ key: String, _ p: V) { fields.append("\"\(key)\": [\(number(p.x)), \(number(p.y))]") }
        mutating func flag(_ key: String, _ b: Bool) { if b { fields.append("\"\(key)\": true") } }
        mutating func raw(_ key: String, _ s: String) { fields.append("\"\(key)\": \(s)") }
        var text: String { "{" + fields.joined(separator: ", ") + "}" }
    }
    /// The shortest number that reads back as exactly the same one.
    static func number(_ d: Double) -> String { d == d.rounded() && abs(d) < 1e15 ? String(Int(d)) : "\(d)" }

    public static func write(_ p: Project) -> Data {
        var title = Line()
        for f in TitleBlock.fields { title.put(f.key, p.titleBlock[keyPath: f.path]) }
        let floors = p.floors.map(floor).joined(separator: ",\n    ")
        return Data("{\n  \"format\": \"\(word)\",\n  \"version\": \(version),\n  \"unit\": \"\(p.unit.rawValue)\",\n  \"titleBlock\": \(title.text),\n  \"floors\": [\n    \(floors)\n  ]\n}\n".utf8)
    }
    private static func floor(_ f: Floor) -> String {
        func list(_ all: [String]) -> String { all.isEmpty ? "[]" : "[\n        " + all.joined(separator: ",\n        ") + "\n      ]" }
        var parts = ["\"id\": \(f.id), \"name\": \(JSON.quote(f.name)), \"height\": \(number(f.height))"]
        parts.append("\"walls\": " + list(f.walls.map { w in var l = Line(); l.put("id", w.id); l.put("a", w.a); l.put("b", w.b); l.put("thickness", w.thickness); l.put("height", w.height); return l.text }))
        parts.append("\"openings\": " + list(f.openings.map { o in
            var l = Line()
            l.put("id", o.id); l.put("wall", o.wall); l.put("kind", o.kind.rawValue); l.put("at", o.at); l.put("width", o.width); l.put("height", o.height)
            if o.sill != 0 { l.put("sill", o.sill) }
            l.put("hinge", o.hinge == .a ? "start" : "end"); l.put("side", o.side)
            return l.text
        }))
        parts.append("\"things\": " + list(f.things.map { t in
            var l = Line()
            l.put("id", t.id); l.put("kind", t.kind); l.put("x", t.at.x); l.put("y", t.at.y)
            if t.angle != 0 { l.put("angle", t.angle) }
            l.put("width", t.width); l.put("depth", t.depth); l.put("height", t.height)
            if t.z != 0 { l.put("z", t.z) }
            l.flag("mirrored", t.isMirrored); l.put("name", t.name); l.put("colour", t.colour)
            return l.text
        }))
        parts.append("\"rooms\": " + list(f.rooms.map { r in var l = Line(); l.put("id", r.id); l.put("name", r.name); l.put("at", r.at); l.put("colour", r.colour); if r.pattern != .plain { l.put("pattern", r.pattern.rawValue) }; l.flag("asleep", r.isAsleep); return l.text }))
        parts.append("\"texts\": " + list(f.notes.map { n in var l = Line(); l.put("id", n.id); l.put("at", n.at); l.put("text", n.text); l.put("size", n.size); if n.angle != 0 { l.put("angle", n.angle) }; return l.text }))
        parts.append("\"dimensions\": " + list(f.dimensions.map { d in
            var l = Line()
            l.put("id", d.id); l.raw("from", anchor(d.from)); l.raw("to", anchor(d.to)); l.put("place", d.place)
            if d.direction != .straight { l.put("direction", d.direction.rawValue) }
            return l.text
        }))
        if let u = f.underlay {
            var l = Line()
            l.raw("pixels", "[\(u.pixelsWide), \(u.pixelsHigh)]"); l.put("x", u.at.x); l.put("y", u.at.y); l.put("scale", u.scale); if u.angle != 0 { l.put("angle", u.angle) }; l.put("opacity", u.opacity); l.flag("hidden", u.isHidden)
            l.raw("image", "\"" + u.image.base64EncodedString() + "\"")
            parts.append("\"underlay\": " + l.text)
        }
        return "{\n      " + parts.joined(separator: ",\n      ") + "\n    }"
    }
    private static func anchor(_ a: Anchor) -> String {
        var l = Line()
        switch a {
        case .free(let p): l.put("at", p)
        case .wall(let i, let e, let s): l.put("wall", i); l.put("end", e.rawValue); l.put("side", s)
        case .opening(let i, let e, let s): l.put("opening", i); l.put("end", e.rawValue); l.put("side", s)
        case .thing(let i, let c): l.put("thing", i); l.put("corner", c)
        }
        return l.text
    }

    // MARK: Reading

    /// An object whose fields must all be known.
    private struct Object {
        let fields: [String: JSON], what: String
        init(_ j: JSON?, _ what: String, _ known: [String]) throws(Trouble) {
            guard case .object(let f)? = j else { throw Trouble(.damaged, "The file is damaged: \(what) is missing or not readable.") }
            if let odd = f.keys.first(where: { !known.contains($0) }) { throw Trouble(.damaged, "The file is damaged: \(what) has an unknown entry “\(odd.prefix(40))”.") }
            fields = f
            self.what = what
        }
        func bad(_ key: String) -> Trouble { Trouble(.damaged, "The file is damaged: “\(key)” of \(what) is missing or wrong.") }
        func text(_ key: String, _ most: Int = Limits.name) throws(Trouble) -> String {
            guard let j = fields[key] else { return "" }
            guard case .text(let s) = j, s.count <= most else { throw bad(key) }
            return s
        }
        func number(_ key: String, _ usual: Double? = nil) throws(Trouble) -> Double {
            guard let j = fields[key] else { if let usual { return usual }; throw bad(key) }
            guard case .number(let d) = j, d.isFinite else { throw bad(key) }
            return d
        }
        /// On the grid of 0.001.
        func size(_ key: String, _ usual: Double? = nil) throws(Trouble) -> Double { let d = try number(key, usual); guard abs(d) < 1e9 else { throw bad(key) }; return Grid.round(d) }
        func whole(_ key: String, _ usual: Int? = nil) throws(Trouble) -> Int {
            guard fields[key] != nil else { if let usual { return usual }; throw bad(key) }
            let d = try number(key)
            guard d == d.rounded(), abs(d) < 1e15 else { throw bad(key) }
            return Int(d)
        }
        func point(_ key: String) throws(Trouble) -> V {
            guard case .list(let l)? = fields[key], l.count == 2, case .number(let x) = l[0], case .number(let y) = l[1], abs(x) < 1e9, abs(y) < 1e9 else { throw bad(key) }
            return V(x, y).onGrid
        }
        func flag(_ key: String) throws(Trouble) -> Bool { switch fields[key] { case nil: false; case .bool(let b)?: b; default: throw bad(key) } }
        func word<W: RawRepresentable>(_ key: String, _ usual: W? = nil) throws(Trouble) -> W where W.RawValue == String {
            guard let j = fields[key] else { if let usual { return usual }; throw bad(key) }
            guard case .text(let s) = j, let w = W(rawValue: s) else { throw bad(key) }
            return w
        }
        func list(_ key: String, _ most: Int) throws(Trouble) -> [JSON] {
            guard let j = fields[key] else { return [] }
            guard case .list(let l) = j else { throw bad(key) }
            guard l.count <= most else { throw Trouble(.damaged, "The file has too many entries in “\(key)” (\(l.count)).") }
            return l
        }
    }
    private enum Hinge: String { case start, end }

    public static func read(_ data: Data) throws(Trouble) -> Project {
        guard data.count <= largest else { throw Trouble(.damaged, "The file is too big for a plan.") }
        let j: JSON
        do { j = try JSON.read(data) } catch { throw Trouble(.damaged, "The file is damaged or not a plan: it is not readable JSON.") }
        guard case .object(let top) = j, case .text(word)? = top["format"] else { throw Trouble(.notOurs, "This is not a file of Novrin Floor Plan.") }
        guard case .number(let v)? = top["version"], v >= 1, v == v.rounded() else { throw Trouble(.damaged, "The file is damaged: its version is missing.") }
        guard v == Double(version) else { throw Trouble(.newer, "This plan was made with a newer version of Novrin Floor Plan. Please update the app. The file was not changed.") }
        let o = try Object(j, "the plan", ["format", "version", "unit", "titleBlock", "floors"])
        var p = Project(floors: [])
        p.unit = try o.word("unit", .m)
        if o.fields["titleBlock"] != nil {
            let t = try Object(o.fields["titleBlock"], "the title block", TitleBlock.fields.map(\.key))
            for f in TitleBlock.fields { p.titleBlock[keyPath: f.path] = try t.text(f.key) }
        }
        for (n, x) in try o.list("floors", Limits.floors).enumerated() { p.floors.append(try floor(x, "floor \(n + 1)")) }
        if let why = p.problem { throw Trouble(.damaged, "The file is damaged. \(why)") }
        return p
    }
    private static func floor(_ j: JSON, _ what: String) throws(Trouble) -> Floor {
        let o = try Object(j, what, ["id", "name", "height", "walls", "openings", "things", "rooms", "texts", "dimensions", "underlay"])
        var f = Floor(id: try o.whole("id"), name: try o.text("name"))
        f.height = try o.size("height", 2500)
        for (n, x) in try o.list("walls", Limits.walls).enumerated() {
            let l = try Object(x, "wall \(n + 1) of \(what)", ["id", "a", "b", "thickness", "height"])
            f.walls.append(Wall(id: try l.whole("id"), try l.point("a"), try l.point("b"), thickness: try l.size("thickness"), height: l.fields["height"] == nil ? nil : try l.size("height")))
        }
        for (n, x) in try o.list("openings", Limits.openings).enumerated() {
            let l = try Object(x, "door or window \(n + 1) of \(what)", ["id", "wall", "kind", "at", "width", "height", "sill", "hinge", "side"]), h: Hinge = try l.word("hinge", .start)
            f.openings.append(Opening(id: try l.whole("id"), wall: try l.whole("wall"), kind: try l.word("kind"), at: try l.size("at"), width: try l.size("width"), height: try l.size("height"), sill: try l.size("sill", 0), hinge: h == .start ? .a : .b, side: try l.whole("side", 1)))
        }
        for (n, x) in try o.list("things", Limits.things).enumerated() {
            let l = try Object(x, "thing \(n + 1) of \(what)", ["id", "kind", "x", "y", "angle", "width", "depth", "height", "z", "mirrored", "name", "colour"])
            var t = Thing(id: try l.whole("id"), kind: try l.text("kind"), at: V(try l.size("x"), try l.size("y")), angle: try l.size("angle", 0), width: try l.size("width"), depth: try l.size("depth"), height: try l.size("height"), z: try l.size("z", 0))
            t.isMirrored = try l.flag("mirrored"); t.name = try l.text("name"); t.colour = try l.text("colour")
            f.things.append(t)
        }
        for (n, x) in try o.list("rooms", Limits.small).enumerated() {
            let l = try Object(x, "room \(n + 1) of \(what)", ["id", "name", "at", "colour", "pattern", "asleep"])
            f.rooms.append(Room(id: try l.whole("id"), name: try l.text("name"), at: try l.point("at"), colour: try l.text("colour"), pattern: try l.word("pattern", .plain), isAsleep: try l.flag("asleep")))
        }
        for (n, x) in try o.list("texts", Limits.small).enumerated() {
            let l = try Object(x, "text \(n + 1) of \(what)", ["id", "at", "text", "size", "angle"])
            f.notes.append(Note(id: try l.whole("id"), at: try l.point("at"), text: try l.text("text", Limits.text), size: try l.size("size", 150), angle: try l.size("angle", 0)))
        }
        for (n, x) in try o.list("dimensions", Limits.small).enumerated() {
            let l = try Object(x, "dimension \(n + 1) of \(what)", ["id", "from", "to", "place", "direction"])
            f.dimensions.append(Dimension(id: try l.whole("id"), from: try anchor(l.fields["from"], l.what), to: try anchor(l.fields["to"], l.what), place: try l.size("place", 0), direction: try l.word("direction", .straight)))
        }
        if let u = o.fields["underlay"] { f.underlay = try underlay(u, "the picture of \(what)") }
        return f
    }
    private static func anchor(_ j: JSON?, _ what: String) throws(Trouble) -> Anchor {
        let o = try Object(j, "an end of \(what)", ["at", "wall", "opening", "thing", "end", "side", "corner"])
        switch (o.fields["at"] != nil, o.fields["wall"] != nil, o.fields["opening"] != nil, o.fields["thing"] != nil) {
        case (true, false, false, false): return .free(try o.point("at"))
        case (false, true, false, false): return .wall(try o.whole("wall"), try o.word("end"), side: try o.whole("side", 0))
        case (false, false, true, false): return .opening(try o.whole("opening"), try o.word("end"), side: try o.whole("side", 1))
        case (false, false, false, true): return .thing(try o.whole("thing"), corner: try o.whole("corner"))
        default: throw o.bad("at")
        }
    }
    private static func underlay(_ j: JSON, _ what: String) throws(Trouble) -> Underlay {
        let o = try Object(j, what, ["image", "pixels", "x", "y", "scale", "angle", "opacity", "hidden"])
        guard case .list(let l)? = o.fields["pixels"], l.count == 2, case .number(let w) = l[0], case .number(let h) = l[1], w == w.rounded(), h == h.rounded(), (1...Double(Limits.pixels)).contains(w), (1...Double(Limits.pixels)).contains(h) else { throw o.bad("pixels") }
        guard case .text(let s)? = o.fields["image"], let data = Data(base64Encoded: s), data.count <= Limits.pictures else { throw o.bad("image") }
        // Only what the picture says about itself; it is opened later
        guard let size = Pictures.size(data), size.isJPEG, size.wide == Int(w), size.high == Int(h) else { throw o.bad("image") }
        var u = Underlay(image: data, wide: Int(w), high: Int(h), scale: try o.number("scale"))
        u.at = V(try o.size("x"), try o.size("y")); u.angle = try o.size("angle", 0); u.opacity = try o.number("opacity", 0.5); u.isHidden = try o.flag("hidden")
        return u
    }
}
