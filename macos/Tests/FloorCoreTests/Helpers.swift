import Foundation
@testable import FloorCore

/// The same numbers every time.
struct Dice: RandomNumberGenerator {
    var state: UInt64
    init(_ seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 &+ 0x1234567 }
    mutating func next() -> UInt64 { state ^= state << 13; state ^= state >> 7; state ^= state << 17; return state }
}
/// A floor from middle lines: (x1, y1, x2, y2, thickness).
func floor(_ lines: [(Double, Double, Double, Double, Double)], columns: [Thing] = []) -> Floor {
    var f = Floor(id: 1, name: "Test")
    f.walls = lines.enumerated().map { Wall(id: $0 + 10, V($1.0, $1.1), V($1.2, $1.3), thickness: $1.4) }
    f.things = columns
    return f
}
/// A closed way of walls.
func ring(_ p: [(Double, Double)], _ t: Double = 200) -> [(Double, Double, Double, Double, Double)] {
    p.indices.map { let q = p[($0 + 1) % p.count]; return (p[$0].0, p[$0].1, q.0, q.1, t) }
}
func near(_ a: Double, _ b: Double, _ by: Double = 0.01) -> Bool { abs(a - b) <= by }

/// The second way to find areas. It shares nothing with `Arrange`: the plan is cut into strips between all heights where anything begins, ends or crosses.
/// In a strip everything is straight, so the length in its middle times its height is exact.
enum Strips {
    /// What is covered, and what is free between the first and the last covered place of each strip.
    static func areas(_ all: [[V]]) -> (covered: Double, between: Double) {
        let edges = all.flatMap { p in p.indices.map { (p[$0], p[($0 + 1) % p.count]) } }
        var ys = Set(all.flatMap { $0.map(\.y) })
        for i in edges.indices { for j in 0..<i {
            let (a, b) = edges[i], (c, d) = edges[j], k = (b.x - a.x) * (d.y - c.y) - (b.y - a.y) * (d.x - c.x)
            guard k != 0 else { continue }
            let t = ((c.x - a.x) * (d.y - c.y) - (c.y - a.y) * (d.x - c.x)) / k, s = ((c.x - a.x) * (b.y - a.y) - (c.y - a.y) * (b.x - a.x)) / k
            if t >= 0, t <= 1, s >= 0, s <= 1 { ys.insert(a.y + (b.y - a.y) * t) }
        } }
        let y = ys.sorted()
        var covered = 0.0, between = 0.0
        for i in 1..<y.count where y[i] - y[i - 1] > 1e-9 {
            let m = (y[i] + y[i - 1]) / 2, h = y[i] - y[i - 1]
            var spans: [(Double, Double)] = []
            for p in all {
                var x: [Double] = []
                for k in p.indices { let a = p[k], b = p[(k + 1) % p.count]; if (a.y > m) != (b.y > m) { x.append(a.x + (b.x - a.x) * (m - a.y) / (b.y - a.y)) } }
                x.sort()
                for k in stride(from: 0, to: x.count - 1, by: 2) { spans.append((x[k], x[k + 1])) }
            }
            spans.sort { $0.0 < $1.0 }
            var end = spans.first?.0 ?? 0, full = 0.0, free = 0.0
            for s in spans { if s.0 > end { free += s.0 - end; end = s.0 }; if s.1 > end { full += s.1 - end; end = s.1 } }
            covered += full * h
            between += free * h
        }
        return (covered, between)
    }
}
/// The third, rough way: floods a raster from a point and counts. The raster is filled once for a plan, row by row.
struct Raster {
    let step: Double
    private let box: CGRect, w: Int, h: Int, full: [Bool]
    init(_ all: [[V]], step: Double) {
        self.step = step
        box = Geo.box(all.joined())
        w = Int(box.width / step) + 1
        h = Int(box.height / step) + 1
        var full = [Bool](repeating: false, count: w * h)
        for o in all {
            let c = Geo.box(o)
            for j in max(0, Int((c.minY - box.minY) / step))...min(h - 1, Int((c.maxY - box.minY) / step)) {
                let y = box.minY + (Double(j) + 0.5) * step
                var x: [Double] = []
                for k in o.indices { let a = o[k], b = o[(k + 1) % o.count]; if (a.y > y) != (b.y > y) { x.append(a.x + (b.x - a.x) * (y - a.y) / (b.y - a.y)) } }
                x.sort()
                for k in stride(from: 0, to: x.count - 1, by: 2) {
                    // Every cell whose middle lies between the two edges
                    let from = max(0, Int(((x[k] - box.minX) / step - 0.5).rounded(.up))), to = min(w - 1, Int(((x[k + 1] - box.minX) / step - 0.5).rounded(.down)))
                    if from <= to { for i in from...to { full[j * w + i] = true } }
                }
            }
        }
        self.full = full
    }
    func area(from p: V) -> Double {
        full.withUnsafeBufferPointer { full in
            var seen = [Bool](repeating: false, count: w * h), queue = [Int((p.y - box.minY) / step) * w + Int((p.x - box.minX) / step)], count = 0
            seen.withUnsafeMutableBufferPointer { seen in
                while let k = queue.popLast() {
                    guard !full[k], !seen[k] else { continue }
                    seen[k] = true
                    count += 1
                    let i = k % w, j = k / w
                    if i > 0 { queue.append(k - 1) }; if i < w - 1 { queue.append(k + 1) }; if j > 0 { queue.append(k - w) }; if j < h - 1 { queue.append(k + w) }
                }
            }
            return Double(count) * step * step
        }
    }
}
