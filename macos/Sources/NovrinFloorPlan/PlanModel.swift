import FloorCore
import Foundation
import Observation

/// Foundation has a type with this name.
typealias Dimension = FloorCore.Dimension

/// What a click on the plan does.
enum Tool: Hashable {
    case select, wall, room, opening(Opening.Kind), thing(String), dimension, note, scale, picture
    var isElectric: Bool { if case .thing(let k) = self { Library.kind(k)?.group == .electric } else { false } }
}

/// One open plan and what is being done to it. The window only shows this and passes on clicks and keys.
@MainActor @Observable final class PlanModel {
    enum Page: String, CaseIterable { case plan = "Plan", space = "3D", rooms = "Rooms", print = "Print" }
    enum Tab: String, CaseIterable { case selected = "Selected", plan = "Plan", checks = "Checks" }
    enum Field: Hashable { case name, text, size }

    private(set) var project: Project
    /// Outlines, rooms and areas of each floor; always belongs to `project`.
    private(set) var shapes: [Int: FloorShape]
    /// Changes with every change of the project.
    private(set) var revision = 0
    private(set) var findings: [Finding] = []
    /// The findings belong to the project as it is now.
    private(set) var isChecked = false
    /// The first page with the templates.
    private(set) var showsStart = false
    var page = Page.plan { didSet { if page != oldValue { drop(); tool = .select; if page != .plan, tab == .selected { tab = .plan } } } }
    var tab = Tab.selected
    var tool = Tool.select {
        didSet {
            guard tool != oldValue else { return }
            drop()
            if tool != .select { picked = []; endStep() }
            // What is being placed must be seen
            if case .thing = tool { if tool.isElectric { showsElectric = true } else { showsThings = true } }
            if tool == .dimension { showsDimensions = true }
        }
    }
    /// Asks the window to put the keyboard there.
    var wants: Field?
    /// One line about the last thing that happened.
    private(set) var said = ""
    /// The plan follows the look of the Mac.
    var isLight = false

    private(set) var floorID: Int
    private(set) var picked: Set<Int> = []
    // Layers on the screen
    var showsThings = true
    var showsElectric = true
    var showsDimensions = true
    var showsBelow = true
    /// The 3D page.
    var walks = false
    var showsAllFloors = false
    var snaps = true
    /// For the next wall.
    var thickness = 120.0
    var outerThickness = 300.0
    var usesOuter = false
    var wallThickness: Double { get { usesOuter ? outerThickness : thickness } set { if usesOuter { outerThickness = newValue } else { thickness = newValue } } }
    /// Two points of the picture whose real distance is asked for.
    struct Span: Identifiable { let a, b: V; var id: String { "\(a) \(b)" } }
    var span: Span?
    /// Which end of the wall moves when a length is typed.
    var moving = End.b
    var paper: PaperOptions

    /// How it would be if the mouse were let go now.
    struct Draft { let title: String; var project: Project; var shapes: [Int: FloorShape] }
    private(set) var draft: Draft?

    var onChange: () -> Void = {}

    init(_ project: Project, showsStart: Bool = false) {
        self.project = project
        self.showsStart = showsStart
        shapes = project.shapes()
        floorID = project.floors[0].id
        opened = project
        paper = PaperOptions()
        paper.paper = Locale.current.measurementSystem == .us ? .letter : .a4
        paper.scale = Paper.best(project, shapes, paper)
        if project.unit == .ft { thickness = 114.3; outerThickness = 254 }
        check(soon: false)
    }

    // MARK: What is seen

    var shown: Project { draft?.project ?? project }
    var floor: Floor { shown.floor(floorID) ?? shown.floors[0] }
    var shape: FloorShape { let s = draft?.shapes ?? shapes; return s[floorID] ?? FloorShape(floor) }
    var below: (Floor, FloorShape)? {
        guard showsBelow, let i = project.index(floorID), i > 0 else { return nil }
        let f = project.floors[i - 1]
        return shapes[f.id].map { (f, $0) }
    }
    func text(_ mm: Double) -> String { Lengths.text(mm, project.unit) }

    // MARK: Changing, undo

