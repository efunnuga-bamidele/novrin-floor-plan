#if DEBUG
import AppKit
import FloorCore
import PDFKit

/// `NOVRIN_SELFTEST=<empty folder>` drives the app with invented plans through its own canvas, keys, menu, fields and buttons.
/// Nothing is shown and the user's files are not touched. Exit code 0 when everything was right.
@MainActor enum SelfTest {
    private static var bad = 0, checks = 0

    static func run(_ app: AppDelegate, _ folder: URL) {
        if ProcessInfo.processInfo.environment["NOVRIN_CRASH"] != nil { Task { await crash(app, folder) }; return }
        Task { try? await Task.sleep(for: .seconds(50)); say("done within a minute", false); exit(1) }
        Task {
            await all(app, folder)
            print(bad == 0 ? "ok   all \(checks) checks" : "BAD  \(bad) of \(checks) wrong")
            exit(bad == 0 ? 0 : 1)
        }
    }
    private static func say(_ what: String, _ ok: Bool) { checks += 1; if !ok { bad += 1 }; print(ok ? "ok  " : "BAD ", what); fflush(stdout) }
    private static func expect(_ what: String, within seconds: Double = 4, _ check: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !check(), Date() < end { try? await Task.sleep(for: .milliseconds(20)) }
        say(what, check())
    }
    private static func rest(_ s: Double = 0.08) async { try? await Task.sleep(for: .seconds(s)) }

