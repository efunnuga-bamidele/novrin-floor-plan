import FloorCore
import NovrinUI
import SwiftUI

struct RootView: View {
    @Bindable var model: PlanModel
    let keeper: Keeper
    let holder: CanvasHolder, spaceHolder: SpaceHolder
    let actions: DocumentActions

    var body: some View {
        ZStack(alignment: .top) {
            Backdrop(.clay)
            VStack(spacing: 9) {
                if let p = keeper.problem { ProblemView(problem: p, actions: actions) }
                if model.showsStart { StartView(model: model) } else {
                    HStack(spacing: 12) {
                        if model.page == .plan { LibraryView(model: model, holder: holder).frame(width: 196) }
                        VStack(spacing: 9) {
                            Bar(model: model, holder: holder, spaceHolder: spaceHolder)
                            switch model.page {
                            case .plan: PlanPage(model: model, holder: holder)
                            case .space: SpacePage(model: model, holder: spaceHolder)
                            case .rooms: RoomsPage(model: model, actions: actions)
                            case .print: PrintPage(model: model, actions: actions)
                            }
                            let words = model.said.isEmpty ? Self.usual(model) : model.said
                            Text(words).font(.system(size: 12.5)).foregroundStyle(model.said.isEmpty ? Tone.secondary : .white).lineLimit(2).frame(maxWidth: .infinity, minHeight: 17, alignment: .leading)
                        }
                        Inspector(model: model, holder: holder, actions: actions).frame(width: 284)
                    }
                }
                HStack(spacing: 7) {
                    Image(systemName: "exclamationmark.shield.fill").foregroundStyle(Tone.warning).accessibilityHidden(true)
                    Text(Project.caution).font(.system(size: 11.5)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity).accessibilityElement(children: .combine)
            }
            .padding(EdgeInsets(top: 42, leading: 14, bottom: 10, trailing: 14))
            HStack(spacing: 6) {
                Text(keeper.name).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                Text(state).font(.system(size: 12)).foregroundStyle(keeper.problem == nil ? Tone.secondary : Tone.warning)
            }
            .frame(maxWidth: 460).frame(height: 40).accessibilityElement(children: .combine)
        }
        .ignoresSafeArea()
        .sheet(item: $model.span) { s in DistanceView(model: model, a: s.a, b: s.b) { model.span = nil } }
        .foregroundStyle(.white)
        .tint(Palette.clay.bright)
        .environment(\.palette, .clay)
        .environment(\.colorScheme, .dark)
    }
    private static func usual(_ m: PlanModel) -> String {
        switch m.page {
        case .plan: break
        case .space: return "For a feeling of space only."
        case .rooms: return "Floor area between the faces of the walls, as drawn. Not the living space by the rules of a country."
        case .print: return "Print at 100 %, without “fit to page”, and measure the check line on the paper."
        }
        switch m.tool {
        case .select: return m.floor.walls.isEmpty ? "Begin with a room: choose Room above, then click two opposite corners." : "Click something to change it, or drag it. Pull a frame around several things."
        case .wall: return "Click from corner to corner. Or type a length and press ↩. A double click or Esc ends the line. You draw the middle of the wall."
        case .room: return "Click two opposite corners of the inside. Or click one, type the size like 4 x 3, and press ↩."
        case .opening(let k): return "Click a wall." + (k == .door || k == .double ? " The door opens to the side of the pointer; the space bar changes the hinge." : "") + " Hold ⇧ to place several."
        case .thing: return "Click where it goes. The space bar turns it. Hold ⇧ to place several, ⌥ to place it freely."
        case .dimension: return "Click two points, then click where the line goes."
        case .note: return "Click where the text begins."
        case .scale: return "Click two points in the picture whose real distance you know, such as the ends of a wall."
        case .picture: return "Drag the picture to its place. Esc when it is right."
        }
    }
    private var state: String {
        if keeper.problem != nil { return "not in its file" }
        if keeper.url == nil { return keeper.hasUnsaved ? "not saved in a file yet" : "" }
        return keeper.hasUnsaved ? "saving…" : "saved"
    }
}

/// What the document window can do. Set by the window.
@MainActor final class DocumentActions {
    var save: () -> Void = {}, saveAs: () -> Void = {}, replace: () -> Void = {}, readAgain: () -> Void = {}, print: () -> Void = {}, choosePicture: () -> Void = {}
    var export: (DocumentWindow.Kind) -> Void = { _ in }
}

private struct ProblemView: View {
    let problem: Keeper.Problem
    let actions: DocumentActions
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Tone.warning).accessibilityHidden(true)
                Text(problem.text).font(.system(size: 13, weight: .medium)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
            HStack(spacing: 8) {
                Button("Save as New File…", action: actions.saveAs).buttonStyle(.chip)
                switch problem.kind {
                case .changedOutside:
                    Button("Open the File’s Version", action: actions.readAgain).buttonStyle(.chip)
                    Button("Replace the File", action: actions.replace).buttonStyle(.chip)
                case .gone: Button("Save There Again", action: actions.replace).buttonStyle(.chip)
                default: Button("Try Again", action: actions.save).buttonStyle(.chip)
                }
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.clay.dark.opacity(0.75), in: .rect(cornerRadius: 12))
    }
}

