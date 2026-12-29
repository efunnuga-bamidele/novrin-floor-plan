import Foundation

public enum LengthUnit: String, CaseIterable, Sendable {
    case m, cm, mm, ft
    public var title: String { switch self { case .m: "Metres"; case .cm: "Centimetres"; case .mm: "Millimetres"; case .ft: "Feet and inches" } }
    public var areaName: String { self == .ft ? "ft²" : "m²" }
}
/// What a field with a typed value gave.
public enum Typed<Value: Equatable & Sendable>: Equatable, Sendable {
    case empty, value(Value), bad(String)
    public var value: Value? { if case .value(let v) = self { v } else { nil } }
}

/// Reading and writing lengths. Millimetres inside.
public enum Lengths {
    /// This Mac writes 2,5 and not 2.5.
    public static let hasComma = Locale.current.decimalSeparator == ","
    public static let inch = 25.4, foot = 304.8

    // MARK: Writing

    /// Up to `places` decimals, without marks for thousands.
    public static func plain(_ x: Double, places: Int = 3, comma: Bool = hasComma) -> String {
        guard x.isFinite else { return "?" }
        var s = fixed(x, places, comma: false)
        if s.contains(".") { while s.hasSuffix("0") { s.removeLast() }; if s.hasSuffix(".") { s.removeLast() } }
        return comma ? s.replacingOccurrences(of: ".", with: ",") : s
    }
    static func fixed(_ x: Double, _ places: Int, comma: Bool) -> String {
        // Halves go up, like on paper, and not by what the binary number happens to be
        let ten = pow(10, Double(places)), y = abs(x) * ten, r = (y + 1e-7 * max(1, y * 1e-6)).rounded(.toNearestOrAwayFromZero) / ten
        let s = String(format: "%.\(places)f", locale: Locale(identifier: "en_US_POSIX"), x < 0 && r > 0 ? -r : r)
        return comma ? s.replacingOccurrences(of: ".", with: ",") : s
    }
    /// The number with its unit, to the millimetre or to 1/16 inch: `4.25 m`, `4.255 m`, `425.5 cm`, `12′ 6 1/2″`.
    public static func text(_ mm: Double, _ unit: LengthUnit, comma: Bool = hasComma) -> String {
        guard mm.isFinite else { return "?" }
        return switch unit {
        case .m, .cm, .mm: number(mm, unit, comma: comma) + " " + unit.rawValue
        case .ft: number(mm, .ft, comma: comma)
        }
    }
    /// Without the unit, as on a dimension line.
    public static func number(_ mm: Double, _ unit: LengthUnit, comma: Bool = hasComma) -> String {
        guard mm.isFinite else { return "?" }
        switch unit {
        case .m:
            // Two decimals always, the third only when it is not zero
            let s = fixed(mm / 1000, 3, comma: comma)
            return s.hasSuffix("0") ? String(s.dropLast()) : s
        case .cm: return plain(mm / 10, places: 1, comma: comma)
        case .mm: return plain(mm, places: 0, comma: comma)
        case .ft:
            let all = Int((abs(mm) / inch * 16 + 1e-7).rounded(.toNearestOrAwayFromZero)), sign = mm < 0 && all > 0 ? "−" : ""
            var part = all % 16, of = 16
            while part > 0, part % 2 == 0 { part /= 2; of /= 2 }
            let inches = all / 16 % 12, feet = all / 16 / 12, fraction = part == 0 ? "" : "\(part)/\(of)"
            let i = inches == 0 && part > 0 ? fraction : "\(inches)" + (part > 0 ? " " + fraction : "")
            return sign + (feet == 0 ? "\(i)″" : inches == 0 && part == 0 ? "\(feet)′" : "\(feet)′ \(i)″")
        }
    }
    public static func area(_ mm2: Double, _ unit: LengthUnit, comma: Bool = hasComma) -> String { areaNumber(mm2, unit, comma: comma) + " " + unit.areaName }
    public static func areaNumber(_ mm2: Double, _ unit: LengthUnit, comma: Bool = hasComma) -> String {
        guard mm2.isFinite else { return "?" }
        return unit == .ft ? fixed(mm2 / (foot * foot), 1, comma: comma) : fixed(mm2 / 1e6, 2, comma: comma)
    }

    // MARK: Reading

