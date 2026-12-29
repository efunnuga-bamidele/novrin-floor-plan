import Foundation

public struct Wall: Identifiable, Hashable, Sendable {
    public let id: Int
    /// The middle line.
    public var a, b: V
    public var thickness: Double
    /// Nil: as high as the floor.
    public var height: Double?
    public init(id: Int, _ a: V, _ b: V, thickness: Double = 200, height: Double? = nil) { self.id = id; self.a = a.onGrid; self.b = b.onGrid; self.thickness = thickness; self.height = height }
    public var length: Double { a.distance(b) }
    public var along: V { (b - a).unit }
    public func point(_ at: Double) -> V { a + along * at }
}
/// The two ends of a wall, and of what lies in it.
public enum End: String, CaseIterable, Hashable, Sendable { case a, b; public var other: End { self == .a ? .b : .a } }
extension Wall {
    public subscript(_ e: End) -> V { get { e == .a ? a : b } set { if e == .a { a = newValue } else { b = newValue } } }
}

public struct Opening: Identifiable, Hashable, Sendable {
    public enum Kind: String, CaseIterable, Sendable { case door, double, sliding, opening, window
        public var title: String { switch self { case .door: "Door"; case .double: "Double door"; case .sliding: "Sliding door"; case .opening: "Opening without a door"; case .window: "Window" } }
        public var swings: Bool { self == .door || self == .double }
    }
    public let id: Int
    public var wall: Int
    public var kind: Kind
    /// From `a` of the wall to the middle.
    public var at: Double
    public var width, height, sill: Double
    /// Near which end the hinge is.
    public var hinge = End.a
    /// 1: opens to the right when walking from `a` to `b`; −1: to the left.
    public var side = 1
    public init(id: Int, wall: Int, kind: Kind, at: Double, width: Double? = nil, height: Double? = nil, sill: Double? = nil, hinge: End = .a, side: Int = 1) {
        let u = Self.usual(kind)
        self.id = id; self.wall = wall; self.kind = kind; self.at = Grid.round(at); self.width = width ?? u.width; self.height = height ?? u.height; self.sill = sill ?? u.sill; self.hinge = hinge; self.side = side
    }
    public static func usual(_ k: Kind) -> (width: Double, height: Double, sill: Double) {
        switch k { case .door: (885, 2010, 0); case .double: (1510, 2010, 0); case .sliding: (1000, 2010, 0); case .opening: (1000, 2100, 0); case .window: (1200, 1300, 900) }
    }
}

public struct Thing: Identifiable, Hashable, Sendable {
    public let id: Int
    public var kind: String
    /// The middle.
    public var at: V
    public var angle = 0.0
    public var width, depth, height: Double
    /// Height above the floor.
    public var z = 0.0
    public var isMirrored = false
    public var name = ""
    /// `RRGGBB`, or empty
    public var colour = ""
    public init(id: Int, kind: String, at: V, angle: Double = 0, width: Double? = nil, depth: Double? = nil, height: Double? = nil, z: Double? = nil) {
        let k = Library.kind(kind)
        self.id = id; self.kind = kind; self.at = at.onGrid; self.angle = angle; self.width = width ?? k?.width ?? 500; self.depth = depth ?? k?.depth ?? 500; self.height = height ?? k?.height ?? 500; self.z = z ?? k?.z ?? 0
    }
    /// The four corners around, beginning at the upper left when not turned.
    public var corners: [V] { Geo.rectangle(at, width, depth, angle) }
    public var isRound: Bool { Library.kind(kind)?.isRound ?? false }
    public var isElectric: Bool { Library.kind(kind)?.group == .electric }
    public var isColumn: Bool { Library.kind(kind)?.isColumn ?? false }
    /// What it covers on the floor.
    public var footprint: [V] { outline(less: 0) }
    /// The same, smaller on every side.
    func outline(less: Double) -> [V] {
        let w = max(1, width - 2 * less), d = max(1, depth - 2 * less)
        if let arm = Library.arm(kind) {
            // An L: along the back and down the left side
            let t = min(arm, 0.6 * min(width, depth)), x = width / 2, y = depth / 2, l = less
            let p = [V(-x + l, -y + l), V(x - l, -y + l), V(x - l, -y + t - l), V(-x + t - l, -y + t - l), V(-x + t - l, y - l), V(-x + l, y - l)].map(place)
            return isMirrored ? p.reversed() : p
        }
        guard isRound else { return Geo.rectangle(at, w, d, angle) }
        let u = V.direction(angle), v = u.right
        return (0..<48).map { i in let t = Double(i) * .pi / 24; return at + u * (cos(t) * w / 2) + v * (sin(t) * d / 2) }
    }
    /// From the drawing of the kind, `x` and `y` from its middle, to the plan.
    public func place(_ p: V) -> V { let u = V.direction(angle); return at + u * (isMirrored ? -p.x : p.x) + u.right * p.y }
}