// MARK: Start

private struct StartView: View {
    let model: PlanModel
    @State private var unit: LengthUnit = Locale.current.measurementSystem == .metric ? .m : Locale.current.measurementSystem == .us ? .ft : .m
    var body: some View {
        VStack(spacing: 22) {
            VStack(spacing: 6) {
                Text("Novrin Floor Plan").font(.system(size: 34, weight: .light)).accessibilityAddTraits(.isHeader)
                Text("Draw rooms, walls and furniture to scale. Begin with:").font(.system(size: 15)).foregroundStyle(Tone.secondary)
            }
            HStack(alignment: .top, spacing: 14) {
                ForEach(Template.allCases, id: \.self) { t in
                    Button { model.begin(t, unit, date: Date.now.formatted(.iso8601.year().month().day())) } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            FloorPicture(template: t).frame(height: 132).frame(maxWidth: .infinity)
                            Text(t.title).font(.system(size: 15, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                            Text(t.note).font(.system(size: 12)).foregroundStyle(Tone.secondary).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .padding(13).frame(maxWidth: .infinity, alignment: .leading)
                        .background(.white.opacity(0.1), in: .rect(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Tone.edge)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("\(t.title). \(t.note)")
                }
            }
            .frame(maxWidth: 1080)
            Choice("Measures", LengthUnit.allCases.map(\.title), LengthUnit.allCases.firstIndex(of: unit)) { unit = LengthUnit.allCases[$0] }.frame(width: 460)
            Hint("The examples are invented. To open a plan of yours, choose File, Open.").multilineTextAlignment(.center).frame(maxWidth: 460)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
private struct FloorPicture: View {
    let template: Template
    @State private var made: (Floor, FloorShape)?
    var body: some View {
        // Read here, not in the drawing: only then a change draws again
        let made = made
        SwiftUI.Canvas { context, size in
            guard let (f, s) = made else { return }
            if f.isEmpty {
                // An empty sheet
                let r = CGRect(x: size.width / 2 - 42, y: size.height / 2 - 34, width: 84, height: 68)
                context.stroke(Path(roundedRect: r, cornerRadius: 6), with: .color(.white.opacity(0.6)), style: .init(lineWidth: 1.5, dash: [5, 4]))
                context.draw(Text(Image(systemName: "plus")).font(.system(size: 22, weight: .light)).foregroundStyle(.white), at: CGPoint(x: size.width / 2, y: size.height / 2))
                return
            }
            let b = f.box(s), k = min(size.width / b.width, size.height / b.height)
            context.withCGContext { c in
                c.translateBy(x: (size.width - b.width * k) / 2 - b.minX * k, y: (size.height - b.height * k) / 2 - b.minY * k)
                c.scaleBy(x: k, y: k)
                var o = Painter.Options(line: 0.8 / k, letter: 9 / k, unit: .m)
                o.names = false; o.dimensions = false; o.electric = false; o.patterns = false
                Painter(.light, o).draw(f, s, in: c)
            }
        }
        .onAppear { if self.made == nil { let f = template.make(.m).floors[0]; self.made = (f, FloorShape(f)) } }
        .accessibilityHidden(true)
    }
}

// MARK: Library

private struct LibraryView: View {
    let model: PlanModel
    let holder: CanvasHolder
    @State private var search = ""
    @State private var open: Set<Library.Group> = [.living]
    private var found: [Library.Kind] {
        let s = search.trimmingCharacters(in: .whitespaces)
        return Library.all.filter { $0.title.localizedCaseInsensitiveContains(s) || $0.group.title.localizedCaseInsensitiveContains(s) }
    }
    var body: some View {
        VStack(spacing: 8) {
            TextEntry(title: "Search things", text: search, inTable: false, hint: "Search things", hasTitle: false) { search = $0 }.padding(.top, 2)
            ScrollView {
                VStack(alignment: .leading, spacing: 5) {
                    if search.trimmingCharacters(in: .whitespaces).isEmpty {
                        ForEach(Library.Group.allCases, id: \.self) { g in
                            let on = open.contains(g)
                            Button { if on { open.remove(g) } else { open.insert(g) } } label: {
                                HStack { Text(g.title).font(.system(size: 13, weight: .semibold)); Spacer(); Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).rotationEffect(.degrees(on ? 90 : 0)) }.frame(height: 26).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).accessibilityLabel("\(g.title), \(on ? "open" : "closed")")
                            if on { grid(Library.all.filter { $0.group == g }) }
                        }
                    } else if found.isEmpty { Hint("Nothing has this name. “Own box” in “Plants and more” can stand for anything.") } else { grid(found) }
                }
                .padding(.bottom, 8)
            }
            .scrollIndicators(.never)
        }
        .accessibilityElement(children: .contain).accessibilityLabel("Things")
    }
    private func grid(_ all: [Library.Kind]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(94), spacing: 8), count: 2), alignment: .leading, spacing: 8) { ForEach(all, id: \.id) { tile($0) } }.padding(.bottom, 6)
    }
    private func tile(_ k: Library.Kind) -> some View {
        let on = model.tool == .thing(k.id)
        return Button { model.tool = on ? .select : .thing(k.id); holder.focus() } label: {
            VStack(spacing: 4) {
                ThingPicture(kind: k).frame(height: 44)
                Text(k.title).font(.system(size: 11)).lineLimit(2).multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 28, alignment: .top)
            }
            .padding(6).background(.white.opacity(on ? 0.32 : 0.1), in: .rect(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(on ? 0.7 : 0.1))).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel("Add \(k.title)").accessibilityAddTraits(on ? .isSelected : [])
        .help("\(k.title), \(model.text(k.width)) × \(model.text(k.depth)): click, then click on the plan, or drag it there")
        // Not in the way of a click
        .highPriorityGesture(DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .onChanged { holder.canvas?.carryNew(k.id, fromTop: $0.location, letGo: false) }
            .onEnded { holder.canvas?.carryNew(k.id, fromTop: $0.location, letGo: true); holder.focus() })
    }
}
private struct ThingPicture: View {
    let kind: Library.Kind
    var body: some View {
        SwiftUI.Canvas { context, size in
            let t = Thing(id: 0, kind: kind.id, at: .zero, z: 0), k = min((size.width - 4) / t.width, (size.height - 4) / t.depth)
            context.withCGContext { c in
                c.translateBy(x: size.width / 2, y: size.height / 2)
                c.scaleBy(x: k, y: k)
                let white = CGColor(gray: 1, alpha: 0.95)
                c.addPath(Symbol.of(t).linePath); c.setStrokeColor(white); c.setLineWidth(1.1 / k); c.setLineJoin(.round); c.strokePath()
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: Bar

private struct Bar: View {
    let model: PlanModel
    let holder: CanvasHolder, spaceHolder: SpaceHolder
    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: 2) {
                ForEach(PlanModel.Page.allCases, id: \.self) { p in
                    let on = model.page == p
                    Button { model.page = p } label: { Text(p.rawValue).font(.system(size: 13, weight: .semibold)).fixedSize().padding(.horizontal, 11).frame(height: 28).background(.white.opacity(on ? 0.3 : 0), in: .rect(cornerRadius: 8)).contentShape(Rectangle()) }
                        .buttonStyle(.plain).accessibilityLabel("Page \(p.rawValue)").accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(2).background(.white.opacity(0.1), in: .rect(cornerRadius: 10))
            Spacer(minLength: 4)
            if model.project.floors.count > 1, model.page == .plan || model.page == .space {
                Pick("Floor", model.floorID, model.project.floors.reversed().map { ($0.name.isEmpty ? "Floor" : $0.name, $0.id) }, inTable: true) { model.show(floor: $0) }.frame(maxWidth: 170)
            }
            IconButton(symbol: "arrow.uturn.backward", help: "Undo" + (model.undoTitle.map { " \($0)" } ?? "")) { model.undo(); holder.focus() }.disabled(model.undoTitle == nil)
            IconButton(symbol: "arrow.uturn.forward", help: "Redo" + (model.redoTitle.map { " \($0)" } ?? "")) { model.redo(); holder.focus() }.disabled(model.redoTitle == nil)
            if model.page == .plan || model.page == .space {
                IconButton(symbol: "minus.magnifyingglass", help: "Zoom out (⌘−)") { if model.page == .plan { holder.canvas?.zoom(by: 0.8) } else { spaceHolder.view?.zoom(1.25) } }
                IconButton(symbol: "plus.magnifyingglass", help: "Zoom in (⌘+)") { if model.page == .plan { holder.canvas?.zoom(by: 1.25) } else { spaceHolder.view?.zoom(0.8) } }
                IconButton(symbol: "arrow.up.left.and.down.right.and.arrow.up.right.and.down.left", help: "Whole plan (⌘0)") { if model.page == .plan { holder.canvas?.fit() } else { spaceHolder.view?.fit() } }
            }
        }
        .frame(height: 32)
    }
}

// MARK: Plan

private struct PlanPage: View {
    @Bindable var model: PlanModel
    let holder: CanvasHolder
    private static let tools: [(Tool, String, String, String)] = [
        (.select, "cursorarrow", "Select", "Select and move (V)"), (.room, "square.dashed", "Room", "Draw a room by two corners (R)"), (.wall, "line.diagonal", "Wall", "Draw walls (W)"),
        (.opening(.door), "door.left.hand.open", "Door", "Add a door (D)"), (.opening(.window), "window.vertical.closed", "Window", "Add a window (F)"), (.opening(.opening), "rectangle.portrait", "Opening", "Add an opening without a door (O)"),
        (.dimension, "ruler", "Measure", "Add a dimension (M)"), (.note, "textformat", "Text", "Add a text (T)"),
    ]
    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 4) {
                ForEach(Self.tools, id: \.0) { t, symbol, name, help in
                    let on = model.tool == t
                    Button { model.tool = t; holder.focus() } label: {
                        VStack(spacing: 2) { Image(systemName: symbol).font(.system(size: 15)).frame(height: 19); Text(name).font(.system(size: 10.5, weight: on ? .semibold : .regular)).fixedSize() }
                            .frame(minWidth: 46, maxWidth: 62).frame(height: 42).background(.white.opacity(on ? 0.32 : 0.09), in: .rect(cornerRadius: 9)).overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.white.opacity(on ? 0.6 : 0.08))).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help(help).accessibilityLabel(help).accessibilityAddTraits(on ? .isSelected : [])
                }
                Spacer(minLength: 6)
                if model.tool == .wall || model.tool == .room { walls }
            }
            CanvasView(model: model, holder: holder)
                .clipShape(.rect(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Tone.edge))
        }
    }
    private var walls: some View {
        HStack(spacing: 6) {
            Pick("Wall", model.usesOuter, [("Inner wall", false), ("Outer wall", true)], inTable: true) { model.usesOuter = $0 }.frame(width: 104)
            ValueEntry(title: "Thickness of the next wall", value: model.wallThickness, inTable: true, isNeeded: true, show: { model.text($0) }, read: { Lengths.read($0, model.project.unit, in: Limits.thickness) }, set: { if let v = $0 { model.wallThickness = v }; return nil }, tell: { model.say($0) })
                .frame(width: 78).id(model.usesOuter)
        }
    }
}

// MARK: 3D

private struct SpacePage: View {
    @Bindable var model: PlanModel
    let holder: SpaceHolder
    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Choice("View", ["From outside", "Walk"], model.walks ? 1 : 0, hasTitle: false) { model.walks = $0 == 1; focus() }.frame(width: 220)
                if model.project.floors.count > 1 { Toggle("With the floors below", isOn: $model.showsAllFloors).toggleStyle(.checkbox).font(.system(size: 13)) }
                Spacer()
                Text(model.walks ? "Arrows or W A S D to walk, drag to look around" : "Drag to turn, scroll to move, pinch to zoom").font(.system(size: 12)).foregroundStyle(Tone.secondary).lineLimit(1)
            }
            .frame(height: 42)
            ZStack {
                SpaceFrame(model: model, holder: holder, allFloors: model.showsAllFloors, walks: model.walks)
                if model.floor.walls.isEmpty, model.floor.things.isEmpty { Text("Nothing is drawn on this floor yet.").font(.system(size: 14)).padding(12).background(.black.opacity(0.55), in: .rect(cornerRadius: 10)) }
            }
            .clipShape(.rect(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Tone.edge))
        }
        .onAppear { focus() }
    }
    private func focus() { Task { if let v = holder.view { v.window?.makeFirstResponder(v) } } }
}