    private struct Step { let title: String; let project: Project; let picked: Set<Int>, floor: Int }
    private var undos: [Step] = []
    private var redos: [Step] = []
    private var lastKey: String?
    /// The shapes of the plan before the step that goes on.
    private var lastShapes: [Int: FloorShape] = [:]
    private(set) var opened: Project
    var undoTitle: String? { undos.last?.title }
    var redoTitle: String? { redos.last?.title }
    static let steps = 200

    /// The only way the project changes. Changes with the same `key` one after another are one step for undo.
    /// What is not possible is refused as a whole; then the words say why.
    @discardableResult func attempt(_ title: String, key: String? = nil, isWhole: Bool = false, _ change: (inout Project) throws -> Void) -> String? {
        // While typing goes on, each key press counts from how it was before: “2” on the way to “24” must not leave its marks
        let goesOn = key != nil && key == lastKey && !undos.isEmpty, base = goesOn ? undos.last!.project : project
        var new = base, s = goesOn ? lastShapes : shapes
        do { try change(&new) } catch { let why = (error as? Refusal)?.text ?? (error as? Trouble)?.text ?? error.localizedDescription; said = "Not changed. \(why)"; return why }
        // A plan that is taken over as a whole has its names in their places; the one before says nothing about them
        if isWhole { s = [:] }
        let words = new.settle(from: isWhole ? nil : base, shapes: &s)
        if let p = new.problem { said = "Not changed. \(p)"; return p }
        guard new != project else { return nil }
        if goesOn, base == new {
            // Typed back to what it was: no step is left
            undos.removeLast()
            lastKey = nil
        } else {
            if !goesOn { push(title); lastShapes = shapes }
            lastKey = key
        }
        redos = []
        said = words.joined(separator: " ")
        set(new, s)
        return nil
    }
    @discardableResult func perform(_ title: String, key: String? = nil, _ change: (inout Project) throws -> Void) -> Bool { attempt(title, key: key, change) == nil }
    /// A change of the floor that is shown.
    @discardableResult func edit(_ title: String, key: String? = nil, _ change: (inout Floor) throws -> Void) -> String? {
        let id = floorID
        return attempt(title, key: key) { p in if let i = p.index(id) { try change(&p.floors[i]) } }
    }
    private func push(_ title: String) {
        undos.append(Step(title: title, project: project, picked: picked, floor: floorID))
        if undos.count > Self.steps { undos.removeFirst() }
    }
    private func set(_ new: Project, _ s: [Int: FloorShape]) {
        let place = project.index(floorID) ?? 0
        project = new
        shapes = s
        revision += 1
        showsStart = false
        draft = nil
        if new.floor(floorID) == nil { floorID = new.floors[min(max(0, place - 1), new.floors.count - 1)].id }
        if let f = paper.floor, new.floor(f) == nil { paper.floor = nil }
        keepPicks()
        check(soon: true)
        onChange()
    }
    private func keepPicks() {
        guard !picked.isEmpty else { return }
        let f = floor, there = Set(f.ids).subtracting(f.rooms.lazy.filter(\.isAsleep).map(\.id)), left = picked.intersection(there)
        if left != picked { picked = left }
    }
    func undo() { step(back: true) }
    func redo() { step(back: false) }
    private func step(back: Bool) {
        if draft != nil { return drop() }
        guard let s = back ? undos.popLast() : redos.popLast() else { return }
        let here = Step(title: s.title, project: project, picked: picked, floor: floorID)
        if back { redos.append(here) } else { undos.append(here) }
        lastKey = nil
        let known = s.project.shapes(like: project, shapes)
        set(s.project, known)
        if project.floor(s.floor) != nil { floorID = s.floor }
        picked = s.picked
        keepPicks()
        said = "\(back ? "Undone" : "Done again"): \(s.title)"
    }
    var canGoBack: Bool { opened != project }
    func goBackToOpened() { let o = opened; attempt("Go back to how it was opened", isWhole: true) { $0 = o } }
    /// After a new version was read from the file.
    func replace(_ p: Project) { attempt("Read the file again", isWhole: true) { $0 = p }; opened = p }
    func say(_ s: String) { said = s }
    /// The next change is a step of its own.
    func endStep() { lastKey = nil }

