#if DEBUG
import AppKit
import FloorCore
import NovrinKit
import NovrinUI

/// Invented plans for pictures, trials and tests, in folders of their own.
@MainActor enum Demo {
    static func house() -> Project {
        var p = Template.house.make(.m)
        p.titleBlock.title = "Example house"; p.titleBlock.place = "Example Street 1"; p.titleBlock.date = "2026-12-29"; p.titleBlock.number = "1"; p.titleBlock.revision = "A"
        return p
    }
    /// The flat with a few things that are wrong.
    static func wrong() -> Project {
        var p = Template.flat.make(.m), s: [Int: FloorShape] = [:]
        let f = p.floors[0], old = p
        if let d = f.openings.first(where: { $0.kind == .door }), let w = f.wall(d.wall) {
            let q = w.point(d.at) + w.along.right * (Double(d.side) * (w.thickness / 2 + 500))
            p.floors[0].things.append(Thing(id: p.nextID, kind: "armchair", at: q))
        }
        if let w = f.walls.first { p.floors[0].things.append(Thing(id: p.nextID, kind: "shelf", at: w.point(w.length / 3))) }
        _ = p.settle(from: old, shapes: &s)
        return p
    }
    /// 300 walls and 1,000 things.
    static func large() -> Project {
        var p = Project(), n = 2, shapes: [Int: FloorShape] = [:]
        func id() -> Int { defer { n += 1 }; return n }
        // 14 by 9 rooms
        for y in 0...9 { for x in 0..<14 { p.floors[0].walls.append(Wall(id: id(), V(Double(x) * 4000, Double(y) * 4000), V(Double(x + 1) * 4000, Double(y) * 4000), thickness: y % 9 == 0 ? 300 : 120)) } }
        for x in 0...14 { for y in 0..<9 where p.floors[0].walls.count < 300 { p.floors[0].walls.append(Wall(id: id(), V(Double(x) * 4000, Double(y) * 4000), V(Double(x) * 4000, Double(y + 1) * 4000), thickness: x % 14 == 0 ? 300 : 120)) } }
        for w in p.floors[0].walls where w.id % 2 == 0 { p.floors[0].openings.append(Opening(id: id(), wall: w.id, kind: w.id % 4 == 0 ? .door : .window, at: 2600, side: w.id % 3 == 0 ? 1 : -1)) }
        let kinds = ["desk", "officechair", "plant", "sofa2", "table", "chair", "cupboard", "socket", "ceilinglight"]
        for i in 0..<1000 { let r = i % 126, k = i / 126; p.floors[0].things.append(Thing(id: id(), kind: kinds[i % kinds.count], at: V(Double(r % 14) * 4000 + 800 + Double(k % 3) * 1150, Double(r / 14) * 4000 + 800 + Double(k / 3) * 1100))) }
        _ = p.settle(from: nil, shapes: &shapes)
        return p
    }

