import Foundation

/// Plans to begin with. All are made up.
public enum Template: String, CaseIterable, Sendable {
    case empty, room, flat, house, office
    public var title: String { switch self { case .empty: "Empty plan"; case .room: "One room"; case .flat: "Small flat"; case .house: "Family house"; case .office: "Small office" } }
    public var note: String { switch self { case .empty: "Start with nothing"; case .room: "4.5 × 3.5 m"; case .flat: "Two rooms, 54 m²"; case .house: "Two floors, 5 rooms"; case .office: "8 desks, meeting room" } }

    public func make(_ unit: LengthUnit) -> Project {
        var b = Builder()
        switch self {
        case .empty: b.floors = [Floor(id: 1, name: "Ground floor")]
        case .room: b.room()
        case .flat: b.flat()
        case .house: b.house()
        case .office: b.office()
        }
        var p = Project(floors: b.floors), shapes: [Int: FloorShape] = [:]
        p.unit = unit
        p.titleBlock.title = self == .empty ? "" : title
        _ = p.settle(from: nil, shapes: &shapes)
        return p
    }
}

/// Positions are counted from the upper left inner corner.
private struct Builder {
    var floors: [Floor] = [], next = 1
    private mutating func id() -> Int { defer { next += 1 }; return next }
    private var last: Int { floors.count - 1 }

    /// A floor with outer walls around an inside of this size, and its overall dimensions.
    mutating func start(_ name: String, _ w: Double, _ h: Double, _ t: Double) {
        var f = Floor(id: id(), name: name)
        let k = t / 2, c = [V(-k, -k), V(w + k, -k), V(w + k, h + k), V(-k, h + k)]
        for i in 0..<4 { f.walls.append(Wall(id: id(), c[i], c[(i + 1) % 4], thickness: t)) }
        for i in [0, 3] { f.dimensions.append(Dimension(id: id(), from: .wall(f.walls[i].id, .a, side: -1), to: .wall(f.walls[i].id, .b, side: -1), place: -700)) }
        floors.append(f)
    }
    mutating func wall(_ x: Double, _ y: Double, _ x2: Double, _ y2: Double, _ t: Double = 100) { floors[last].walls.append(Wall(id: id(), V(x, y), V(x2, y2), thickness: t)) }
    /// `to` says where it opens to, and on which side of the hole the hinge is.
    mutating func open(_ k: Opening.Kind, _ x: Double, _ y: Double, _ width: Double, to: (Double, Double) = (1, 1), height: Double? = nil, sill: Double? = nil) {
        let p = V(x, y), v = V(to.0, to.1), w = floors[last].walls.min { Geo.distance(p, $0.a, $0.b) < Geo.distance(p, $1.a, $1.b) }!
        floors[last].openings.append(Opening(id: id(), wall: w.id, kind: k, at: (p - w.a).dot(w.along), width: width, height: height, sill: sill, hinge: v.dot(w.along) > 0 ? .b : .a, side: v.dot(w.along.right) > 0 ? 1 : -1))
    }
    mutating func put(_ k: String, _ x: Double, _ y: Double, _ angle: Double = 0, _ width: Double? = nil, _ depth: Double? = nil) { floors[last].things.append(Thing(id: id(), kind: k, at: V(x, y), angle: angle, width: width, depth: depth)) }
    mutating func name(_ n: String, _ x: Double, _ y: Double, _ colour: String = "", _ p: Room.Pattern = .plain) { floors[last].rooms.append(Room(id: id(), name: n, at: V(x, y), colour: colour, pattern: p)) }
    mutating func note(_ s: String, _ x: Double, _ y: Double) { floors[last].notes.append(Note(id: id(), at: V(x, y), text: s, size: 130)) }
    mutating func measure(_ x: Double, _ y: Double, _ x2: Double, _ y2: Double) { floors[last].dimensions.append(Dimension(id: id(), from: .free(V(x, y)), to: .free(V(x2, y2)), place: 0)) }

    static let wood = "F0DFC4", tile = "DCE8EC", soft = "E9E1EE", hall = "ECE9E2"

