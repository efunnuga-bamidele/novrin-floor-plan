import Foundation

/// A point in whole thousandths of a millimetre. Within 500 m of the origin every comparison of directions is exact in 64 bits.
struct P: Hashable, Comparable {
    var x, y: Int
    init(_ x: Int, _ y: Int) { self.x = x; self.y = y }
    init(_ v: V) { x = Int((v.x * 1000).rounded()); y = Int((v.y * 1000).rounded()) }
    var v: V { V(Double(x) / 1000, Double(y) / 1000) }
    static func < (a: P, b: P) -> Bool { a.x != b.x ? a.x < b.x : a.y < b.y }
    /// Positive when `c` is on the right of the way from `a` to `b`, as seen with y down.
    static func side(_ a: P, _ b: P, _ c: P) -> Int { (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x) }
}

/// Lays closed outlines on each other and finds what they cover, exactly.
struct Arrange {
    enum Failure: Error { case tooMany, noEnd }
    /// `mostWork` counts comparisons: it ends soon with a file that was made to take hours.
    static let mostCrossings = 60_000, mostRounds = 40, mostWork = 100_000_000

    /// A face without anything on it. `outer` turns to the right, `holes` to the left.
    struct Free { let outer: [P]; let holes: [[P]] }
    /// Closed areas that no outline covers.
    let free: [Free]
    /// The outlines of what is covered, islands and holes: covered is always on the right.
    let borders: [[P]]
    /// The rounds that were needed.
    let rounds: Int

    init(_ outlines: [[P]], mostWork: Int = Arrange.mostWork) throws(Failure) {
        // Edges with how often they are walked from the smaller to the larger end, less the other way
        var edges: [Edge: Int] = [:]
        for o in outlines {
            let turned = Self.twice(o) < 0 ? o.reversed() : o
            for i in turned.indices { let a = turned[i], b = turned[(i + 1) % turned.count]; if a != b { edges[Edge(a, b), default: 0] += a < b ? 1 : -1 } }
        }
        rounds = try Self.split(&edges, mostWork)
        let first = Trace(edges.filter { $0.value != 0 }.map { (from: $0.key.a, to: $0.key.b, times: $0.value) })
        let seen = first.edges.enumerated().compactMap { i, e -> (from: P, to: P, times: Int)? in
            let r = first.cover[first.face[2 * i]] != 0, l = first.cover[first.face[2 * i + 1]] != 0
            return r == l ? nil : r ? (e.from, e.to, 1) : (e.to, e.from, 1)
        }
        let second = Trace(seen)
        free = second.free()
        borders = second.covered()
    }

    struct Edge: Hashable {
        let a, b: P
        init(_ p: P, _ q: P) { if p < q { a = p; b = q } else { a = q; b = p } }
    }
    /// Twice the area, with a sign. As a floating number, since sums can be long.
    static func twice(_ p: [P]) -> Double {
        guard let o = p.first else { return 0 }
        var s = 0.0
        for i in p.indices { let a = p[i], b = p[(i + 1) % p.count]; s += Double((a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)) }
        return s
    }

    // MARK: Splitting