public struct Room: Identifiable, Hashable, Sendable {
    public enum Pattern: String, CaseIterable, Sendable { case plain, tiles, large, planks, herringbone, carpet
        public var title: String { switch self { case .plain: "Plain"; case .tiles: "Small tiles"; case .large: "Large tiles"; case .planks: "Planks"; case .herringbone: "Herringbone"; case .carpet: "Carpet" } }
    }
    public let id: Int
    public var name: String
    /// A point in the room; the name stands there.
    public var at: V
    public var colour = ""
    public var pattern = Pattern.plain
    /// The name has no room now.
    public var isAsleep = false
    public init(id: Int, name: String, at: V, colour: String = "", pattern: Pattern = .plain, isAsleep: Bool = false) { self.id = id; self.name = name; self.at = at.onGrid; self.colour = colour; self.pattern = pattern; self.isAsleep = isAsleep }
}

public struct Note: Identifiable, Hashable, Sendable {
    public let id: Int
    public var at: V
    public var text: String
    /// Letter height in millimetres of the building.
    public var size = 150.0
    public var angle = 0.0
    public init(id: Int, at: V, text: String, size: Double = 150, angle: Double = 0) { self.id = id; self.at = at.onGrid; self.text = text; self.size = size; self.angle = angle }
}

/// What a dimension holds on to.
public enum Anchor: Hashable, Sendable {
    case free(V)
    /// Side 0 is the middle, 1 right and −1 left when walking from `a` to `b`.
    case wall(Int, End, side: Int)
    case opening(Int, End, side: Int)
    /// 0 to 3: corners around, 4: the middle
    case thing(Int, corner: Int)
    public var id: Int? { switch self { case .free: nil; case .wall(let i, _, _), .opening(let i, _, _), .thing(let i, _): i } }
}
public struct Dimension: Identifiable, Hashable, Sendable {
    public enum Direction: String, CaseIterable, Sendable { case straight, horizontal, vertical; public var title: String { rawValue.capitalized } }
    public let id: Int
    public var from, to: Anchor
    /// Distance of the line from the points, to the right of the way.
    public var place: Double
    public var direction = Direction.straight
    public init(id: Int, from: Anchor, to: Anchor, place: Double, direction: Direction = .straight) { self.id = id; self.from = from; self.to = to; self.place = Grid.round(place); self.direction = direction }
}

/// A picture of an old plan under the drawing.
public struct Underlay: Hashable, Sendable {
    /// JPEG
    public let image: Data
    public let pixelsWide, pixelsHigh: Int
    /// The upper left corner.
    public var at = V.zero
    /// Millimetres for a pixel.
    public var scale: Double
    public var angle = 0.0
    public var opacity = 0.5
    public var isHidden = false
    public init(image: Data, wide: Int, high: Int, scale: Double) { self.image = image; pixelsWide = wide; pixelsHigh = high; self.scale = scale }
    public func toPlan(_ p: V) -> V { at + (p * scale).turned(angle) }
    public func toPicture(_ p: V) -> V { (p - at).turned(-angle) * (1 / scale) }
    /// Two points of the picture, given where they lie on the plan now, get this distance. The first one stays.
    public mutating func setDistance(_ p: V, _ q: V, _ real: Double) -> Bool {
        let now = p.distance(q)
        guard now > 0, real > 0 else { return false }
        let new = scale * real / now
        guard Limits.scale.contains(new) else { return false }
        at = (p + (at - p) * (new / scale)).onGrid
        scale = new
        return true
    }
}