    mutating func room() {
        start("Ground floor", 4500, 3500, 200)
        open(.door, 3700, 3600, 885, to: (1, -1))
        open(.window, 2250, -100, 1600)
        put("singlebed", 1000, 550, 270); put("wardrobe", 750, 3200, 180); put("desk", 4100, 1300, 90); put("officechair", 3350, 1300, 270); put("rug", 2300, 1900); put("shelf", 1950, 3350, 180)
        put("socket", 80, 1400, 270); put("socket2", 4420, 300, 90); put("switch", 3050, 3420, 180); put("ceilinglight", 2250, 1750)
        name("Bedroom", 2250, 2250, Self.wood, .planks)
    }
    mutating func flat() {
        start("Flat", 9000, 6000, 300)
        wall(4850, -150, 4850, 6150); wall(4850, 3450, 9150, 3450); wall(6650, 3450, 6650, 6150)
        open(.door, 5750, 6150, 1010, to: (1, -1))
        open(.door, 4850, 5400, 885, to: (-1, 1)); open(.door, 5900, 3450, 885, to: (1, -1)); open(.door, 6650, 4600, 800, to: (1, 1))
        open(.window, 1700, -150, 1400, height: 1200, sill: 1000); open(.window, -150, 3800, 2000); open(.window, 7000, -150, 1600); open(.window, 9150, 4700, 600, height: 800, sill: 1400)
        put("fridge", 300, 325); put("basecabinet", 900, 300); put("sinkcabinet", 1600, 300); put("hob", 2300, 300); put("basecabinet", 2900, 300); put("dishwasher", 3500, 300)
        put("table", 2400, 2100); for x in [2000.0, 2800] { put("chair", x, 1500); put("chair", x, 2700, 180) }
        put("rug", 1900, 3950, 90); put("sofa3", 450, 3950, 270); put("coffeetable", 1500, 3950, 90); put("tvboard", 4575, 3500, 90); put("shelf", 1000, 5850, 180); put("plant", 300, 5650)
        put("bed", 8000, 1700, 90); put("nightstand", 8800, 650, 90); put("nightstand", 8800, 2750, 90); put("wardrobe", 5200, 1200, 270, 2000)
        put("bath", 8625, 5100, 90); put("toilet", 8000, 3775); put("basin", 7200, 3740); put("washer", 7100, 5700, 180)
        for (x, y, a) in [(3200.0, 80.0, 0.0), (80, 2700, 270), (4720, 2500, 90), (8920, 400, 90), (4980, 2600, 270)] { put("socket2", x, y, a) }
        for (x, y, a) in [(4720.0, 4800.0, 90.0), (6500, 3320, 180), (6520, 5700, 90), (6780, 5150, 270)] { put("switch", x, y, a) }
        for (x, y) in [(2400.0, 2100.0), (2400, 4700), (6500, 1200), (5750, 4400), (7800, 4700)] { put("ceilinglight", x, y) }
        name("Living and kitchen", 3150, 4850, Self.wood, .planks); name("Bedroom", 6250, 1700, Self.soft); name("Hall", 5750, 4750, Self.hall); name("Bath", 7700, 5150, Self.tile, .tiles)
        measure(0, 1100, 4800, 1100)
    }
    mutating func house() {
        start("Ground floor", 10000, 8000, 360)
        wall(5550, -180, 5550, 8180); wall(-180, 3050, 5550, 3050); wall(5550, 5050, 10180, 5050); wall(8350, -180, 8350, 2050); wall(8350, 2050, 10180, 2050)
        open(.door, 7000, -180, 1010, to: (-1, 1)); open(.door, 5550, 1500, 885, to: (-1, 1)); open(.door, 5550, 4300, 885, to: (-1, -1)); open(.door, 6400, 5050, 885, to: (-1, 1)); open(.door, 8350, 1150, 760, to: (-1, 1))
        open(.opening, 3800, 3050, 1200); open(.sliding, 2750, 8180, 2400, to: (1, -1))
        open(.window, 2300, -180, 1600, height: 1200, sill: 1000); open(.window, -180, 5600, 1800); open(.window, 9200, -180, 600, height: 800, sill: 1400); open(.window, 10180, 6600, 1600); open(.window, 7300, 8180, 1400); open(.window, 10180, 3500, 900)
        for (i, k) in ["tallcabinet", "fridge", "basecabinet", "sinkcabinet", "dishwasher", "hob", "basecabinet"].enumerated() { put(k, [300, 900, 1500, 2200, 2900, 3500, 4100][i], k == "fridge" ? 325 : 300) }
        put("table", 1800, 2100); for x in [1400.0, 2200] { put("chair", x, 1500); put("chair", x, 2700, 180) }
        put("rug", 1900, 5600, 90); put("sofa3", 450, 5600, 270); put("coffeetable", 1500, 5600, 90); put("armchair", 1500, 7150, 180); put("tvboard", 5275, 6400, 90); put("shelf", 700, 3250); put("shelf", 1500, 3250); put("plant", 350, 7600); put("fireplace", 5200, 7700, 180)
        put("stairsu", 9050, 3700); put("toilet", 9725, 500, 90); put("basin", 9200, 1760, 180, 500, 400)
        put("desk", 9600, 6600, 90); put("officechair", 8850, 6600, 270); for x in [6000.0, 8300, 9100] { put("shelf", x, 7850, 180) }
        for (x, y, a) in [(4600.0, 80.0, 0.0), (80, 4000, 270), (5420, 7400, 90), (9920, 5400, 90), (5680, 6000, 270)] { put("socket2", x, y, a) }
        for (x, y, a) in [(5680.0, 900.0, 270.0), (5420, 5000, 90), (5680, 3600, 270), (7050, 5180, 0)] { put("switch", x, y, a) }
        for (x, y) in [(1800.0, 2100.0), (2700, 5600), (7000, 2700), (9100, 1000), (7800, 6500)] { put("ceilinglight", x, y) }
        put("smoke", 7000, 3500)
        name("Kitchen", 3900, 1900, Self.tile, .large); name("Living room", 3600, 4900, Self.wood, .herringbone); name("Hall", 6900, 2300, Self.hall, .large); name("WC", 9000, 1000, Self.tile, .tiles); name("Study", 7500, 6500, Self.wood, .planks)

        start("Upper floor", 10000, 8000, 360)
        wall(5550, -180, 5550, 8180); wall(-180, 4050, 5550, 4050); wall(5550, 2250, 10180, 2250); wall(5550, 5050, 10180, 5050)
        open(.door, 5550, 3200, 885, to: (-1, -1)); open(.door, 5550, 4550, 885, to: (-1, -1)); open(.door, 6600, 2250, 885, to: (-1, -1)); open(.door, 6800, 5050, 885, to: (-1, 1))
        open(.window, 3300, -180, 1600); open(.window, 2750, 8180, 1800); open(.window, 7700, -180, 1000, height: 900, sill: 1300); open(.window, 10180, 6400, 1400); open(.window, 7600, 8180, 1200); open(.window, 10180, 3600, 1000)
        put("singlebed", 1000, 600, 270); put("desk", 3600, 400); put("officechair", 3600, 1050, 180); put("wardrobe", 1500, 3700, 180); put("rug", 2600, 2200)
        put("bed180", 1000, 6000, 270); put("nightstand", 200, 4850, 270); put("nightstand", 200, 7150, 270); put("wardrobe", 2600, 4400, 0, 2500); put("drawers", 5275, 6500, 90)
        put("shower", 6050, 450); put("basin", 7000, 240); put("basin", 7700, 240); put("toilet", 8600, 275); put("bath", 9625, 1100, 90)
        put("singlebed", 9000, 7500, 90); put("desk", 9600, 6000, 90); put("officechair", 8850, 6000, 270); put("wardrobe", 5900, 7100, 270)
        for (x, y, a) in [(80.0, 1500.0, 270.0), (80, 4600, 270), (9920, 7000, 90)] { put("socket2", x, y, a) }
        for (x, y) in [(2700.0, 2000.0), (2700, 6000), (7000, 3600), (7800, 1100), (7800, 6500)] { put("ceilinglight", x, y) }
        name("Child 1", 3700, 2500, Self.soft, .planks); name("Parents", 3500, 6000, Self.wood, .planks); name("Bath", 8000, 1500, Self.tile, .tiles); name("Landing", 6700, 3500, Self.hall); name("Child 2", 7700, 6500, Self.soft, .planks)
        note("Stairs from below", 8250, 3700)
    }
    mutating func office() {
        start("Office", 12000, 7500, 300)
        wall(7450, -150, 7450, 7650); wall(7450, 3450, 12150, 3450); wall(7450, 4750, 12150, 4750); wall(9750, 4750, 9750, 7650)
        open(.door, 6500, 7650, 1010, to: (1, -1)); open(.opening, 7450, 4100, 1000); open(.door, 8300, 3450, 885, to: (-1, -1)); open(.door, 8300, 4750, 885, to: (-1, 1)); open(.door, 10500, 4750, 885, to: (-1, 1))
        for x in [1800.0, 4600] { open(.window, x, -150, 2200) }
        open(.window, 9750, -150, 2400); open(.window, -150, 2000, 1800); open(.window, -150, 5200, 1800); open(.window, 12150, 4100, 700); open(.window, 8600, 7650, 1000, height: 1000, sill: 1200); open(.window, 12150, 6200, 600, height: 800, sill: 1400)
        for y in [2000.0, 5200] { for x in [1800.0, 3500] { put("desk", x, y - 400, 180); put("desk", x, y + 400); put("officechair", x, y - 1100); put("officechair", x, y + 1100, 180) } }
        put("printer", 7050, 350); put("cupboard", 7175, 1500, 90); put("cupboard", 7175, 2550, 90); put("sofa2", 6950, 5450, 90); put("plant", 300, 7200)
        put("meeting", 9750, 1700); for x in [8950.0, 9750, 10550] { put("officechair", x, 850); put("officechair", x, 2550, 180) }
        put("fridge", 7800, 7175, 180); put("sinkcabinet", 8500, 7200, 180); put("basecabinet", 9200, 7200, 180); put("toilet", 11725, 6900, 90); put("basin", 11760, 5700, 90)
        for (x, y, a) in [(80.0, 3600.0, 270.0), (3200, 80, 0), (11920, 1700, 90), (9620, 6500, 90)] { put("socket2", x, y, a) }
        for x in [80.0, 7320] { put("data", x, x < 100 ? 3900 : 3300, x < 100 ? 270 : 90) }
        for (x, y) in [(2650.0, 2000.0), (2650, 5200), (5700, 3600), (9750, 1700), (9700, 4100), (8600, 6000), (10900, 6200)] { put("ceilinglight", x, y) }
        name("Office", 5400, 3700, Self.wood, .carpet); name("Meeting", 11300, 1100, Self.soft, .carpet); name("Corridor", 9700, 4300, Self.hall); name("Tea kitchen", 8900, 6200, Self.tile, .tiles); name("WC", 10800, 6300, Self.tile, .tiles)
    }
}