    private static func split(_ edges: inout [Edge: Int], _ mostWork: Int) throws(Failure) -> Int {
        var fresh = Set(edges.keys), all = 0, work = 0
        for round in 1...mostRounds {
            // Only pairs with an edge that is new since the last round can cross
            let list = edges.keys.sorted { $0.a != $1.a ? $0.a < $1.a : $0.b < $1.b }
            let isNew = list.map(fresh.contains)
            var cuts: [Int: [P]] = [:], active: [Int] = [], found = 0
            for i in list.indices {
                let e = list[i], low = min(e.a.y, e.b.y), high = max(e.a.y, e.b.y)
                var kept = 0
                work += active.count
                if work > mostWork { throw .tooMany }
                for k in active.indices {
                    let j = active[k], f = list[j]
                    if f.b.x < e.a.x { continue }
                    active[kept] = j; kept += 1
                    guard isNew[i] || isNew[j], min(f.a.y, f.b.y) <= high, max(f.a.y, f.b.y) >= low else { continue }
                    let before = found
                    meet(e, f) { p, first in cuts[first ? i : j, default: []].append(p); found += 1 }
                    if found != before, all + found > mostCrossings { throw .tooMany }
                }
                active.removeLast(active.count - kept)
                active.append(i)
            }
            // The first time every edge is led through each grid cell where something begins, ends or crosses (snap rounding).
            // After that nothing crosses, apart from rounding of the crossings themselves; the next round looks.
            if round == 1 { try Self.lead(list, &cuts, &work, mostWork) }
            if cuts.isEmpty { return round }
            all += found
            fresh = []
            for (i, points) in cuts {
                let e = list[i], n = edges.removeValue(forKey: e) ?? 0
                let d = P(e.b.x - e.a.x, e.b.y - e.a.y)
                // In the order along the edge
                func along(_ p: P) -> Double { Double(p.x - e.a.x) * Double(d.x) + Double(p.y - e.a.y) * Double(d.y) }
                let way = [e.a] + Set(points).sorted { let s = along($0), t = along($1); return s != t ? s < t : $0 < $1 } + [e.b]
                for k in 1..<way.count where way[k - 1] != way[k] {
                    let part = Edge(way[k - 1], way[k])
                    edges[part, default: 0] += way[k - 1] < way[k] ? n : -n
                    fresh.insert(part)
                }
            }
        }
        throw .noEnd
    }
    private static func lead(_ list: [Edge], _ cuts: inout [Int: [P]], _ work: inout Int, _ mostWork: Int) throws(Failure) {
        let size = 500_000
        struct Cell: Hashable { let x, y: Int }
        func cell(_ v: Int) -> Int { v >= 0 ? v / size : (v + 1) / size - 1 }
        var hot = Set<P>()
        for e in list { hot.insert(e.a); hot.insert(e.b) }
        for c in cuts.values { hot.formUnion(c) }
        var cells: [Cell: [P]] = [:]
        for p in hot { cells[Cell(x: cell(p.x), y: cell(p.y)), default: []].append(p) }
        for (i, e) in list.enumerated() {
            let dx = Double(e.b.x - e.a.x), dy = Double(e.b.y - e.a.y)
            for cx in cell(e.a.x - 1)...cell(e.b.x + 1) {
                // The part of the edge in this column of cells
                var low = min(e.a.y, e.b.y), high = max(e.a.y, e.b.y)
                if dx > 0 {
                    let y0 = Double(e.a.y) + dy * min(1, max(0, Double(cx * size - e.a.x) / dx)), y1 = Double(e.a.y) + dy * min(1, max(0, Double((cx + 1) * size - e.a.x) / dx))
                    low = max(low, Int(min(y0, y1)) - 2); high = min(high, Int(max(y0, y1)) + 2)
                }
                guard low <= high else { continue }
                for cy in cell(low - 1)...cell(high + 1) {
                    let here = cells[Cell(x: cx, y: cy)] ?? []
                    work += here.count + 1
                    if work > mostWork { throw .tooMany }
                    for p in here where p != e.a && p != e.b && passes(e, p) { cuts[i, default: []].append(p) }
                }
            }
        }
    }
    /// Whether the edge goes through the grid cell around `p`: half a step to each side, with the lower borders but without the upper ones. Exact.
    private static func passes(_ e: Edge, _ p: P) -> Bool {
        guard p.x >= e.a.x, p.x <= e.b.x, p.y >= min(e.a.y, e.b.y), p.y <= max(e.a.y, e.b.y) else { return false }
        let dx = e.b.x - e.a.x, dy = e.b.y - e.a.y, middle = 2 * (dx * (p.y - e.a.y) - dy * (p.x - e.a.x)), corner = abs(dx) + abs(dy)
        // The sides of the four corners lie between middle − corner and middle + corner
        if abs(middle) < corner { return true }
        // It touches a corner only: that has to be the lower one, x − ½ and y − ½
        return abs(middle) == corner && middle - dx + dy == 0
    }
    /// Tells where each of the two edges has to be split.
    private static func meet(_ e: Edge, _ f: Edge, _ cut: (P, Bool) -> Void) {
        let c = P.side(e.a, e.b, f.a), d = P.side(e.a, e.b, f.b)
        if c > 0 && d > 0 || c < 0 && d < 0 { return }
        let a = P.side(f.a, f.b, e.a), b = P.side(f.a, f.b, e.b)
        if a > 0 && b > 0 || a < 0 && b < 0 { return }
        func within(_ p: P, _ e: Edge) -> Bool { p != e.a && p != e.b && p.x >= e.a.x && p.x <= e.b.x && p.y >= min(e.a.y, e.b.y) && p.y <= max(e.a.y, e.b.y) }
        if c == 0, within(f.a, e) { cut(f.a, true) }
        if d == 0, within(f.b, e) { cut(f.b, true) }
        if a == 0, within(e.a, f) { cut(e.a, false) }
        if b == 0, within(e.b, f) { cut(e.b, false) }
        guard c != 0, d != 0, a != 0, b != 0 else { return }
        let t = Double(a) / (Double(a) - Double(b))
        let p = P(e.a.x + Int((Double(e.b.x - e.a.x) * t + 0.5).rounded(.down)), e.a.y + Int((Double(e.b.y - e.a.y) * t + 0.5).rounded(.down)))
        if p != e.a, p != e.b { cut(p, true) }
        if p != f.a, p != f.b { cut(p, false) }
    }

    // MARK: Faces

    /// Walks around the faces between edges that no longer cross. Half edge 2i goes along edge i, 2i + 1 back; the face of a half edge is on its right.
    private struct Trace {
        let edges: [(from: P, to: P, times: Int)]
        private(set) var face: [Int]
        /// One closed way for each face side, its double area, and the part of the drawing it belongs to
        private(set) var ways: [[P]] = []
        private(set) var twice: [Double] = []
        private var part: [Int] = []
        /// How many outlines cover the face on the right of a way
        private(set) var cover: [Int] = []
        /// For the outside way of a part: the way that lies around it, or nil
        private(set) var around: [Int?] = []

