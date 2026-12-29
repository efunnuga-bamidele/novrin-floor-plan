import Foundation

/// What can be put into a plan. The sizes are usual ones, in millimetres.
public enum Library {
    public enum Group: String, CaseIterable, Sendable { case living, bedroom, kitchen, bathroom, office, building, outside, electric
        public var title: String { switch self { case .living: "Living"; case .bedroom: "Bedroom"; case .kitchen: "Kitchen"; case .bathroom: "Bathroom"; case .office: "Office"; case .building: "Stairs and columns"; case .outside: "Plants and more"; case .electric: "Electrical points" } }
    }
    public struct Kind: Sendable {
        public let id, title: String
        public let group: Group
        public let width, depth, height, z: Double
        public var isRound = false, isColumn = false
        /// Its back belongs to a wall.
        public var hasBack = true
        /// `RRGGBB` in the 3D view
        public let tone: String
    }
    private static func k(_ id: String, _ title: String, _ g: Group, _ w: Double, _ d: Double, _ h: Double, z: Double = 0, round: Bool = false, column: Bool = false, back: Bool = true, _ tone: String = "D9CDBA") -> Kind {
        Kind(id: id, title: title, group: g, width: w, depth: d, height: h, z: z, isRound: round, isColumn: column, hasBack: back, tone: tone)
    }
    public static let all: [Kind] = [
        k("sofa2", "Sofa, 2 seats", .living, 1600, 900, 800, "7F93A8"), k("sofa3", "Sofa, 3 seats", .living, 2200, 900, 800, "7F93A8"), k("cornersofa", "Corner sofa", .living, 2600, 2000, 800, "7F93A8"),
        k("armchair", "Armchair", .living, 850, 850, 800, "A88F7F"), k("coffeetable", "Coffee table", .living, 1100, 600, 420, back: false, "B98B5E"), k("tvboard", "TV board", .living, 1600, 450, 500, "8D7560"),
        k("shelf", "Shelf", .living, 800, 300, 2000, "B98B5E"), k("table", "Table", .living, 1600, 900, 750, back: false, "B98B5E"), k("roundtable", "Round table", .living, 1200, 1200, 750, round: true, back: false, "B98B5E"),
        k("chair", "Chair", .living, 450, 500, 850, back: false, "A9764A"), k("rug", "Rug", .living, 2400, 1700, 10, back: false, "C7B7C9"), k("fireplace", "Stove", .living, 500, 500, 1100, "5E6066"), k("piano", "Piano", .living, 1500, 600, 1200, "3D3633"),
        k("bed", "Bed, 160 cm", .bedroom, 1600, 2000, 500, "DADDE6"), k("bed180", "Bed, 180 cm", .bedroom, 1800, 2000, 500, "DADDE6"), k("singlebed", "Bed, 90 cm", .bedroom, 900, 2000, 500, "DADDE6"), k("cot", "Cot", .bedroom, 700, 1400, 900, "E6DDCB"),
        k("nightstand", "Bedside table", .bedroom, 450, 400, 500, "B98B5E"), k("wardrobe", "Wardrobe", .bedroom, 1500, 600, 2100, "C9B08C"), k("drawers", "Chest of drawers", .bedroom, 1000, 450, 900, "C9B08C"),
        k("basecabinet", "Base cabinet", .kitchen, 600, 600, 900, "E4E1D8"), k("cornercabinet", "Corner cabinet", .kitchen, 900, 900, 900, "E4E1D8"), k("sinkcabinet", "Sink", .kitchen, 800, 600, 900, "E4E1D8"), k("hob", "Hob with oven", .kitchen, 600, 600, 900, "6B6E75"),
        k("dishwasher", "Dishwasher", .kitchen, 600, 600, 850, "CDD1D8"), k("fridge", "Fridge", .kitchen, 600, 650, 1850, "CDD1D8"), k("tallcabinet", "Tall cabinet", .kitchen, 600, 600, 2100, "E4E1D8"), k("wallcabinet", "Wall cabinet", .kitchen, 600, 350, 700, z: 1450, "E4E1D8"), k("island", "Kitchen island", .kitchen, 1800, 900, 900, back: false, "E4E1D8"),
        k("toilet", "Toilet", .bathroom, 370, 550, 420, "F4F6F8"), k("basin", "Washbasin", .bathroom, 600, 480, 850, "F4F6F8"), k("bath", "Bathtub", .bathroom, 1700, 750, 560, "F4F6F8"), k("shower", "Shower", .bathroom, 900, 900, 2000, "DDEBF2"), k("bidet", "Bidet", .bathroom, 370, 550, 420, "F4F6F8"),
        k("washer", "Washing machine", .bathroom, 600, 600, 850, "E9ECF0"), k("dryer", "Tumble dryer", .bathroom, 600, 600, 850, "E9ECF0"), k("radiator", "Radiator", .bathroom, 1000, 100, 600, z: 120, "F4F6F8"), k("boiler", "Water heater", .bathroom, 500, 500, 900, z: 1100, round: true, "E9ECF0"),
        k("desk", "Desk", .office, 1600, 800, 740, "B98B5E"), k("officechair", "Office chair", .office, 600, 600, 1000, back: false, "4B5560"), k("cupboard", "Filing cupboard", .office, 1000, 450, 1900, "B9BEC6"), k("meeting", "Meeting table", .office, 2400, 1100, 740, back: false, "B98B5E"), k("printer", "Printer", .office, 600, 600, 1100, "8D939C"),
        k("stairs", "Straight stairs", .building, 900, 3600, 2750, back: false, "C9B08C"), k("stairsl", "Stairs with a corner", .building, 1900, 2700, 2750, back: false, "C9B08C"), k("stairsu", "Stairs that turn back", .building, 1900, 2500, 2750, back: false, "C9B08C"), k("spiral", "Spiral stairs", .building, 1600, 1600, 2750, round: true, back: false, "C9B08C"),
        k("column", "Column", .building, 300, 300, 2500, column: true, back: false, "D8D5CF"), k("roundcolumn", "Round column", .building, 300, 300, 2500, round: true, column: true, back: false, "D8D5CF"),
        k("plant", "Plant", .outside, 500, 500, 1200, round: true, back: false, "5E8C52"), k("tree", "Tree", .outside, 3000, 3000, 4000, round: true, back: false, "5E8C52"), k("car", "Car", .outside, 1850, 4500, 1500, back: false, "8FA1B5"), k("bicycle", "Bicycle", .outside, 600, 1800, 1100, back: false, "5B6B7A"), k("box", "Own box", .outside, 1000, 1000, 1000, back: false, "C4C7CE"),
        k("socket", "Socket", .electric, 160, 160, 80, z: 300, "FFFFFF"), k("socket2", "Double socket", .electric, 160, 160, 80, z: 300, "FFFFFF"), k("switch", "Light switch", .electric, 160, 160, 80, z: 1050, "FFFFFF"), k("ceilinglight", "Ceiling light", .electric, 300, 300, 120, z: 2300, round: true, back: false, "FFF1C4"), k("walllight", "Wall light", .electric, 200, 160, 150, z: 1800, "FFF1C4"),
        k("data", "Network socket", .electric, 160, 160, 80, z: 300, "FFFFFF"), k("aerial", "TV socket", .electric, 160, 160, 80, z: 300, "FFFFFF"), k("cooker", "Cooker connection", .electric, 160, 160, 80, z: 300, "FFFFFF"), k("board", "Distribution board", .electric, 400, 120, 600, z: 1400, "E9ECF0"), k("smoke", "Smoke alarm", .electric, 160, 160, 50, z: 2400, round: true, back: false, "FFFFFF"),
    ]
    /// Things in the shape of an L: how deep each arm is.
    static func arm(_ id: String) -> Double? { ["cornersofa": 900, "cornercabinet": 600, "stairsl": 900][id] }
    private static let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
    public static func kind(_ id: String) -> Kind? { byID[id] }
}