    /// Begins with a template. Nothing was there before, so there is nothing to undo.
    func begin(_ t: Template, _ unit: LengthUnit, date: String) {
        var p = t.make(unit)
        p.titleBlock.date = date
        guard showsStart, p.problem == nil else { return }
        project = p
        shapes = p.shapes()
        opened = p
        floorID = p.floors[0].id
        paper.scale = Paper.best(p, shapes, paper)
        if unit == .ft { thickness = 114.3; outerThickness = 254 }
        revision += 1
        showsStart = false
        if t == .empty { tool = .room; tab = .plan }
        check(soon: false)
        said = t == .empty ? "" : "This is an invented example. Change it to what you have."
    }

    // MARK: While the mouse is down

    /// Shows a change without making it. What is not possible leaves the last picture as it was.
    @discardableResult func preview(_ title: String, _ change: (inout Floor) throws -> Void) -> Bool {
        guard let i = project.index(floorID) else { return false }
        var new = project, s = shapes
        do { try change(&new.floors[i]) } catch { said = (error as? Refusal)?.text ?? ""; return false }
        _ = new.settle(from: project, shapes: &s)
        if let p = new.problem { said = p; return false }
        said = ""
        draft = Draft(title: title, project: new, shapes: s)
        return true
    }
    /// The mouse is let go: what is seen is what is taken.
    func keepDraft() {
        guard let d = draft else { return }
        draft = nil
        endStep()
        perform(d.title) { $0 = d.project }
    }
    func drop() { if draft != nil { draft = nil; said = "" } }

    // MARK: Checks

    private var checking: Task<Void, Never>?
    private func check(soon: Bool) {
        isChecked = false
        checking?.cancel()
        let p = project, s = shapes
        checking = Task { [weak self] in
            if soon { try? await Task.sleep(for: .milliseconds(200)) }
            guard !Task.isCancelled else { return }
            let found = await Task.detached(priority: .userInitiated) { Checks.run(p, s) }.value
            guard !Task.isCancelled, let self else { return }
            findings = found
            isChecked = true
        }
    }
    var mistakes: Int { findings.filter { $0.kind == .mistake }.count }
    var bad: Set<Int> { Set(findings.lazy.filter { $0.kind == .mistake && $0.floor == self.floorID }.flatMap(\.ids)) }
    /// The canvas goes there.
    var goTo: V?
    func show(_ f: Finding) {
        page = .plan
        tool = .select
        show(floor: f.floor)
        pick(Set(f.ids))
        goTo = f.at
    }

    // MARK: Picking

    func pick(_ ids: Set<Int>) {
        endStep()
        picked = ids
        keepPicks()
    }
    func toggle(_ id: Int) { pick(picked.symmetricDifference([id])) }
    func pickAll() { tool = .select; let f = floor; pick(Set(f.walls.map(\.id) + (showsThings ? f.things.filter { !$0.isElectric }.map(\.id) : []) + (showsElectric ? f.things.filter(\.isElectric).map(\.id) : []) + f.openings.map(\.id) + f.notes.map(\.id) + (showsDimensions ? f.dimensions.map(\.id) : []))) }
    var one: Int? { picked.count == 1 ? picked.first : nil }
    func show(floor id: Int) {
        guard project.floor(id) != nil, id != floorID else { return }
        drop()
        endStep()
        floorID = id
        picked = []
    }
    /// Esc
    func escape() { if draft != nil { drop() } else if tool != .select { tool = .select } else { pick([]) } }

    // MARK: Changing objects

