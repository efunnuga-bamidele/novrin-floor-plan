import NovrinUI

extension Emblem {
    /// A plan of two rooms with an open door.
    static let plan = Emblem(light: 0xFFE3B8, middle: 0xA8763E, dark: 0x4A2C17, body: square, marks: [
        .init("M60 60h120v120h-44M104 180H60V60", stroke: 12),
        .init("M124 60v52M124 112h-20", stroke: 10),
        .init("M104 180v-32a32 32 0 0 1 32 32", stroke: 7, opacity: 0.75),
        .init("M146 82h20v26h-20Z", opacity: 0.8), .init("M74 136h20v24H74Z", opacity: 0.6),
    ])
}
extension Palette { static let clay = Palette(main: 0xA8763E, deep: 0x5E3B22, dark: 0x1E120B, bright: 0xFFD9A0) }