        init(_ edges: [(from: P, to: P, times: Int)]) {
            self.edges = edges
            func start(_ h: Int) -> P { h & 1 == 0 ? edges[h / 2].from : edges[h / 2].to }
            func end(_ h: Int) -> P { start(h ^ 1) }
            var leaving: [P: [Int]] = [:]
            for h in 0..<edges.count * 2 { leaving[start(h), default: []].append(h) }
            // Around each point by direction, turning to the right as seen
            func half(_ d: P) -> Int { d.y > 0 || d.y == 0 && d.x > 0 ? 0 : 1 }
            var next = [Int](repeating: 0, count: edges.count * 2)
            for (p, all) in leaving {
                let sorted = all.map { h -> (Int, P) in let q = end(h); return (h, P(q.x - p.x, q.y - p.y)) }.sorted { a, b in
                    let s = half(a.1), t = half(b.1)
                    if s != t { return s < t }
                    return a.1.x * b.1.y - a.1.y * b.1.x > 0
                }
                // Arriving here, the way goes on with the edge that is next to the one it came by
                for (i, (h, _)) in sorted.enumerated() { next[h ^ 1] = sorted[(i + sorted.count - 1) % sorted.count].0 }
            }
            face = [Int](repeating: -1, count: edges.count * 2)
            for h in face.indices where face[h] < 0 {
                var way: [P] = [], k = h
                while face[k] < 0 { face[k] = ways.count; way.append(start(k)); k = next[k] }
                ways.append(way)
                twice.append(Arrange.twice(way))
            }
            // Parts that hang together, and the cover relative to one of their faces
            part = [Int](repeating: -1, count: ways.count)
            cover = [Int](repeating: 0, count: ways.count)
            around = [Int?](repeating: nil, count: ways.count)
            var beside: [[(Int, Int)]] = Array(repeating: [], count: ways.count), at: [P: Int] = [:]
            for (i, e) in edges.enumerated() {
                let r = face[2 * i], l = face[2 * i + 1]
                beside[r].append((l, -e.times)); beside[l].append((r, e.times))
                // Faces that touch only in a point hang together too
                for (p, f) in [(e.from, r), (e.to, r)] { if at[p] == nil { at[p] = f } }
            }
            var sameAs = Array(ways.indices)
            func root(_ i: Int) -> Int { var i = i; while sameAs[i] != i { sameAs[i] = sameAs[sameAs[i]]; i = sameAs[i] }; return i }
            for (i, w) in ways.enumerated() { for p in w { if let f = at[p] { sameAs[root(i)] = root(f) } }; for (o, _) in beside[i] { sameAs[root(i)] = root(o) } }
            for i in ways.indices { part[i] = root(i) }
            // The outside way of a part is the one with negative area
            var outside: [Int: Int] = [:]
            for i in ways.indices where twice[i] < 0 { if let o = outside[part[i]], twice[o] <= twice[i] { continue }; outside[part[i]] = i }
            for i in ways.indices where outside[part[i]] == nil { outside[part[i]] = i }
            var known = [Bool](repeating: false, count: ways.count)
            func spread(from i: Int) {
                var queue = [i]
                known[i] = true
                while let f = queue.popLast() { for (g, n) in beside[f] where !known[g] { cover[g] = cover[f] + n; known[g] = true; queue.append(g) } }
            }
            // Which part lies in which face of another one: the smallest face around it
            let inner = ways.indices.filter { twice[$0] > 0 }.sorted { twice[$0] < twice[$1] }
            let boxes = ways.map { w -> (Int, Int, Int, Int) in (w.lazy.map(\.x).min()!, w.lazy.map(\.x).max()!, w.lazy.map(\.y).min()!, w.lazy.map(\.y).max()!) }
            for (p, o) in outside {
                let q = ways[o].min()!
                around[o] = inner.first { i in part[i] != p && boxes[i].0 < q.x && q.x < boxes[i].1 && boxes[i].2 <= q.y && q.y <= boxes[i].3 && Self.contains(ways[i], q) }
            }
            // From the outside in
            func settle(_ o: Int) {
                guard !known[o] else { return }
                if let a = around[o] { settle(outside[part[a]]!); cover[o] = cover[a] }
                spread(from: o)
            }
            for o in outside.values { settle(o) }
        }
        /// Exact; `q` is never on the way.
        private static func contains(_ w: [P], _ q: P) -> Bool {
            var inside = false
            for i in w.indices {
                let a = w[i], b = w[(i + 1) % w.count]
                guard (a.y > q.y) != (b.y > q.y) else { continue }
                let s = P.side(a, b, q)
                if b.y > a.y ? s > 0 : s < 0 { inside.toggle() }
            }
            return inside
        }
        func free() -> [Free] {
            var holes: [Int: [[P]]] = [:]
            for i in ways.indices { if let a = around[i] { holes[a, default: []].append(ways[i]) } }
            return ways.indices.filter { twice[$0] > 0 && cover[$0] == 0 }.map { Free(outer: ways[$0], holes: holes[$0] ?? []) }
        }
        func covered() -> [[P]] { ways.indices.filter { cover[$0] != 0 }.map { ways[$0] } }
    }
}