    /// Things that a person can move, copy or delete; a room is only a name.
    var canDelete: Bool { let f = floor; return picked.contains { f.room($0) == nil } }
    func delete() {
        if draft != nil { return drop() }
        let ids = picked, f = floor
        guard canDelete else { if !ids.isEmpty { said = "A room goes when one of its walls goes." }; return }
        edit("Delete \(Self.title(ids, f, shape))") { $0.delete(ids) }
    }
    var canDuplicate: Bool { let f = floor; return picked.contains { f.room($0) == nil && f.dimension($0) == nil } }
    func duplicate() {
        guard canDuplicate else { return }
        let ids = picked, id = floorID, d = V(300, 300)
        var new: Set<Int> = []
        endStep()
        if perform("Duplicate", { p in
            var n = p.nextID
            guard let i = p.index(id) else { return }
            new = p.floors[i].duplicate(ids, by: d) { defer { n += 1 }; return n }
            if new.isEmpty { throw Refusal("There is no room for a copy beside it.") }
        }) { pick(new) }
    }
    func turn(_ degrees: Double) { let ids = picked; if floor.things.contains(where: { ids.contains($0.id) }) || floor.notes.contains(where: { ids.contains($0.id) }) { edit("Turn") { f in
        if let n = f.notes.firstIndex(where: { ids == [$0.id] }) { f.notes[n].angle = Grid.round(Angle.whole(f.notes[n].angle + degrees)) } else { f.turn(ids, by: degrees) }
    } } }
    /// Space: things turn, doors open the other way.
    func flip() {
        if let id = one, let o = floor.opening(id) {
            guard o.kind != .window, o.kind != .opening else { return }
            let next: (End, Int) = o.kind == .double ? (o.hinge, -o.side) : o.hinge == .a ? (.b, o.side) : (.a, -o.side)
            change(opening: id, "How the door opens") { $0.hinge = next.0; $0.side = next.1 }
        } else { turn(90) }
    }
    func nudge(_ dx: Double, _ dy: Double, far: Bool) {
        let ids = picked, step = project.unit == .ft ? (far ? 152.4 : 25.4) : far ? 100.0 : 10
        guard !ids.isEmpty, draft == nil, ids.contains(where: { floor.room($0) == nil }) else { return }
        // Several key presses are one step, but each counts from where it is now
        nudged = nudgeKey == ids && lastKey == "nudge" ? nudged + V(dx, dy) * step : V(dx, dy) * step
        nudgeKey = ids
        let d = nudged
        // A step that was refused does not count for the next one
        if edit("Move", key: "nudge", { try $0.move(ids, by: d) }) != nil { nudged = d - V(dx, dy) * step }
    }
    @ObservationIgnored private var nudged = V.zero
    @ObservationIgnored private var nudgeKey: Set<Int> = []

    func change(wall id: Int, _ title: String, key: String? = nil, _ c: (inout Wall) -> Void) -> String? { edit(title, key: key.map { "\($0) \(id)" }) { f in if let i = f.walls.firstIndex(where: { $0.id == id }) { c(&f.walls[i]) } } }
    @discardableResult func change(opening id: Int, _ title: String, key: String? = nil, _ c: (inout Opening) -> Void) -> String? {
        edit(title, key: key.map { "\($0) \(id)" }) { f in
            guard let i = f.openings.firstIndex(where: { $0.id == id }), let w = f.wall(f.openings[i].wall) else { return }
            c(&f.openings[i])
            let half = f.openings[i].width / 2
            guard 2 * half <= w.length else { throw Refusal("The wall is only \(Lengths.text(w.length, self.project.unit)) long.") }
            f.openings[i].at = Grid.round(min(w.length - half, max(half, f.openings[i].at)))
        }
    }
    @discardableResult func change(thing id: Int, _ title: String, key: String? = nil, _ c: (inout Thing) -> Void) -> String? { edit(title, key: key.map { "\($0) \(id)" }) { f in if let i = f.things.firstIndex(where: { $0.id == id }) { c(&f.things[i]) } } }
    @discardableResult func change(room id: Int, _ title: String, key: String? = nil, _ c: (inout Room) -> Void) -> String? { edit(title, key: key.map { "\($0) \(id)" }) { f in if let i = f.rooms.firstIndex(where: { $0.id == id }) { c(&f.rooms[i]) } } }
    @discardableResult func change(note id: Int, _ title: String, key: String? = nil, _ c: (inout Note) -> Void) -> String? { edit(title, key: key.map { "\($0) \(id)" }) { f in if let i = f.notes.firstIndex(where: { $0.id == id }) { c(&f.notes[i]) } } }
    @discardableResult func change(dimension id: Int, _ title: String, key: String? = nil, _ c: (inout Dimension) -> Void) -> String? { edit(title, key: key.map { "\($0) \(id)" }) { f in if let i = f.dimensions.firstIndex(where: { $0.id == id }) { c(&f.dimensions[i]) } } }
    @discardableResult func change(underlay title: String, key: String? = nil, _ c: (inout Underlay) -> Void) -> String? { edit(title, key: key.map { "\($0) \(floorID)" }) { f in if f.underlay != nil { c(&f.underlay!) } } }

    // MARK: Adding