    /// `3.5`, `3,5 m`, `350 cm`, `3500 mm`, `12' 6 1/2"`, `12 ft 6 in`, `6"`. A bare number has the unit of the plan.
    public static func read(_ text: String, _ unit: LengthUnit, in range: ClosedRange<Double>, comma: Bool = hasComma) -> Typed<Double> {
        let r = read(text, unit, comma: comma)
        if case .value(let v) = r {
            let g = Grid.round(v)
            // What is shown for the ends of the range is taken as well
            let near = unit == .ft ? inch / 32 + 0.001 : 0.01
            if g < range.lowerBound - near || g > range.upperBound + near { return .bad("Write \(Self.text(range.lowerBound, unit, comma: comma)) to \(Self.text(range.upperBound, unit, comma: comma)).") }
            return .value(min(range.upperBound, max(range.lowerBound, g)))
        }
        return r
    }
    public static func read(_ text: String, _ unit: LengthUnit, comma: Bool = hasComma) -> Typed<Double> {
        var t = text.lowercased().replacingOccurrences(of: "′", with: "'").replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "″", with: "\"").replacingOccurrences(of: "”", with: "\"").replacingOccurrences(of: "''", with: "\"")
        t = t.replacingOccurrences(of: "\u{a0}", with: " ").trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return .empty }
        guard t.count <= 40 else { return .bad("Write a length.") }
        for (word, size) in [("mm", 1.0), ("cm", 10.0), ("m", 1000.0)] where t.hasSuffix(word) { return decimal(String(t.dropLast(word.count)), comma: comma).times(size) }
        for (word, sign) in [("feet", "'"), ("foot", "'"), ("ft", "'"), ("inches", "\""), ("inch", "\""), ("in", "\"")] { t = t.replacingOccurrences(of: word, with: sign) }
        let hasMarks = t.contains("'") || t.contains("\"")
        if !hasMarks, unit != .ft { return decimal(t, comma: comma).times(unit == .m ? 1000 : unit == .cm ? 10 : 1) }
        // Feet, then inches with a fraction
        var feet = 0.0, rest = t
        if let i = t.firstIndex(of: "'") {
            switch decimal(String(t[..<i]), comma: comma) { case .value(let v): feet = v; case .bad(let w): return .bad(w); case .empty: return .bad("Write it like 12' 6 1/2\".") }
            rest = String(t[t.index(after: i)...]).trimmingCharacters(in: .whitespaces)
            if rest.isEmpty { return .value(feet * foot) }
        } else if !hasMarks { return decimal(t, comma: comma).times(foot) }
        if rest.hasSuffix("\"") { rest.removeLast() }
        let words = rest.split(whereSeparator: \.isWhitespace).map(String.init)
        guard (1...2).contains(words.count) else { return .bad("Write it like 12' 6 1/2\".") }
        var inches = 0.0
        for (i, w) in words.enumerated() {
            if w.contains("/") {
                let p = w.split(separator: "/", omittingEmptySubsequences: false)
                guard i == words.count - 1, p.count == 2, let n = whole(p[0]), let d = whole(p[1]), d > 0, n < d else { return .bad("Write it like 12' 6 1/2\".") }
                inches += Double(n) / Double(d)
            } else {
                guard i == 0 else { return .bad("Write it like 12' 6 1/2\".") }
                switch decimal(w, comma: comma) { case .value(let v): inches += v; case .bad(let why): return .bad(why); case .empty: return .bad("Write a length.") }
            }
        }
        return .value(feet * foot + inches * inch)
    }
    private static func whole(_ s: some StringProtocol) -> Int? { s.count <= 5 && !s.isEmpty && s.allSatisfy { $0.isASCII && $0.isNumber } ? Int(s) : nil }
    /// A point or a comma is the decimal sign. With exactly three digits after it, only the sign of this Mac is.
    public static func decimal(_ text: String, comma: Bool = hasComma) -> Typed<Double> {
        let t = text.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return .empty }
        guard t.count <= 20, t.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == "." || $0 == ",") }), t.contains(where: \.isNumber) else { return .bad("Write a length, like 3\(comma ? "," : ".")5.") }
        let parts = t.split(omittingEmptySubsequences: false) { $0 == "." || $0 == "," }
        guard parts.count <= 2 else { return .bad("Write it without marks for thousands.") }
        if parts.count == 2, parts[1].count == 3, (1...3).contains(parts[0].count), parts[0].contains(where: { $0 != "0" }), t.contains(",") != comma {
            return .bad("Two readings. Write \(parts[0])\(parts[1]) or \(parts[0])\(comma ? "," : ".")\(parts[1]).")
        }
        guard let v = Double(t.replacingOccurrences(of: ",", with: ".")), v.isFinite else { return .bad("Write a length.") }
        return .value(v)
    }
}
private extension Typed<Double> {
    func times(_ k: Double) -> Typed<Double> { if case .value(let v) = self { .value((v * k * 1e6).rounded() / 1e6) } else { self } }
}
