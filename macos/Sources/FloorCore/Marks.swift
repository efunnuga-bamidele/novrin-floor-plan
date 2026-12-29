import CoreGraphics
import Foundation

public enum Layer: String, CaseIterable, Sendable {
    case walls, doors, windows, things, electric, rooms, dimensions, texts
}
/// One line, arc or text of the drawing. Screen, paper and DXF are made from the same ones.
public struct Mark: Sendable {
    public enum Shape: Sendable {
        case line([V], closed: Bool)
        /// From `start`, clockwise as seen, in degrees
        case arc(V, radius: Double, start: Double, sweep: Double)
        /// `at` is on the base line. `height` is that of capital letters.
        case text(String, at: V, height: Double, angle: Double, side: Letters.Side)
    }
    public let layer: Layer
    public let shape: Shape
    public var isDashed = false
}

extension Floor {
    /// A door, window or opening as lines.
    func marks(_ o: Opening) -> [Mark] {
        guard let w = wall(o.wall), let h = hole(o) else { return [] }
        let layer = o.kind == .window ? Layer.windows : .doors, u = w.along, n = u.right, t = w.thickness / 2
        func line(_ p: V...) -> Mark { Mark(layer: layer, shape: .line(p, closed: false)) }
        var all = [line(h[0], h[3]), line(h[1], h[2])]
        switch o.kind {
        case .window: all += [line(h[0], h[1]), line(h[3], h[2])] + [-0.12, 0.12].map { k in let v = n * (w.thickness * k); return line(w.point(o.at - o.width / 2) + v, w.point(o.at + o.width / 2) + v) }
        case .opening: for (p, q) in [(h[0], h[1]), (h[3], h[2])] { var m = line(p, q); m.isDashed = true; all.append(m) }
        case .sliding:
            // The leaf runs in front of the wall, towards the hinge
            let s = Double(o.side), y = n * (s * (t + 25)), way = o.hinge == .a ? u : -u, m = w.point(o.at), x = way * (o.width / 2), k = n * 20
            all.append(Mark(layer: layer, shape: .line([m - x + y - k, m + x + y - k, m + x + y + k, m - x + y + k], closed: true)))
            let a = m - way * (o.width * 0.3) + n * (s * (t + 110)), b = m + way * (o.width * 0.3) + n * (s * (t + 110))
            all += [line(a, b), line(b - way * 70 + n * 35, b, b - way * 70 - n * 35)]
        case .door, .double:
            let s = Double(o.side)
            func leaf(_ e: End, _ width: Double) {
                let hinge = w.point(o.at + (e == .a ? -o.width / 2 : o.width / 2)) + n * (s * t), shut = e == .a ? u : -u, out = n * s, thick = min(40, width * 0.1)
                all.append(Mark(layer: layer, shape: .line([hinge, hinge + out * width, hinge + out * width + shut * thick, hinge + shut * thick], closed: true)))
                // Clockwise from the one direction to the other
                let from = shut.cross(out) > 0 ? shut : out
                all.append(Mark(layer: layer, shape: .arc(hinge, radius: width, start: from.degrees, sweep: 90)))
            }
            if o.kind == .double { leaf(.a, o.width / 2); leaf(.b, o.width / 2) } else { leaf(o.hinge, o.width) }
        }
        return all
    }
    /// The lines of a dimension, and its text. `letter`: height of capitals.
    func marks(_ d: Dimension, _ shape: FloorShape, _ unit: LengthUnit, letter: Double) -> [Mark] {
        guard let m = measure(d, shape) else { return [] }
        var u = (m.lineTo - m.lineFrom).unit
        if u == .zero { u = V(1, 0) }
        let tick = (u + u.right).unit * (letter * 0.55), text = Lengths.text(m.length, unit)
        func line(_ p: V, _ q: V) -> Mark { Mark(layer: .dimensions, shape: .line([p, q], closed: false)) }
        var all = [line(m.lineFrom - u * (letter * 0.5), m.lineTo + u * (letter * 0.5)), line(m.lineFrom - tick, m.lineFrom + tick), line(m.lineTo - tick, m.lineTo + tick)]
        for (p, q) in [(m.from, m.lineFrom), (m.to, m.lineTo)] where p.distance(q) > letter { let v = (q - p).unit; all.append(line(p + v * (letter * 0.4), q + v * (letter * 0.5))) }
        // Readable from below or from the right
        var a = u.degrees
        if a > 89.999 && a < 269.999 { a = Angle.whole(a + 180) }
        let up = -V.direction(a).right
        all.append(Mark(layer: .dimensions, shape: .text(text, at: (m.lineFrom + m.lineTo) * 0.5 + up * (letter * 0.4), height: letter, angle: a, side: .centre)))
        return all
    }
    func marks(_ n: Note) -> [Mark] {
        let down = V.direction(n.angle).right
        return n.text.split(separator: "\n", omittingEmptySubsequences: false).enumerated().filter { !$1.isEmpty }.map { i, s in Mark(layer: .texts, shape: .text(String(s), at: n.at + down * (Double(i) * n.size * 1.7), height: n.size, angle: n.angle, side: .left)) }
    }
    func marks(_ t: Thing) -> [Mark] { Symbol.of(t).lines.map { Mark(layer: t.isElectric ? .electric : .things, shape: .line($0.points.map(t.place), closed: $0.isClosed)) } }

    /// The body of the walls without the holes for doors and windows.
    func cutBorders(_ shape: FloorShape) -> [[V]] {
        var all = shape.fills + things.filter(\.isColumn).map(\.footprint)
        for w in walls {
            let holes = openings.filter { $0.wall == w.id }.map { ($0.at - $0.width / 2, $0.at + $0.width / 2) }
            for half in shape.halves(w) { for r in Space.without(holes, from: -.infinity, to: .infinity) { let p = Space.clip(half, from: w.a, along: w.along, r.0, r.1).map(\.onGrid); if p.count > 2 { all.append(p) } } }
        }
        return FloorShape.union(all) ?? shape.borders
    }
}
extension FloorShape {
    /// The two sides of a wall, each a shape with four corners that is never hollow.
    func halves(_ w: Wall) -> [[V]] { guard let o = walls[w.id]?.outline else { return [] }; return [[o[0], o[1], o[2], o[3]], [o[3], o[4], o[5], o[0]]] }
    static func union(_ all: [[V]]) -> [[V]]? { (try? Arrange(all.map { $0.map(P.init) })).map { $0.borders.map { simple($0.map(\.v)) }.filter { $0.count > 2 } } }
}