    @discardableResult private func add(_ title: String, _ make: (inout Floor, Int) throws -> Void) -> Int? {
        endStep()
        let id = project.nextID
        return edit(title) { try make(&$0, id) } == nil ? id : nil
    }
    @discardableResult func addWall(_ a: V, _ b: V) -> Int? {
        let t = wallThickness
        guard a.distance(b) >= Limits.wallLength.lowerBound else { return nil }
        return add("Draw wall") { $0.walls.append(Wall(id: $1, a, b, thickness: t)) }
    }
    @discardableResult func addRoom(_ p: V, _ q: V) -> Bool {
        let t = wallThickness
        guard abs(p.x - q.x) >= 100, abs(p.y - q.y) >= 100 else { said = "A room is at least 100 mm wide."; return false }
        let old = Set(floor.rooms.map(\.id)), m = V((p.x + q.x) / 2, (p.y + q.y) / 2)
        guard add("Draw room", { f, id in var n = id; f.addRoom(p, q, thickness: t) { defer { n += 1 }; return n } }) != nil else { return false }
        if let i = shape.room(at: m), let r = floor.room(of: shape.rooms[i]) { pick([r.id]); tab = .selected; if !old.contains(r.id) { wants = .name } }
        return true
    }
    @discardableResult func add(_ o: Opening) -> Int? { add("Add \(o.kind.title.lowercased())") { $0.openings.append(Opening(id: $1, wall: o.wall, kind: o.kind, at: o.at, width: o.width, height: o.height, sill: o.sill, hinge: o.hinge, side: o.side)) } }
    @discardableResult func add(_ t: Thing) -> Int? { add("Add \(Checks.title(t).lowercasedFirst)") { f, id in var n = Thing(id: id, kind: t.kind, at: t.at, angle: t.angle, width: t.width, depth: t.depth, height: t.height, z: t.z); n.isMirrored = t.isMirrored; f.things.append(n) } }
    @discardableResult func addDimension(_ a: Anchor, _ b: Anchor, place: Double) -> Int? { add("Add dimension") { $0.dimensions.append(Dimension(id: $1, from: a, to: b, place: place)) } }
    func addNote(_ p: V) {
        guard let id = add("Add text", { $0.notes.append(Note(id: $1, at: p, text: "Text")) }) else { return }
        tool = .select; pick([id]); tab = .selected; wants = .text
    }

    // MARK: Floors

    func addFloor(copyWalls: Bool) {
        var id = 0
        endStep()
        if perform("Add floor", { id = $0.addFloor(copyWalls: copyWalls) }) { show(floor: id) }
    }
    func deleteFloor() {
        let id = floorID
        guard project.floors.count > 1 else { return }
        endStep()
        perform("Delete floor “\(floor.name)”") { p in p.floors.removeAll { $0.id == id } }
    }
    func moveFloor(up: Bool) {
        let id = floorID
        endStep()
        perform("Move floor \(up ? "up" : "down")") { p in
            guard let i = p.index(id), p.floors.indices.contains(i + (up ? 1 : -1)) else { return }
            p.floors.swapAt(i, i + (up ? 1 : -1))
        }
    }

    // MARK: Underlay

    /// A new picture; it lies in the middle of `view`, about as wide.
    func setUnderlay(_ u: Underlay, middle: V) {
        var u = u
        u.at = (middle - V(Double(u.pixelsWide), Double(u.pixelsHigh)) * (u.scale / 2)).onGrid
        endStep()
        if edit("Picture under the plan", { $0.underlay = u }) == nil { tool = .scale }
    }

    // MARK: Words

    static func title(_ ids: Set<Int>, _ f: Floor, _ s: FloorShape) -> String {
        guard ids.count == 1, let id = ids.first else { return "\(ids.count) objects" }
        if f.wall(id) != nil { return "wall" }
        if let o = f.opening(id) { return o.kind.title.lowercased() }
        if let t = f.thing(id) { return Checks.title(t).lowercasedFirst }
        if f.note(id) != nil { return "text" }
        return f.dimension(id) != nil ? "dimension" : "room"
    }
}
extension String {
    /// TV board stays as it is.
    var lowercasedFirst: String { dropFirst().first?.isUppercase == true ? self : prefix(1).lowercased() + dropFirst() }
}