    static func runIfAsked(_ app: AppDelegate) -> Bool {
        let e = ProcessInfo.processInfo.environment
        if let path = e["NOVRIN_SELFTEST"] { SelfTest.run(app, URL(fileURLWithPath: path, isDirectory: true)); return true }
        guard e["NOVRIN_DEMO"] != nil || e["NOVRIN_SNAPSHOT"] != nil || e["NOVRIN_DATA"] != nil else { return false }
        let folder = e["NOVRIN_DATA"].map { URL(fileURLWithPath: $0, isDirectory: true) } ?? FileManager.default.temporaryDirectory.appendingPathComponent("novrin-floor-plan-demo-\(getpid())"), scene = e["NOVRIN_SCENE"] ?? ""
        app.start(folder, shows: e["NOVRIN_DATA"] != nil && e["NOVRIN_SNAPSHOT"] == nil)
        if e["NOVRIN_DEMO"] == nil, e["NOVRIN_SNAPSHOT"] == nil { return true }
        let project = switch scene { case "checks": wrong(); case "office": Template.office.make(.m); case "flat": Template.flat.make(.ft); case "empty": Template.empty.make(.m); case "large": large(); default: house() }
        let d = scene == "start" ? app.documents[0] : app.open(PlanModel(project), proposal: "Example house", shows: e["NOVRIN_SNAPSHOT"] == nil)
        if scene != "start" { app.documents.first?.window.close() }
        if let path = e["NOVRIN_SNAPSHOT"] { Task { await snapshot(d, path, e, folder); if e["NOVRIN_DATA"] == nil { try? FileManager.default.removeItem(at: folder) }; exit(0) } }
        return true
    }
    /// `NOVRIN_SCENE`: `start`, `plan`, `upper`, `wall`, `walls`, `room`, `door`, `thing`, `place`, `several`, `drag`, `checks`, `settings`, `picture`, `distance`, `space`, `all`, `walk`, `rooms`, `print`, `list`, `office`, `flat`, `empty`, `large` or `problem`;
    /// `NOVRIN_SIZE`: `1400x900` or `smallest`; `NOVRIN_LOOK`: `light` or `dark`.
    private static func snapshot(_ d: DocumentWindow, _ path: String, _ e: [String: String], _ folder: URL) async {
        let w = d.window, m = d.model
        if let look = e["NOVRIN_LOOK"] { NSApp.appearance = NSAppearance(named: look == "light" ? .aqua : .darkAqua) }
        w.setFrameAutosaveName("")
        let size = e["NOVRIN_SIZE"] == "smallest" ? [w.contentMinSize.width, w.contentMinSize.height] : (e["NOVRIN_SIZE"] ?? "1440x900").split(separator: "x").compactMap { Double($0) }
        w.setContentSize(NSSize(width: size[0], height: size[1]))
        w.alphaValue = 0
        w.ignoresMouseEvents = true
        w.orderFrontRegardless()
        d.ready()
        try? await Task.sleep(for: .seconds(0.7))
        let f = m.floor, c = d.holder.canvas
        func move(_ p: V) { if let c { c.mouseMoved(with: NSEvent.mouseEvent(with: .mouseMoved, location: c.convert(c.toView(p), to: nil), modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!) } }
        func click(_ p: V) { move(p); if let c { let e = NSEvent.mouseEvent(with: .leftMouseDown, location: c.convert(c.toView(p), to: nil), modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!; c.mouseDown(with: e); c.mouseUp(with: e) } }
        var space = false
        switch e["NOVRIN_SCENE"] {
        case "upper": m.show(floor: m.project.floors.last!.id)
        case "wall": m.pick([f.walls.first { w in !m.shape.faces(w, side: 1).isEmpty && !m.shape.faces(w, side: -1).isEmpty && w.length > 3000 && w.thickness < 200 }?.id ?? f.walls[0].id])
        case "walls": m.tool = .wall; try? await Task.sleep(for: .seconds(0.2)); let b = Geo.box(f.walls.map(\.a)); click(V(b.maxX, b.minY)); move(V(b.maxX + 1900, b.minY + 30))
        case "room": m.pick([f.rooms.first { $0.name == "Kitchen" }?.id ?? 0])
        case "door": m.pick([f.openings.first { $0.kind == .door }?.id ?? 0])
        case "thing": m.pick([f.things.first { $0.kind == "table" }?.id ?? 0])
        case "place": m.tool = .thing("piano"); try? await Task.sleep(for: .seconds(0.2)); if let r = m.shape.rooms.max(by: { $0.area < $1.area }) { let b = Geo.box(r.outer); move(V(b.minX + 1000, b.midY)) }
        case "several": m.pickAll()
        case "drag": if let r = f.walls.first(where: { $0.thickness < 200 }) { let n = r.along.right; m.pick([r.id]); m.preview("x") { try $0.move([r.id], by: n * 400) } }
        case "checks": m.tab = .checks; try? await Task.sleep(for: .seconds(0.6)); if let x = m.findings.first { m.show(x); m.tab = .checks }
        case "settings": m.tab = .plan
        case "picture", "distance":
            m.show(floor: m.project.floors[0].id)
            m.edit("x") { f in f.walls = []; f.openings = []; f.things = []; f.notes = []; f.dimensions = [] }
            let old = folder.appendingPathComponent("old.pdf"), p = house()
            var o = PaperOptions(); o.scale = 75; o.colours = false; o.roomList = false; o.floor = p.floors[0].id
            try? Paper.pdf(p, p.shapes(), o).write(to: old)
            d.takePicture(old)
            try? await Task.sleep(for: .seconds(1))
            m.tab = .plan
            if e["NOVRIN_SCENE"] == "distance" { m.span = .init(a: .zero, b: V(3500, 0)) } else { m.tool = .room; try? await Task.sleep(for: .seconds(0.2)); click(c!.centre); move(c!.centre + V(3000, 2000)) }
        case "space": m.page = .space; space = true
        case "all", "walk":
            m.show(floor: m.project.floors[e["NOVRIN_SCENE"] == "all" ? m.project.floors.count - 1 : 0].id)
            m.page = .space; space = true
            m.showsAllFloors = e["NOVRIN_SCENE"] == "all"
            m.walks = e["NOVRIN_SCENE"] == "walk"
            try? await Task.sleep(for: .seconds(0.8))
            d.spaceHolder.view?.fit()
        case "rooms": m.page = .rooms
        case "print": m.page = .print
        case "list": m.page = .print; m.paper.floor = m.project.floors[0].id
        case "problem":
            let f = folder.appendingPathComponent("Example house.nfloor")
            d.keeper.save(as: f)
            try? Data("changed".utf8).write(to: f)
            m.perform("x") { $0.titleBlock.revision = "B" }
            d.keeper.saveNow()
        default: break
        }
        try? await Task.sleep(for: .seconds(1.6))
        if space { d.spaceHolder.view?.freeze() }
        if let sheet = w.attachedSheet { write(sheet, to: path) } else { write(w, to: path) }
    }
    static func write(_ window: NSWindow, to path: String) {
        guard let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        // The ground of a sheet is drawn by the system, not by the view
        if window.sheetParent != nil, let c = NSGraphicsContext(bitmapImageRep: rep) { NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = c; window.effectiveAppearance.performAsCurrentDrawingAppearance { NSColor.windowBackgroundColor.setFill(); view.bounds.fill() }; NSGraphicsContext.restoreGraphicsState() }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
#endif
