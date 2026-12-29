import CoreGraphics
import Foundation

/// A point or a direction in millimetres, x to the right, y down.
public struct V: Hashable, Sendable {
    public var x, y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
    public init(_ p: CGPoint) { x = p.x; y = p.y }
    public static let zero = V(0, 0)
    public static func + (a: V, b: V) -> V { V(a.x + b.x, a.y + b.y) }
    public static func - (a: V, b: V) -> V { V(a.x - b.x, a.y - b.y) }
    public static func * (a: V, k: Double) -> V { V(a.x * k, a.y * k) }
    public static prefix func - (a: V) -> V { V(-a.x, -a.y) }
    public func dot(_ b: V) -> Double { x * b.x + y * b.y }
    public func cross(_ b: V) -> Double { x * b.y - y * b.x }
    public var length: Double { hypot(x, y) }
    public func distance(_ b: V) -> Double { hypot(x - b.x, y - b.y) }
    /// Length 1; a point stays zero.
    public var unit: V { let l = length; return l > 0 ? V(x / l, y / l) : .zero }
    /// A quarter turn, to the right as seen on the plan.
    public var right: V { V(-y, x) }
    /// Clockwise as seen, in degrees.
    public static func direction(_ degrees: Double) -> V {
        // Exact for the usual angles
        switch Angle.whole(degrees) {
        case 0: V(1, 0)
        case 90: V(0, 1)
        case 180: V(-1, 0)
        case 270: V(0, -1)
        case let d: V(cos(d * .pi / 180), sin(d * .pi / 180))
        }
    }
    public var degrees: Double { Angle.whole(atan2(y, x) * 180 / .pi) }
    public func turned(_ degrees: Double) -> V { let u = V.direction(degrees); return V(x * u.x - y * u.y, x * u.y + y * u.x) }
    public var point: CGPoint { CGPoint(x: x, y: y) }
    public var isFinite: Bool { x.isFinite && y.isFinite }
    /// On the grid of 0.001 mm.
    public var onGrid: V { V(Grid.round(x), Grid.round(y)) }
}
public enum Angle {
    /// From 0 to less than 360.
    public static func whole(_ d: Double) -> Double { let r = d.truncatingRemainder(dividingBy: 360); return r < 0 ? (r + 360 >= 360 ? 0 : r + 360) : r }
}
public enum Grid {
    public static let step = 0.001
    /// The nearest thousandth of a millimetre.
    public static func round(_ x: Double) -> Double { let r = (x * 1000).rounded() / 1000; return r == 0 ? 0 : r }
}

public enum Geo {
    /// Where the lines through `p` (direction `u`) and `q` (direction `v`) meet. Nil when they are nearly parallel.
    public static func meet(_ p: V, _ u: V, _ q: V, _ v: V, least: Double = 0.017) -> V? {
        let a = u.unit, b = v.unit, k = a.cross(b)
        guard abs(k) >= least else { return nil }
        return p + a * ((q - p).cross(b) / k)
    }
    /// The nearest point of the line from `a` to `b`, and how far along it is, 0 to 1.
    public static func nearest(_ p: V, _ a: V, _ b: V) -> (point: V, t: Double) {
        let d = b - a, l = d.dot(d)
        guard l > 0 else { return (a, 0) }
        let t = min(1, max(0, (p - a).dot(d) / l))
        return (a + d * t, t)
    }
    public static func distance(_ p: V, _ a: V, _ b: V) -> Double { nearest(p, a, b).point.distance(p) }
    /// Positive when the outline turns to the right as seen.
    public static func area(_ p: [V]) -> Double {
        guard let o = p.first else { return 0 }
        var s = 0.0
        for i in p.indices { s += (p[i] - o).cross(p[(i + 1) % p.count] - o) }
        return s / 2
    }
    public static func outline(_ p: [V]) -> Double { p.indices.reduce(0) { $0 + p[$1].distance(p[($1 + 1) % p.count]) } }
    public static func contains(_ p: [V], _ q: V) -> Bool {
        var inside = false, j = p.count - 1
        for i in p.indices {
            if (p[i].y > q.y) != (p[j].y > q.y), q.x < (p[j].x - p[i].x) * (q.y - p[i].y) / (p[j].y - p[i].y) + p[i].x { inside.toggle() }
            j = i
        }
        return inside
    }
    public static func box(_ p: some Sequence<V>) -> CGRect {
        var a = V(.infinity, .infinity), b = V(-.infinity, -.infinity)
        for q in p { a.x = min(a.x, q.x); a.y = min(a.y, q.y); b.x = max(b.x, q.x); b.y = max(b.y, q.y) }
        return a.x <= b.x ? CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y) : .null
    }
    static func cross(_ a: V, _ b: V, _ c: V, _ d: V) -> Bool {
        let o1 = (b - a).cross(c - a), o2 = (b - a).cross(d - a), o3 = (d - c).cross(a - c), o4 = (d - c).cross(b - c)
        return (o1 > 0) != (o2 > 0) && (o3 > 0) != (o4 > 0) && o1 != 0 && o2 != 0 && o3 != 0 && o4 != 0
    }
    /// Whether two simple outlines have area in common. Touching does not count.
    public static func overlap(_ a: [V], _ b: [V]) -> Bool {
        let x = box(a), y = box(b)
        guard a.count > 2, b.count > 2, x.minX < y.maxX, y.minX < x.maxX, x.minY < y.maxY, y.minY < x.maxY else { return false }
        for i in a.indices { for j in b.indices where cross(a[i], a[(i + 1) % a.count], b[j], b[(j + 1) % b.count]) { return true } }
        // One in the other, or both the same
        return a.contains { strictly($0, in: b) } || b.contains { strictly($0, in: a) } || contains(b, middle(a)) && contains(a, middle(a)) || contains(a, middle(b)) && contains(b, middle(b))
    }
    static func middle(_ p: [V]) -> V { p.reduce(.zero, +) * (1 / Double(p.count)) }
    private static func strictly(_ q: V, in p: [V]) -> Bool { contains(p, q) && p.indices.allSatisfy { distance(q, p[$0], p[($0 + 1) % p.count]) > 1e-6 } }
    /// A turned rectangle around its middle, beginning at the upper left when not turned.
    public static func rectangle(_ at: V, _ w: Double, _ d: Double, _ angle: Double) -> [V] {
        let u = V.direction(angle) * (w / 2), v = V.direction(angle).right * (d / 2)
        return [at - u - v, at + u - v, at + u + v, at - u + v]
    }
}
