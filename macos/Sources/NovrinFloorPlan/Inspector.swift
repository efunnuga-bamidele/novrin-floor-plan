import FloorCore
import NovrinUI
import SwiftUI

struct Inspector: View {
    let model: PlanModel
    let holder: CanvasHolder
    let actions: DocumentActions
    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 2) {
                ForEach(PlanModel.Tab.allCases, id: \.self) { t in
                    let on = model.tab == t, n = model.findings.count
                    Button { model.tab = t } label: {
                        HStack(spacing: 4) {
                            Text(t.rawValue).font(.system(size: 12, weight: on ? .semibold : .regular)).fixedSize()
                            if t == .checks, n > 0 { Text("\(n)").font(.system(size: 10, weight: .bold)).foregroundStyle(.black).padding(.horizontal, 5).padding(.vertical, 1).background(model.mistakes > 0 ? Color(hex: 0xFF9C8C) : Tone.warning, in: .capsule) }
                        }
                        .frame(maxWidth: .infinity).frame(height: 28).background(.white.opacity(on ? 0.24 : 0), in: .rect(cornerRadius: 8)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(2).background(.white.opacity(0.08), in: .rect(cornerRadius: 10))
            switch model.tab {
            case .selected: ScrollView { SelectedView(model: model).frame(width: 284).padding(.bottom, 8) }.scrollIndicators(.never)
            case .plan: ScrollView { SettingsView(model: model, holder: holder, actions: actions).frame(width: 284).padding(.bottom, 8) }.scrollIndicators(.never)
            case .checks: ChecksView(model: model)
            }
            Spacer(minLength: 0)
        }
    }
}

private struct SelectedView: View {
    let model: PlanModel
    @FocusState private var focus: PlanModel.Field?
    private var unit: LengthUnit { model.project.unit }
    private static let tones = ["F2E3C6", "E3D2B4", "D9E6D3", "CFE3EA", "D7DAEE", "EBD6E2", "F3D9CC", "E2E2E2", "BFC7CE", "C9A57A", "8FA58A", "7F93A8", "A87F7F", "5E6066"]

    var body: some View {
        let f = model.floor, s = model.shape
        VStack(alignment: .leading, spacing: 12) {
            if let id = model.one {
                Group {
                    if let w = f.wall(id) { wall(w, f, s) } else if let o = f.opening(id) { opening(o, f, s) } else if let t = f.thing(id) { thing(t) } else if let r = f.room(id) { room(r, f, s) } else if let n = f.note(id) { note(n) } else if let d = f.dimension(id) { dimension(d, f, s) }
                }
                .id(id)
            } else if model.picked.isEmpty { Hint("Nothing is selected. Click something on the plan.") } else { several(f) }
        }
        .onChange(of: model.wants, initial: true) { take() }
    }
    private func take() {
        guard let w = model.wants else { return }
        // The field may be new and not there yet
        Task { focus = w; model.wants = nil }
    }
    private func buttons(turns: Bool, copies: Bool = true) -> some View {
        HStack(spacing: 7) {
            if turns { IconButton(symbol: "rotate.left", help: "Turn left by 90° (⇧⌘R)") { model.turn(-90) }; IconButton(symbol: "rotate.right", help: "Turn right by 90° (⌘R)") { model.turn(90) } }
            if copies { IconButton(symbol: "plus.square.on.square", help: "Duplicate (⌘D)") { model.duplicate() } }
            Spacer()
            IconButton(symbol: "trash", help: "Delete (⌫)") { model.delete() }
        }
    }

    // MARK: Walls

    @ViewBuilder private func wall(_ w: Wall, _ f: Floor, _ s: FloorShape) -> some View {
        Heading("Wall")
        Choice("When a length is typed, this end moves", ["End A", "End B"], model.moving == .a ? 0 : 1) { model.moving = $0 == 0 ? .a : .b }
        ForEach([1, -1], id: \.self) { side in
            let parts = s.faces(w, side: side), name = parts.first.map { beside(w, side, f, s, $0) } ?? ""
            if parts.count == 1 {
                let now = Grid.round(parts[0].0.distance(parts[0].1))
                let field = ValueEntry("Length \(name)", length: now, unit, in: Limits.wallLength) { v in
                    guard let v else { return nil }
                    let e = model.moving
                    return model.edit("Length of the wall", key: "face \(w.id) \(side) \(e)") { try $0.set(faceLength: v, of: w.id, side: side, moving: e) }
                }
                if side == 1 || s.faces(w, side: 1).count != 1 { field.focused($focus, equals: .size) } else { field }
            } else if parts.count > 1 {
                VStack(alignment: .leading, spacing: 3) {
                    FieldTitle(side == 1 ? "Lengths on one side" : "Lengths on the other side")
                    ForEach(Array(parts.enumerated()), id: \.offset) { _, p in
                        HStack { Text(beside(w, side, f, s, p)).lineLimit(1); Spacer(); Text(model.text(p.0.distance(p.1))).monospacedDigit() }.font(.system(size: 13)).accessibilityElement(children: .combine)
                    }
                }
            }
        }
        ValueEntry("Middle line", length: w.length, unit, in: Limits.wallLength) { v in
            guard let v else { return nil }
            let e = model.moving
            return model.edit("Length of the wall", key: "length \(w.id) \(e)") { try $0.set(length: v, of: w.id, moving: e) }
        }
        HStack(alignment: .top, spacing: 8) {
            ValueEntry("Thickness", length: w.thickness, unit, in: Limits.thickness) { v in v.flatMap { v in model.change(wall: w.id, "Thickness", key: "thickness") { $0.thickness = v } } }
            ValueEntry("Height", length: w.height, unit, in: Limits.height, hint: model.text(f.height)) { v in model.change(wall: w.id, "Height of the wall", key: "wallheight") { $0.height = v } }
        }
        Hint("Lengths are those you can see and measure, from corner to corner. The thickness grows to both sides.")
        buttons(turns: false)
    }
    /// The room beside this piece of the wall.
    private func beside(_ w: Wall, _ side: Int, _ f: Floor, _ s: FloorShape, _ p: (V, V)) -> String {
        let q = (p.0 + p.1) * 0.5 + w.along.right * (Double(side) * 5)
        guard let r = s.room(at: q) else { return "outside" }
        let n = f.room(of: s.rooms[r])?.name ?? ""
        return n.isEmpty ? "in a room" : "in “\(n)”"
    }

    // MARK: Doors and windows

    @ViewBuilder private func opening(_ o: Opening, _ f: Floor, _ s: FloorShape) -> some View {
        Pick("Kind", o.kind, Opening.Kind.allCases.map { ($0.title, $0) }) { k in model.change(opening: o.id, "Kind of door") { x in
            if (k == .window) != (x.kind == .window) { let u = Opening.usual(k); x.sill = u.sill; x.height = u.height }
            x.kind = k
        } }
        HStack(alignment: .top, spacing: 8) {
            ValueEntry("Width of the hole", length: o.width, unit, in: Limits.width) { v in v.flatMap { v in model.change(opening: o.id, "Width", key: "width") { $0.width = v } } }.focused($focus, equals: .size)
            ValueEntry("Height", length: o.height, unit, in: Limits.width) { v in v.flatMap { v in model.change(opening: o.id, "Height", key: "height") { $0.height = v } } }
        }
        if o.kind == .window || o.sill > 0 { ValueEntry("Height of the sill", length: o.sill, unit, in: Limits.sill) { v in v.flatMap { v in model.change(opening: o.id, "Sill", key: "sill") { $0.sill = v } } } }
        if let w = f.wall(o.wall) { distances(o, w, f, s) }
        if o.kind != .window, o.kind != .opening {
            HStack(spacing: 8) {
                if o.kind != .double { Button("Other Hinge") { model.change(opening: o.id, "Hinge") { $0.hinge = $0.hinge.other } }.buttonStyle(.chip) }
                Button("Other Side") { model.change(opening: o.id, "Side of the door") { $0.side = -$0.side } }.buttonStyle(.chip)
            }
        }
        buttons(turns: false)
    }
    @ViewBuilder private func distances(_ o: Opening, _ w: Wall, _ f: Floor, _ s: FloorShape) -> some View {
        // Along the face the door opens to, or the other one
        let faces = [o.side, -o.side].lazy.compactMap { side -> (Double, Double, Int, (V, V))? in
            s.faces(w, side: side).map { (($0.0 - w.a).dot(w.along), ($0.1 - w.a).dot(w.along), side, $0) }.first { $0.0 <= o.at && o.at <= $0.1 }
        }.first
        if let (from, to, side, face) = faces {
            let before = Grid.round(o.at - o.width / 2 - from), after = Grid.round(to - o.at - o.width / 2)
            HStack(alignment: .top, spacing: 8) {
                ValueEntry("To the corner at A", length: before, unit, in: 0...Limits.reach) { v in v.flatMap { v in place(o, from + v + o.width / 2, w) } }
                ValueEntry("To the corner at B", length: after, unit, in: 0...Limits.reach) { v in v.flatMap { v in place(o, to - v - o.width / 2, w) } }
            }
            Hint("Measured \(beside(w, side, f, s, face)), from the edge of the hole.")
        }
    }
    private func place(_ o: Opening, _ at: Double, _ w: Wall) -> String? {
        guard at - o.width / 2 >= -0.01, at + o.width / 2 <= w.length + 0.01 else { return "There is no room for that in this wall." }
        return model.change(opening: o.id, "Place of the door", key: "at") { $0.at = Grid.round(at) }
    }

    // MARK: Things

    @ViewBuilder private func thing(_ t: Thing) -> some View {
        let k = Library.kind(t.kind)
        Heading(k?.title ?? t.kind)
        TextEntry(title: "Own name", text: t.name) { v in model.change(thing: t.id, "Name", key: "name") { $0.name = v } }.focused($focus, equals: .name)
        if !t.isElectric {
            HStack(alignment: .top, spacing: 8) {
                ValueEntry("Width", length: t.width, unit, in: Limits.size) { v in v.flatMap { v in model.change(thing: t.id, "Width", key: "width") { $0.width = v } } }.focused($focus, equals: .size)
                ValueEntry("Depth", length: t.depth, unit, in: Limits.size) { v in v.flatMap { v in model.change(thing: t.id, "Depth", key: "depth") { $0.depth = v } } }
            }
        }
        HStack(alignment: .top, spacing: 8) {
            if !t.isElectric { ValueEntry("Height", length: t.height, unit, in: 1...Limits.size.upperBound) { v in v.flatMap { v in model.change(thing: t.id, "Height", key: "height") { $0.height = v } } } }
            ValueEntry("Above the floor", length: t.z, unit, in: Limits.z) { v in v.flatMap { v in model.change(thing: t.id, "Height above the floor", key: "z") { $0.z = v } } }
        }
        ValueEntry("Turned by", t.angle, in: 0...360, unit: "°") { v in model.change(thing: t.id, "Turn", key: "angle") { $0.angle = Grid.round(Angle.whole(v)) } }
        if !t.isElectric {
            Toggle("Mirrored", isOn: Binding { t.isMirrored } set: { v in model.change(thing: t.id, "Mirror") { $0.isMirrored = v } }).toggleStyle(.checkbox).font(.system(size: 13))
            Swatches(title: "Colour", value: t.colour, all: Self.tones) { c in model.change(thing: t.id, "Colour") { $0.colour = c } }
            if let k, t.width != k.width || t.depth != k.depth || t.height != k.height { Button("Usual Size") { model.change(thing: t.id, "Usual size") { $0.width = k.width; $0.depth = k.depth; $0.height = k.height } }.buttonStyle(.chip) }
        } else { Hint("A sign for a place, not a circuit. The size of the sign says nothing about the size of the thing.") }
        buttons(turns: true)
    }

    // MARK: Rooms

    @ViewBuilder private func room(_ r: Room, _ f: Floor, _ s: FloorShape) -> some View {
        TextEntry(title: "Name of the room", text: r.name) { v in model.change(room: r.id, "Name of the room", key: "name") { $0.name = v } }.focused($focus, equals: .name)
        if let a = f.area(of: r.id, s) {
            VStack(alignment: .leading, spacing: 5) {
                line("Floor area", Lengths.area(a.area, unit))
                line("Outline", model.text(a.outline))
                if let (w, d) = Self.square(a) { line("Inside", "\(model.text(w)) × \(model.text(d))") }
            }
            .padding(10).background(.white.opacity(0.09), in: .rect(cornerRadius: 10))
            Hint("Between the faces of the walls. Columns are taken off, furniture is not.")
        }
        Swatches(title: "Colour of the floor", value: r.colour, all: Self.tones) { c in model.change(room: r.id, "Colour of the floor") { $0.colour = c } }
        Pick("Pattern", r.pattern, Room.Pattern.allCases.map { ($0.title, $0) }) { p in model.change(room: r.id, "Pattern of the floor") { $0.pattern = p } }
    }
    private func line(_ a: String, _ b: String) -> some View { HStack { Text(a).font(.system(size: 12.5)).foregroundStyle(Tone.secondary); Spacer(); Text(b).font(.system(size: 13.5, weight: .semibold)).monospacedDigit().textSelection(.enabled) }.accessibilityElement(children: .combine) }
    /// The two sides of a room with four right corners.
    private static func square(_ a: Area) -> (Double, Double)? {
        guard a.outer.count == 4, a.holes.isEmpty else { return nil }
        let e = (0..<4).map { a.outer[($0 + 1) % 4] - a.outer[$0] }
        guard (0..<4).allSatisfy({ abs(e[$0].unit.dot(e[($0 + 1) % 4].unit)) < 1e-6 }) else { return nil }
        // The one that goes more from left to right first
        return abs(e[0].unit.x) >= abs(e[1].unit.x) ? (e[0].length, e[1].length) : (e[1].length, e[0].length)
    }

    // MARK: Texts, dimensions, several

    @ViewBuilder private func note(_ n: Note) -> some View {
        TextEntry(title: "Text", text: n.text, lines: 2...8) { v in model.change(note: n.id, "Text", key: "text") { $0.text = v } }.focused($focus, equals: .text)
        HStack(alignment: .top, spacing: 8) {
            ValueEntry("Height of the letters", length: n.size, unit, in: Limits.letters) { v in v.flatMap { v in model.change(note: n.id, "Size of the text", key: "size") { $0.size = v } } }
            ValueEntry("Turned by", n.angle, in: 0...360, unit: "°") { v in model.change(note: n.id, "Turn text", key: "angle") { $0.angle = Grid.round(Angle.whole(v)) } }
        }
        Hint("The height is that in the building: \(model.text(150)) is 3 mm on paper at 1:50.")
        buttons(turns: true)
    }
    @ViewBuilder private func dimension(_ d: Dimension, _ f: Floor, _ s: FloorShape) -> some View {
        Heading("Dimension")
        if let m = f.measure(d, s) {
            Text(model.text(m.length)).font(.system(size: 22, weight: .medium)).monospacedDigit().textSelection(.enabled)
            Hint([d.from, d.to].allSatisfy { $0.id != nil } ? "It follows what it holds on to." : "One end or both are at a free place. Only what holds on to a corner follows.")
        }
        Choice("What is measured", Dimension.Direction.allCases.map(\.title), Dimension.Direction.allCases.firstIndex(of: d.direction)) { i in model.change(dimension: d.id, "Direction of the dimension") { $0.direction = Dimension.Direction.allCases[i] } }
        Hint("Drag the line to move it.")
        buttons(turns: false, copies: false)
    }
    @ViewBuilder private func several(_ f: Floor) -> some View {
        Heading("\(model.picked.count) objects")
        let walls = f.walls.filter { model.picked.contains($0.id) }
        if walls.count > 1, walls.count == model.picked.count {
            let t = Set(walls.map(\.thickness))
            ValueEntry("Thickness of all", length: t.count == 1 ? t.first : nil, unit, in: Limits.thickness, hint: "different") { v in
                let ids = model.picked
                return v.flatMap { v in model.edit("Thickness", key: "thickness \(ids.sorted())") { f in for i in f.walls.indices where ids.contains(f.walls[i].id) { f.walls[i].thickness = v } } }
            }
        }
        buttons(turns: f.things.contains { model.picked.contains($0.id) }, copies: model.canDuplicate)
        Hint("Drag one of them, or use the arrow keys, to move all.")
    }
}

// MARK: Plan

private struct SettingsView: View {
    @Bindable var model: PlanModel
    let holder: CanvasHolder
    let actions: DocumentActions
    var body: some View {
        let p = model.project, f = model.floor
        VStack(alignment: .leading, spacing: 11) {
            Heading("Floors")
            VStack(spacing: 4) {
                ForEach(p.floors.reversed()) { x in
                    let on = x.id == f.id
                    Button { model.show(floor: x.id) } label: {
                        HStack { Image(systemName: on ? "square.stack.3d.up.fill" : "square").font(.system(size: 11)).frame(width: 18); Text(x.name.isEmpty ? "Floor" : x.name).font(.system(size: 13, weight: on ? .semibold : .regular)).lineLimit(1); Spacer() }
                            .padding(.horizontal, 8).frame(height: 27).background(.white.opacity(on ? 0.24 : 0.07), in: .rect(cornerRadius: 8)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("Floor \(x.name)").accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            HStack(spacing: 6) {
                Menu { Button("With the Same Walls") { model.addFloor(copyWalls: true) }; Button("Empty") { model.addFloor(copyWalls: false) } } label: {
                    Text("Add Floor").font(.system(size: 13, weight: .medium)).padding(.horizontal, 12).frame(height: 30).background(.white.opacity(0.12), in: .rect(cornerRadius: 9)).overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.white.opacity(0.14))).contentShape(Rectangle())
                }
                .menuStyle(.button).buttonStyle(.plain).disabled(p.floors.count >= Limits.floors)
                Spacer()
                let i = p.index(f.id) ?? 0
                IconButton(symbol: "arrow.up", help: "Move this floor up") { model.moveFloor(up: true) }.disabled(i == p.floors.count - 1)
                IconButton(symbol: "arrow.down", help: "Move this floor down") { model.moveFloor(up: false) }.disabled(i == 0)
                IconButton(symbol: "trash", help: "Delete this floor") { model.deleteFloor() }.disabled(p.floors.count == 1)
            }
            HStack(alignment: .top, spacing: 8) {
                TextEntry(title: "Name of this floor", text: f.name) { v in model.edit("Name of the floor", key: "floor \(f.id)") { $0.name = v } }
                ValueEntry("Wall height", length: f.height, p.unit, in: Limits.height) { v in v.flatMap { v in model.edit("Height of the floor", key: "height \(f.id)") { $0.height = v } } }.frame(width: 100)
            }
            .id(f.id)

            Heading("On the screen").padding(.top, 5)
            VStack(alignment: .leading, spacing: 5) {
                Toggle("Furniture", isOn: $model.showsThings); Toggle("Electrical points", isOn: $model.showsElectric); Toggle("Dimensions", isOn: $model.showsDimensions)
                Toggle("Floor below, faintly", isOn: $model.showsBelow).disabled(p.floors.count == 1)
                Toggle("Catch on walls and lines (⌥: not now)", isOn: $model.snaps)
            }
            .toggleStyle(.checkbox).font(.system(size: 13))
            Pick("Measures", p.unit, LengthUnit.allCases.map { ($0.title, $0) }) { u in model.perform("Measures") { $0.unit = u } }

            Heading("Picture of an old plan").padding(.top, 5)
            if let u = f.underlay { underlay(u) } else {
                Hint("Put a picture or PDF under the drawing and trace it.")
                Button("Choose a Picture…", action: actions.choosePicture).buttonStyle(.chip)
            }

            Heading("Title block, on all pages").padding(.top, 5)
            ForEach(TitleBlock.fields, id: \.key) { t in TextEntry(title: t.title, text: p.titleBlock[keyPath: t.path]) { v in model.perform(t.title, key: t.key) { $0.titleBlock[keyPath: t.path] = v } } }
        }
    }

    @ViewBuilder private func underlay(_ u: Underlay) -> some View {
        HStack(spacing: 7) {
            Button("Set Scale") { model.page = .plan; model.tool = .scale; holder.focus() }.buttonStyle(.chip)
            Button("Move") { model.page = .plan; model.tool = model.tool == .picture ? .select : .picture; holder.focus() }.buttonStyle(.chip)
            Spacer()
            IconButton(symbol: "trash", help: "Take the picture away") { model.edit("Take the picture away") { $0.underlay = nil } }
        }
        Toggle("Show the picture", isOn: Binding { !u.isHidden } set: { v in model.change(underlay: "Show the picture") { $0.isHidden = !v } }).toggleStyle(.checkbox).font(.system(size: 13))
        VStack(alignment: .leading, spacing: 2) {
            FieldTitle("Strength")
            Slider(value: Binding { u.opacity } set: { v in model.change(underlay: "Strength of the picture", key: "opacity") { $0.opacity = (v * 100).rounded() / 100 } }, in: 0.1...1).accessibilityLabel("Strength of the picture")
        }
        ValueEntry("Turned by", u.angle, in: 0...360, unit: "°") { v in model.change(underlay: "Turn the picture", key: "underangle") { $0.angle = Grid.round(Angle.whole(v)) } }
        Hint("Now \(model.text(Double(u.pixelsWide) * u.scale)) wide. Old plans are often not exact: check a second length.")
    }
}

/// The real distance of two points in the picture.
struct DistanceView: View {
    let model: PlanModel
    let a: V, b: V
    let close: () -> Void
    @State private var text = ""
    @State private var problem: String?
    @FocusState private var focused: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("How far apart are the two points really?").font(.system(size: 15, weight: .semibold))
            TextField("Distance", text: $text, prompt: Text(model.text(a.distance(b)))).textFieldStyle(.roundedBorder).focused($focused).onSubmit(take).accessibilityLabel("Distance")
            Text(problem ?? "For example \(model.project.unit == .ft ? "12' 6\"" : "3.5 m, or 350 cm").").font(.system(size: 12)).foregroundStyle(problem == nil ? Color.secondary : .red).fixedSize(horizontal: false, vertical: true)
            HStack { Spacer(); Button("Cancel", action: close).keyboardShortcut(.cancelAction); Button("Set Scale", action: take).keyboardShortcut(.defaultAction) }
        }
        .padding(20).frame(width: 360)
        .onAppear { focused = true }
    }
    private func take() {
        switch Lengths.read(text, model.project.unit, in: 10...Limits.reach) {
        case .empty: problem = "Write the distance."
        case .bad(let w): problem = w
        case .value(let v):
            model.endStep()
            let r = model.edit("Scale of the picture") { f in guard f.underlay?.setDistance(a, b, v) == true else { throw Refusal("This distance does not fit the picture.") } }
            if let r { problem = r } else { model.tool = .select; model.say("The picture has its scale now. Check a second length with Measure."); close() }
        }
    }
}

// MARK: Checks

private struct ChecksView: View {
    let model: PlanModel
    private var summary: String {
        if !model.isChecked { return "Checking…" }
        if model.project.floors.allSatisfy(\.isEmpty) { return "Nothing to check yet" }
        let m = model.mistakes, l = model.findings.count - m
        if m + l == 0 { return "Nothing found by these checks" }
        return [m > 0 ? "\(m) \(m == 1 ? "mistake" : "mistakes")" : "", l > 0 ? "\(l) to look at" : ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Text(summary).font(.system(size: 16, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                if !model.isChecked { ProgressView().controlSize(.mini) }
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 5) {
                    ForEach(Array(model.findings.enumerated()), id: \.offset) { _, f in
                        Button { model.show(f) } label: {
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: f.kind == .mistake ? "xmark.octagon.fill" : "exclamationmark.triangle.fill").foregroundStyle(f.kind == .mistake ? Color(hex: 0xFF9C8C) : Tone.warning).font(.system(size: 12)).padding(.top, 1)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(f.text).font(.system(size: 12.5)).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                                    if model.project.floors.count > 1, let n = model.project.floor(f.floor)?.name { Text(n).font(.system(size: 11)).foregroundStyle(Tone.secondary) }
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(9).background(.white.opacity(0.08), in: .rect(cornerRadius: 9)).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityLabel("\(f.kind == .mistake ? "Mistake" : "To look at"): \(f.text)").accessibilityHint("Shows the place")
                    }
                    Hint("Looked for: doors that hit something, things in walls, rooms without a door, walls that do not quite meet. Only the drawing is checked, not the building.").padding(.top, 6)
                }
                .frame(width: 284)
            }
            .scrollIndicators(.never)
        }
    }
}
