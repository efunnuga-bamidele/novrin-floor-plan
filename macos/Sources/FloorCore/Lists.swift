import Foundation

/// The rooms as rows of text, headings first; the same for paper, CSV and the window.
public enum Lists {
    public struct Line: Equatable, Sendable { public let floor, name: String; public let area, outline: Double }
    public static func rooms(_ p: Project, _ shapes: [Int: FloorShape]) -> [Line] {
        p.floors.flatMap { f in let s = shapes[f.id] ?? FloorShape(f); return s.rooms.map { Line(floor: f.name, name: f.room(of: $0)?.name ?? "", area: $0.area, outline: $0.outline) } }
    }
    /// Floors whose rooms are not known. Their areas may not be missing silently.
    public static func failed(_ p: Project, _ shapes: [Int: FloorShape]) -> [String] { p.floors.filter { (shapes[$0.id] ?? FloorShape($0)).hasFailed }.map(\.name) }
    public static func rows(_ p: Project, _ shapes: [Int: FloorShape], comma: Bool = Lengths.hasComma) -> [[String]] {
        let feet = p.unit == .ft
        return [["Floor", "Room", feet ? "Floor area (sq ft)" : "Floor area (m²)", feet ? "Outline (ft)" : "Outline (m)"]]
            + rooms(p, shapes).map { [$0.floor, $0.name, Lengths.areaNumber($0.area, p.unit, comma: comma), Lengths.fixed($0.outline / (feet ? Lengths.foot : 1000), 2, comma: comma)] }
            + failed(p, shapes).map { [$0, "The rooms of this floor could not be found.", "", ""] }
    }
    /// One row for each floor, and one for all.
    public static func sums(_ p: Project, _ shapes: [Int: FloorShape]) -> [[String]] {
        let all = p.floors.map { f in let s = shapes[f.id] ?? FloorShape(f); return (f.name, s.rooms.reduce(0) { $0 + $1.area }, s.rooms.count, s.hasFailed) }
        // A sum with something missing would look complete
        let isKnown = !all.contains { $0.3 }, no = "not known"
        return [["Floor", "Rooms", "Floor area together"]] + all.map { $0.3 ? [$0.0, no, no] : [$0.0, "\($0.2)", Lengths.area($0.1, p.unit)] } + (all.count > 1 ? [["All floors", isKnown ? "\(all.reduce(0) { $0 + $1.2 })" : no, isKnown ? Lengths.area(all.reduce(0) { $0 + $1.1 }, p.unit) : no]] : [])
    }

    // MARK: CSV

    private static func isDangerous(_ s: Substring) -> Bool { s.first { !$0.isWhitespace && !$0.isNewline }.map { "=+-@＝＋－＠".contains($0) } ?? false }
    /// A cell that a spreadsheet would run as a formula gets an apostrophe in front.
    static func harmless(_ s: String) -> String { isDangerous(s.drop { $0 == "'" || $0.isWhitespace }) ? "'" + s : s }
    public static func csv(_ rows: [[String]], comma: Bool = Lengths.hasComma) -> Data {
        let separator = comma ? ";" : ","
        let text = rows.map { $0.map { cell in
            let c = harmless(cell)
            return c.contains(where: { ",;\t\"".contains($0) || $0.isNewline }) ? "\"" + c.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : c
        }.joined(separator: separator) }.joined(separator: "\r\n") + "\r\n"
        return Data([0xEF, 0xBB, 0xBF]) + Data(text.utf8)
    }
}