public struct Floor: Identifiable, Hashable, Sendable {
    public let id: Int
    public var name: String
    /// How high the walls are.
    public var height = 2500.0
    public var walls: [Wall] = []
    public var openings: [Opening] = []
    public var things: [Thing] = []
    public var rooms: [Room] = []
    public var notes: [Note] = []
    public var dimensions: [Dimension] = []
    public var underlay: Underlay?
    public init(id: Int, name: String) { self.id = id; self.name = name }

    public func wall(_ id: Int?) -> Wall? { walls.first { $0.id == id } }
    public func opening(_ id: Int?) -> Opening? { openings.first { $0.id == id } }
    public func thing(_ id: Int?) -> Thing? { things.first { $0.id == id } }
    public func room(_ id: Int?) -> Room? { rooms.first { $0.id == id } }
    public func note(_ id: Int?) -> Note? { notes.first { $0.id == id } }
    public func dimension(_ id: Int?) -> Dimension? { dimensions.first { $0.id == id } }
    public var ids: [Int] { walls.map(\.id) + openings.map(\.id) + things.map(\.id) + rooms.map(\.id) + notes.map(\.id) + dimensions.map(\.id) }
    public var isEmpty: Bool { walls.isEmpty && things.isEmpty && notes.isEmpty && dimensions.isEmpty && underlay == nil }
    /// What decides about the rooms.
    var solid: Solid { Solid(walls: walls, columns: things.filter(\.isColumn)) }
    struct Solid: Equatable { let walls: [Wall], columns: [Thing] }
}

public struct TitleBlock: Hashable, Sendable {
    public var title = "", place = "", drawnBy = "", date = "", number = "", revision = ""
    public init() {}
    public static let fields: [(key: String, title: String, path: WritableKeyPath<TitleBlock, String> & Sendable)] = [
        ("title", "Title", \.title), ("place", "Place", \.place), ("drawnBy", "Drawn by", \.drawnBy), ("date", "Date", \.date), ("number", "Number", \.number), ("revision", "Revision", \.revision),
    ]
}

public struct Project: Hashable, Sendable {
    public var unit = LengthUnit.m
    public var titleBlock = TitleBlock()
    /// From the bottom up; never empty.
    public var floors: [Floor]
    public init() { floors = [Floor(id: 1, name: "Ground floor")] }
    public init(floors: [Floor]) { self.floors = floors }
    /// A number that nothing has yet.
    public var nextID: Int { 1 + max(floors.map(\.id).max() ?? 0, floors.lazy.flatMap(\.ids).max() ?? 0) }
    public func floor(_ id: Int?) -> Floor? { floors.first { $0.id == id } }
    public func index(_ floor: Int) -> Int? { floors.firstIndex { $0.id == floor } }

    public static let caution = "For planning only. Check all measures on site. Load-bearing walls, building permits and electrical work need qualified people."
}

public enum Limits {
    public static let reach = 500_000.0, floors = 20, walls = 2_000, openings = 4_000, things = 10_000, small = 2_000
    public static let name = 300, text = 2_000, pictures = 40 << 20, pixels = 4_096
    public static let wallLength = 10.0...400_000.0, thickness = 10.0...2_000.0, height = 100.0...20_000.0
    public static let width = 50.0...50_000.0, sill = 0.0...20_000.0, size = 10.0...100_000.0, z = 0.0...20_000.0, letters = 10.0...10_000.0
    public static let scale = 0.001...10_000.0, opacity = 0.05...1.0
}
