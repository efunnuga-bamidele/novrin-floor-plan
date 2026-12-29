import Foundation

extension Project {
    /// What must always hold. Nil when it does; otherwise what is wrong, in words for the user.
    public var problem: String? {
        guard !floors.isEmpty, floors.count <= Limits.floors else { return "A plan has 1 to \(Limits.floors) floors." }
        for (all, most, what) in [(floors.reduce(0) { $0 + $1.walls.count }, Limits.walls, "walls"), (floors.reduce(0) { $0 + $1.openings.count }, Limits.openings, "doors and windows"), (floors.reduce(0) { $0 + $1.things.count }, Limits.things, "things"),
                                  (floors.reduce(0) { $0 + $1.rooms.count }, Limits.small, "rooms"), (floors.reduce(0) { $0 + $1.notes.count }, Limits.small, "texts"), (floors.reduce(0) { $0 + $1.dimensions.count }, Limits.small, "dimensions")] where all > most { return "A plan has at most \(most) \(what)." }
        guard floors.reduce(0, { $0 + ($1.underlay?.image.count ?? 0) }) <= Limits.pictures else { return "The pictures under the plan are too big." }
        var used = Set<Int>()
        for i in floors.map(\.id) + floors.flatMap(\.ids) { guard i > 0, i < 1 << 50, used.insert(i).inserted else { return "Two objects have the number \(i)." } }
        for f in TitleBlock.fields { guard titleBlock[keyPath: f.path].count <= Limits.name else { return "The text “\(f.title)” is too long." } }
        for f in floors { if let p = f.problem { return floors.count > 1 ? "\(f.name.isEmpty ? "Floor" : f.name): \(p)" : p } }
        return nil
    }
}
extension Floor {
    var problem: String? {
        func ok(_ x: Double, _ r: ClosedRange<Double>) -> Bool { x.isFinite && r.contains(x) }
        func ok(_ p: V) -> Bool { ok(p.x, -Limits.reach...Limits.reach) && ok(p.y, -Limits.reach...Limits.reach) }
        func ok(_ colour: String) -> Bool { colour.isEmpty || Colour.isValid(colour) }
        guard name.count <= Limits.name else { return "The name of the floor is too long." }
        guard ok(height, Limits.height) else { return "The height of the floor is out of range." }
        for w in walls {
            guard ok(w.a), ok(w.b) else { return "A wall is too far away." }
            guard w.a == w.a.onGrid, w.b == w.b.onGrid else { return "A wall is not on the grid." }
            guard ok(w.length, Limits.wallLength) else { return "A wall would be shorter than 10 mm, or too long." }
            guard ok(w.thickness, Limits.thickness) else { return "A wall is 10 mm to 2 m thick." }
            guard w.height.map({ ok($0, Limits.height) }) ?? true else { return "The height of a wall is out of range." }
        }
        let lengths = Dictionary(walls.map { ($0.id, $0.length) }, uniquingKeysWith: { a, _ in a })
        for o in openings {
            guard let l = lengths[o.wall] else { return "A door or window has no wall." }
            guard ok(o.width, Limits.width), ok(o.height, Limits.width), ok(o.sill, Limits.sill), o.side == 1 || o.side == -1 else { return "The size of a door or window is out of range." }
            guard o.at.isFinite, o.at - o.width / 2 >= -0.01, o.at + o.width / 2 <= l + 0.01 else { return "The \(o.kind.title.lowercased()) does not fit into its wall." }
        }
        for t in things {
            guard Library.kind(t.kind) != nil else { return "“\(t.kind.prefix(30))” is not known." }
            guard ok(t.at) else { return "A thing is too far away." }
            guard ok(t.width, Limits.size), ok(t.depth, Limits.size), ok(t.height, 1...Limits.size.upperBound), ok(t.z, Limits.z), ok(t.angle, 0...360) else { return "The size of a thing is out of range." }
            guard t.name.count <= Limits.name, ok(t.colour) else { return "The name or colour of a thing is not possible." }
        }
        for r in rooms { guard ok(r.at), r.name.count <= Limits.name, ok(r.colour) else { return "The name or colour of a room is not possible." } }
        for n in notes { guard ok(n.at), ok(n.size, Limits.letters), ok(n.angle, 0...360), n.text.count <= Limits.text else { return "A text is too long, too big or too far away." } }
        guard !dimensions.isEmpty || underlay != nil else { return nil }
        let doors = Set(openings.map(\.id)), all = Set(things.map(\.id))
        for d in dimensions {
            guard ok(d.place, -Limits.reach...Limits.reach) else { return "A dimension is too far away." }
            for a in [d.from, d.to] {
                switch a {
                case .free(let p): guard ok(p) else { return "A dimension is too far away." }
                case .wall(let i, _, let s): guard lengths[i] != nil, (-1...1).contains(s) else { return "A dimension holds on to nothing." }
                case .opening(let i, _, let s): guard doors.contains(i), (-1...1).contains(s) else { return "A dimension holds on to nothing." }
                case .thing(let i, let c): guard all.contains(i), (0...4).contains(c) else { return "A dimension holds on to nothing." }
                }
            }
        }
        if let u = underlay { guard ok(u.at), ok(u.scale, Limits.scale), ok(u.angle, 0...360), ok(u.opacity, Limits.opacity), (1...Limits.pixels).contains(u.pixelsWide), (1...Limits.pixels).contains(u.pixelsHigh) else { return "The picture under the plan is out of range." } }
        return nil
    }
}
public enum Colour {
    public static func isValid(_ s: String) -> Bool { s.utf8.count == 6 && s.utf8.allSatisfy { (48...57).contains($0) || (65...70).contains($0) } }
}
/// What is typed or read from elsewhere.
public enum Texts {
    public static let longest = 300, longestNote = 2000
    static func isHidden(_ s: Unicode.Scalar) -> Bool {
        // Needed inside emoji and some scripts
        if s.value == 0x200D || s.value == 0x200C || (0xFE00...0xFE0F).contains(s.value) { return false }
        return switch s.properties.generalCategory {
        case .control, .format, .lineSeparator, .paragraphSeparator, .surrogate, .privateUse, .unassigned: true
        default: s.properties.isDefaultIgnorableCodePoint
        }
    }
    /// One line without control characters, and not too long.
    public static func line(_ s: String) -> String { cut(s.unicodeScalars.map { $0 == "\n" || $0 == "\t" || $0 == "\r" ? " " : $0 }.filter { !isHidden($0) }, longest) }
    public static func note(_ s: String) -> String { cut(s.replacingOccurrences(of: "\r\n", with: "\n").unicodeScalars.map { $0 == "\r" || $0.value == 0x2028 || $0.value == 0x2029 ? "\n" : $0 == "\t" ? " " : $0 }.filter { $0 == "\n" || !isHidden($0) }, longestNote) }
    private static func cut(_ s: [Unicode.Scalar], _ most: Int) -> String { var v = String.UnicodeScalarView(); v.append(contentsOf: s.prefix(most)); return String(v) }
}