    /// A second copy of the app: makes a change, waits until it is kept, and dies.
    private static func crash(_ app: AppDelegate, _ folder: URL) async {
        app.start(folder, shows: false)
        let m = app.documents[0].model
        m.begin(.flat, .m, date: "")
        m.add(Thing(id: 0, kind: "piano", at: V(2000, 4600)))
        try? await Task.sleep(for: .seconds(3.5))
        kill(getpid(), SIGKILL)
    }
    private static func press(_ code: UInt16, _ text: String, _ flags: NSEvent.ModifierFlags = [], in w: NSWindow) async {
        if flags.contains(.command) {
            // As the keyboard makes it: only then macOS compares it with the menu as usual
            let k = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true)!
            k.flags = flags.contains(.shift) ? [.maskCommand, .maskShift] : .maskCommand
            let e = NSEvent(cgEvent: k)!
            if !w.performKeyEquivalent(with: e) { _ = NSApp.mainMenu?.performKeyEquivalent(with: e) }
            return await rest()
        }
        let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!
        NSApp.sendEvent(e)
        await rest()
    }
    /// Everything that VoiceOver finds in the window. Its buttons are pressed like VoiceOver does it.
    private static func elements(_ root: Any, _ depth: Int = 0) -> [NSObject] {
        guard depth < 60, let o = root as? NSObject else { return [] }
        return [o] + ((o.ask("accessibilityChildren") as? [Any]) ?? []).flatMap { elements($0, depth + 1) }
    }
    private static func find(_ label: String, in w: NSWindow) -> NSObject? { (w.contentView?.subviews ?? []).flatMap { elements($0) }.first { $0.ask("accessibilityLabel") as? String == label } }
    private static func push(_ label: String, in w: NSWindow) async {
        guard let b = find(label, in: w) else {
            print("     ", (w.contentView?.subviews ?? []).flatMap { elements($0) }.map { "\(type(of: $0)) \($0.ask("accessibilityLabel") as? String ?? "")" }.prefix(60))
            return say("there is a button “\(label)”", false)
        }
        _ = b.perform(NSSelectorFromString("accessibilityPerformPress"))
        await rest(0.12)
    }

    private static func all(_ app: AppDelegate, _ folder: URL) async {
        // The crash runs beside the other checks
        let crashFolder = folder.appendingPathComponent("crash"), child = Process()
        child.executableURL = Bundle.main.executableURL
        child.environment = ProcessInfo.processInfo.environment.merging(["NOVRIN_SELFTEST": crashFolder.path, "NOVRIN_CRASH": "1"]) { $1 }
        try? child.run()

        // SwiftUI makes its list of buttons only when something like VoiceOver asks
        _ = NSApp.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true as NSNumber, with: "AXEnhancedUserInterface")
        app.start(folder.appendingPathComponent("data"), shows: false)
        let d = app.documents[0], m = d.model, w = d.window
        w.setFrameAutosaveName("")
        w.setContentSize(NSSize(width: 1360, height: 850))
        w.alphaValue = 0
        // The real mouse passes over it while somebody works on this Mac
        w.ignoresMouseEvents = true
        w.orderFrontRegardless()
        w.makeKey()
        await rest(0.4)
        d.keeper.pause = 0.3

        // Start
        say("the app begins with its templates", m.showsStart && d.holder.canvas == nil)
        await push("Empty plan. Start with nothing", in: w)
        await expect("a template opens the plan, ready for a room") { !m.showsStart && d.holder.canvas?.window != nil && m.tool == .room }
        guard let c = d.holder.canvas else { return }
        d.ready()
        // The start page takes its unit from the Mac
        m.perform("Measures") { $0.unit = .m }
        m.thickness = 120
        /// Through the canvas' own mouse handling: macOS ignores made-up events in a window that is not in front
        func mouse(_ kind: NSEvent.EventType, _ p: V, clicks: Int = 1) {
            let e = NSEvent.mouseEvent(with: kind, location: c.convert(c.toView(p), to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
            switch kind { case .mouseMoved: c.mouseMoved(with: e); case .leftMouseDown: c.mouseDown(with: e); case .leftMouseUp: c.mouseUp(with: e); default: c.mouseDragged(with: e) }
        }
        func click(_ p: V, clicks: Int = 1) async { mouse(.mouseMoved, p); mouse(.leftMouseDown, p, clicks: clicks); mouse(.leftMouseUp, p, clicks: clicks); await rest() }
        func pull(_ a: V, _ b: V) async { mouse(.leftMouseDown, a); for i in 1...6 { mouse(.leftMouseDragged, a + (b - a) * (Double(i) / 6)); await rest(0.01) }; mouse(.leftMouseUp, b); await rest() }
        func type(_ s: String) async { for ch in s { await press(["x": 7, "4": 21, "3": 20, " ": 49, "w": 13, "d": 2, "m": 46, "v": 9][String(ch)] ?? 0, String(ch), in: w) } }
        let enter = { await press(36, "\r", in: w) }, undo = { await press(6, "z", .command, in: w) }
        func write(_ s: String) async { (w.firstResponder as? NSTextView)?.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0)); await rest() }
        func fields(_ v: NSView) -> [NSTextField] { (v as? NSTextField).map { [$0] } ?? [] + v.subviews.flatMap(fields) }
        func focus(_ label: String) async {
            d.holder.focus()
            await rest()
            guard let v = w.contentView, let f = fields(v).first(where: { $0.accessibilityLabel() == label }) else { print("     ", fields(w.contentView!).map { $0.accessibilityLabel() ?? "" }); return say("there is a field “\(label)”", false) }
            w.makeFirstResponder(f)
            f.currentEditor()?.selectAll(nil)
            await rest()
        }
        var areas: [Double] { m.shape.rooms.map(\.area).sorted() }
        func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1 }

        // A room by its size
        await click(V(1000, 1000)); mouse(.mouseMoved, V(3000, 2600))
        await type("4x3"); await enter()
        say("a room is 4 × 3 m inside: 12 m²", areas.count == 1 && near(areas[0], 12e6) && m.project.problem == nil)
        await expect("its name can be typed at once") { w.firstResponder is NSTextView }
        await write("Kitchen")
        say("and is there while typing", m.floor.rooms.first { !$0.isAsleep }?.name == "Kitchen")
        d.holder.focus()

        // A wall through it
        let b = Geo.box(m.shape.rooms[0].outer)
        await type("w")
        say("W takes the wall", m.tool == .wall)
        await click(V(b.minX + 2500, b.minY - 60)); await click(V(b.minX + 2500, b.maxY + 60))
        // 12 m² without 0.12 × 3 m
        say("a wall from wall to wall makes two rooms", areas.count == 2 && near(areas.reduce(0, +), 11.64e6))
        await type("v")
        guard let split = m.floor.walls.last, let kitchen = m.floor.rooms.first(where: { $0.name == "Kitchen" }) else { return say("the wall is there", false) }
        say("the larger part keeps the name", near(m.floor.area(of: kitchen.id, m.shape)?.area ?? 0, areas.last ?? 0))

        // A door in it, and the wall is moved
        await type("d"); await click(split.point(1500))
        guard let door = m.floor.openings.first else { return say("D and a click add a door", false) }
        say("D and a click add a door", door.wall == split.id && m.picked == [door.id])
        await type(" ")
        say("the space bar opens it the other way", m.floor.opening(door.id).map { $0.hinge != door.hinge || $0.side != door.side } == true)
        let before = areas
        await pull(split.point(300), split.point(300) + V(500, 0))
        let moved = m.floor.wall(split.id)!
        say("a pulled wall takes its door along, and the areas follow", near(moved.a.x - split.a.x, 500) && m.floor.opening(door.id)?.wall == split.id && near(areas.last!, before.last! + 1.5e6) && near(areas.reduce(0, +), 11.64e6))
        await undo()
        say("⌘Z takes it back", areas == before)
        await press(6, "z", [.command, .shift], in: w)
        say("⇧⌘Z does it again", near(areas.last!, before.last! + 1.5e6))

        // Measures
        await type("m")
        let r = Geo.box(m.floor.area(of: kitchen.id, m.shape)!.outer)
        await click(V(r.minX, r.minY)); await click(V(r.maxX, r.minY)); await click(V(r.midX, r.minY - 700))
        guard let dim = m.floor.dimensions.first else { return say("M and three clicks measure", false) }
        say("M and three clicks measure the inside", near(m.floor.measure(dim, m.shape)?.length ?? 0, r.width) && [dim.from, dim.to].allSatisfy { $0.id != nil })
        await type("v")
        guard let top = m.floor.walls.first(where: { w in w.id != split.id && abs(w.along.y) < 0.01 && w.a.y < b.midY }) else { return }
        await click(top.point(top.length * 0.92))
        say("a click picks the wall", m.picked == [top.id])
        await focus("Middle line"); await write("5.12")
        // 5.12 m in the middle are 5 m inside: 5 × 3 − 0.36
        say("a typed length moves the end, neighbours follow", near(m.floor.wall(top.id)!.length, 5120) && near(areas.reduce(0, +), 14.64e6) && m.project.problem == nil)
        await focus("Middle line"); await write("5,1,2")
        say("what cannot be read is not taken", near(m.floor.wall(top.id)!.length, 5120))
        d.holder.focus()
        say("the dimension follows what it holds on to", near(m.floor.measure(m.floor.dimensions[0], m.shape)?.length ?? 0, Geo.box(m.floor.area(of: kitchen.id, m.shape)!.outer).width))

        // Things
        let q = Geo.box(m.floor.area(of: kitchen.id, m.shape)!.outer), mid = V(q.midX - 300, q.midY)
        await push("Add Armchair", in: w)
        await click(mid)
        guard let chair = m.floor.things.first else { return say("a thing from the library", false) }
        say("a thing from the library stands where the click was", chair.kind == "armchair" && chair.at.distance(mid) < 120 && m.picked == [chair.id])
        await press(124, String(UnicodeScalar(NSRightArrowFunctionKey)!), [.function, .numericPad], in: w)
        await press(124, String(UnicodeScalar(NSRightArrowFunctionKey)!), [.function, .numericPad], in: w)
        say("arrow keys move by 10 mm", near(m.floor.thing(chair.id)!.at.x, chair.at.x + 20))
        await undo()
        say("and are one step for undo", m.floor.thing(chair.id)?.at == chair.at)
        await type(" ")
        say("the space bar turns it", m.floor.thing(chair.id)?.angle == Angle.whole(chair.angle + 90))
        await press(2, "d", .command, in: w)
        say("⌘D duplicates", m.floor.things.count == 2)
        await press(51, "\u{7F}", in: w)
        say("⌫ deletes the copy only", m.floor.things.map(\.id) == [chair.id])
        await click(m.floor.thing(chair.id)!.at)
        await focus("Width"); await write("95 cm")
        say("a size with its own unit", m.floor.thing(chair.id)?.width == 950)
        // Return can come before the window was drawn again, as on a busy Mac: the keys then follow each other without a pause
        func atOnce(_ all: [String], return end: Bool) async {
            guard let v = w.firstResponder as? NSTextView else { return say("a field is being typed in", false) }
            for s in all { v.selectAll(nil); v.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0)) }
            if end { NSApp.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!) }
            await rest(0.3)
        }
        await focus("Width"); await atOnce(["1.1 m"], return: true)
        say("a new size stays when Return follows at once", m.floor.thing(chair.id)?.width == 1100)
        say("and the field shows it", fields(w.contentView!).first { $0.accessibilityLabel() == "Width" }?.stringValue.hasPrefix("1.1") == true)
        await focus("Width"); await atOnce(["70 cm", "1.2 m", "95 cm"], return: true)
        say("the last of several quick ones counts", m.floor.thing(chair.id)?.width == 950)
        await focus("Width"); await atOnce(["1.3 m"], return: false); await atOnce(["95 cm"], return: true)
        say("and so does the old size, typed again", m.floor.thing(chair.id)?.width == 950)
        await focus("Width"); await atOnce(["nonsense"], return: true)
        say("what cannot be read leaves the size as it was", m.floor.thing(chair.id)?.width == 950)
        d.holder.focus()
        c.carryNew("shelf", fromTop: { let v = c.convert(c.toView(V(q.minX - 60, q.midY)), to: nil); return CGPoint(x: v.x, y: w.contentView!.bounds.height - v.y) }(), letGo: true)
        await rest()
        say("a thing is dragged from the library", m.floor.things.contains { $0.kind == "shelf" })
        // Right into the wall
        if let s = m.floor.things.last { m.change(thing: s.id, "x") { $0.at = V(q.minX - 60, q.midY) } }
        await expect("a shelf in a wall is found by itself") { m.isChecked && m.findings.contains { $0.kind == .mistake && $0.text.contains("Shelf") } }
        await undo()

        // Floors, 3D
        let ground = m.floorID
        m.addFloor(copyWalls: true)
        say("a floor above with the same walls", m.project.floors.count == 2 && m.floorID != ground && m.below?.0.id == ground && areas.count == 2)
        await press(19, "2", .command, in: w)
        await expect("⌘2 shows the plan in 3D", within: 6) { m.page == .space && d.spaceHolder.view?.isMade == true }
        if let v = d.spaceHolder.view {
            m.walks = true
            await rest(0.2)
            let at = v.place
            v.zoom(0.5)
            say("one can walk", v.walks && v.place.distance(at) > 400)
        }
        await press(18, "1", .command, in: w)
        m.show(floor: ground)
        await rest(0.2)
        await expect("back to the plan") { m.page == .plan && d.holder.canvas?.window != nil }

        // An old plan underneath: 100 mm check line on paper is known
        let old = folder.appendingPathComponent("old.pdf"), example = Template.room.make(.m)
        var o = PaperOptions(); o.scale = 50; o.roomList = false
        try? Paper.pdf(example, example.shapes(), o).write(to: old)
        d.takePicture(old)
        await expect("a PDF as a picture underneath, then its scale") { m.floor.underlay != nil && m.tool == .scale }
        if let c2 = d.holder.canvas, let u = m.floor.underlay {
            func tap(_ p: V) async { let e = NSEvent.mouseEvent(with: .leftMouseDown, location: c2.convert(c2.toView(p), to: nil), modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!; c2.mouseDown(with: e); c2.mouseUp(with: e); await rest() }
            let a = u.toPlan(V(100, 100)), z = u.toPlan(V(700, 100))
            await tap(a); await tap(z)
            await expect("two clicks ask for the real distance") { w.attachedSheet != nil }
            await rest(0.3)
            if let sheet = w.attachedSheet {
                if let f = sheet.contentView.flatMap({ fields($0) })?.first(where: \.isEditable) { sheet.makeFirstResponder(f); (sheet.firstResponder as? NSTextView)?.insertText("3 m", replacementRange: NSRange(location: NSNotFound, length: 0)) }
                await rest()
                await press(36, "\r", in: sheet)
            }
            await expect("then 600 dots are 3 m") { abs((m.floor.underlay?.scale ?? 0) - 5) < 0.02 && m.tool == .select }
            await undo(); await undo()
            say("both can be undone", m.floor.underlay == nil)
        }

        // Keys in a panel are not for the plan
        d.holder.focus()
        m.pick([chair.id])
        let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 60), styleMask: .titled, backing: .buffered, defer: false), field = NSTextField(frame: NSRect(x: 10, y: 10, width: 180, height: 24)), whole = m.project
        panel.alphaValue = 0
        panel.contentView?.addSubview(field)
        w.beginSheet(panel) { _ in }
        panel.makeKey()
        panel.makeFirstResponder(field)
        await press(46, "m", in: panel); await press(51, "\u{7F}", in: panel)
        say("keys in a panel stay there", m.project == whole && m.tool == .select)
        w.endSheet(panel)
        panel.orderOut(nil)
        w.makeKey()

        // Saving
        let file = folder.appendingPathComponent("Test.nfloor")
        let kept = folder.path + "/data/Recovery/" + d.keeper.slot + ".nfloor"
        await expect("without a file it is kept in the app's folder") { !d.keeper.isWaiting && FileManager.default.fileExists(atPath: kept) }
        d.ask = { _ in .alertSecondButtonReturn }
        say("closing asks, and Cancel stays", !d.mayClose())
        d.askPlace = { _ in file }
        await press(1, "s", .command, in: w)
        func isSaved(_ f: URL) -> Bool { (try? Store.load(f).0) == m.project && !d.keeper.hasUnsaved }
        await expect("⌘S saves") { isSaved(file) }
        await expect("the kept copy is gone") { !FileManager.default.fileExists(atPath: kept) }
        m.add(Thing(id: 0, kind: "plant", at: mid + V(900, 0)))
        await expect("changes go into the file by themselves") { isSaved(file) }
        let foreign = Data("something else".utf8)
        try? foreign.write(to: file)
        m.add(Thing(id: 0, kind: "plant", at: mid + V(900, 600)))
        await expect("a file changed by something else is not written over") { d.keeper.problem?.kind == .changedOutside }
        say("it is as it was", (try? Data(contentsOf: file)) == foreign)
        let second = folder.appendingPathComponent("Second.nfloor")
        d.askPlace = { _ in second }
        say("saving under a new name works", d.saveAs() && d.keeper.problem == nil && d.keeper.name == "Second")

        // Files that must not be opened
        for (name, text, kind) in [("Newer", "{\"format\":\"novrin-floor-plan\",\"version\":2}", Trouble.Kind.newer), ("Damaged", "{\"format\":\"novrin-floor-plan\",\"ver", .damaged)] {
            let f = folder.appendingPathComponent(name + ".nfloor")
            try? Data(text.utf8).write(to: f)
            let n = app.documents.count
            say("\(name): not opened, not touched", app.open(f, shows: false)?.kind == kind && app.documents.count == n && (try? Data(contentsOf: f)) == Data(text.utf8))
        }
        say("the same file is not opened twice", app.open(second, shows: false) == nil && app.documents.count == 1)

        // Paper, lists
        let e = app.open(PlanModel(Template.house.make(.m)), proposal: "House", shows: false)
        for (kind, name) in [(DocumentWindow.Kind.pdf, "a.pdf"), (.rooms, "r.csv"), (.dxf, "f.dxf"), (.picture, "p.png")] { let f = folder.appendingPathComponent(name); e.askPlace = { _ in f }; e.export(kind) }
        let pdf = PDFDocument(url: folder.appendingPathComponent("a.pdf")), words = pdf?.string ?? ""
        say("the PDF has names, areas and the caution", (pdf?.pageCount ?? 0) >= 3 && ["Living room", "26.95 m²", "Check all measures on site"].allSatisfy(words.contains))
        func text(_ n: String) -> String { (try? String(contentsOf: folder.appendingPathComponent(n), encoding: .utf8)) ?? "" }
        say("the room list, DXF and picture are made", text("r.csv").contains("Living room") && text("f.dxf").contains("SECTION") && NSImage(contentsOf: folder.appendingPathComponent("p.png")) != nil)
        let paper = folder.appendingPathComponent("printed.pdf"), info = NSPrintInfo(dictionary: [.jobDisposition: NSPrintInfo.JobDisposition.save, .jobSavingURL: paper])
        if let op = e.printing(info) { op.showsPrintPanel = false; op.showsProgressPanel = false; op.run() }
        let printed = PDFDocument(url: paper)
        say("printing gives the same pages", printed?.pageCount == pdf?.pageCount)
        // The same words must be as wide on the printed page as in the PDF
        func width(_ p: PDFDocument?) -> Double? { p?.findString("Measure on the paper", withOptions: []).first.flatMap { s in s.pages.first.map { p in let b = s.bounds(for: p); return max(b.width, b.height) } } }
        let a = width(pdf), z = width(printed)
        say("and in its true size", a != nil && z != nil && abs(a! - z!) < 0.002 * a!)
        e.ask = { _ in .alertThirdButtonReturn }
        e.window.performClose(nil)
        await expect("a window that nobody changed closes") { app.documents.count == 1 }

        // After the crash
        await expect("the second copy has died", within: 15) { !child.isRunning }
        let after = AppDelegate()
        after.start(crashFolder, shows: false)
        let found = after.documents.first
        say("after a crash the plan is there again", after.documents.count == 1 && found?.model.project.floors[0].things.contains { $0.kind == "piano" } == true && found?.model.shape.rooms.count == 4 && found?.keeper.hasUnsaved == true && found?.keeper.url == nil)
    }
}
extension NSObject {
    fileprivate func ask(_ key: String) -> Any? { responds(to: NSSelectorFromString(key)) ? perform(NSSelectorFromString(key))?.takeUnretainedValue() : nil }
}
#endif
