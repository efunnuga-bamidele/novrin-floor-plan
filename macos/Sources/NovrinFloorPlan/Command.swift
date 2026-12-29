import AppKit
import FloorCore

/// Everything in the menu bar that belongs to the plan. The File menu is made in main.swift.
enum Command: Int, CaseIterable {
    case duplicate = 1, delete, selectAll, turn, turnBack, flip
    case select, wall, room, door, window, opening, dimension, text
    case addFloor, copyFloor, picture, setScale
    case plan, space, rooms, print, selected, settings, checks, things, electric, dimensions, below, snap, zoomIn, zoomOut, fit, goBack

    private var look: (String, String, NSEvent.ModifierFlags) {
        switch self {
        case .duplicate: ("Duplicate", "d", .command)
        case .delete: ("Delete", "\u{8}", [])
        case .selectAll: ("Select Everything on This Floor", "a", [.command, .shift])
        case .turn: ("Turn Right by 90°", "r", .command)
        case .turnBack: ("Turn Left by 90°", "r", [.command, .shift])
        case .flip: ("Open the Door Another Way", "", [])
        case .select: ("Select and Move", "", [])
        case .wall: ("Draw Walls", "", [])
        case .room: ("Draw a Room", "", [])
        case .door: ("Add a Door", "", [])
        case .window: ("Add a Window", "", [])
        case .opening: ("Add an Opening", "", [])
        case .dimension: ("Add a Dimension", "", [])
        case .text: ("Add a Text", "", [])
        case .addFloor: ("Add an Empty Floor", "", [])
        case .copyFloor: ("Add a Floor with the Same Walls", "", [])
        case .picture: ("Picture of an Old Plan…", "", [])
        case .setScale: ("Set the Scale of the Picture", "", [])
        case .plan: ("Plan", "1", .command)
        case .space: ("3D", "2", .command)
        case .rooms: ("Rooms", "3", .command)
        case .print: ("Print", "4", .command)
        case .selected: ("Show Selected", "1", [.command, .option])
        case .settings: ("Show Plan and Floors", "2", [.command, .option])
        case .checks: ("Show Checks", "3", [.command, .option])
        case .things: ("Furniture", "", [])
        case .electric: ("Electrical Points", "", [])
        case .dimensions: ("Dimensions", "", [])
        case .below: ("Floor Below", "", [])
        case .snap: ("Catch on Walls and Lines", "", [])
        case .zoomIn: ("Zoom In", "+", .command)
        case .zoomOut: ("Zoom Out", "-", .command)
        case .fit: ("Whole Plan", "0", .command)
        case .goBack: ("Go Back to How It Was Opened", "", [])
        }
    }
    @MainActor func item() -> NSMenuItem {
        let (title, key, flags) = look, i = NSMenuItem(title: title, action: #selector(AppDelegate.command(_:)), keyEquivalent: key)
        i.keyEquivalentModifierMask = flags
        i.tag = rawValue
        return i
    }
    @MainActor static func menus() -> [NSMenuItem] {
        func menu(_ title: String, _ groups: [[Command]]) -> NSMenuItem {
            let m = NSMenu(title: title)
            for (n, g) in groups.enumerated() { if n > 0 { m.addItem(.separator()) }; g.forEach { m.addItem($0.item()) } }
            let holder = NSMenuItem()
            holder.submenu = m
            return holder
        }
        return [menu("Draw", [[.select], [.room, .wall], [.door, .window, .opening], [.dimension, .text], [.picture, .setScale]]),
                menu("Plan", [[.selectAll, .duplicate], [.turn, .turnBack, .flip], [.addFloor, .copyFloor], [.delete]]),
                menu("View", [[.plan, .space, .rooms, .print], [.selected, .settings, .checks], [.things, .electric, .dimensions, .below, .snap], [.zoomIn, .zoomOut, .fit]])]
    }
    private var tool: Tool? {
        switch self { case .select: .select; case .wall: .wall; case .room: .room; case .door: .opening(.door); case .window: .opening(.window); case .opening: .opening(.opening); case .dimension: .dimension; case .text: .note; case .setScale: .scale; default: nil }
    }
    /// A tick in the menu; nil when it is not something that is on or off.
    @MainActor func isOn(_ m: PlanModel) -> Bool? {
        switch self {
        case .things: m.showsThings
        case .electric: m.showsElectric
        case .dimensions: m.showsDimensions
        case .below: m.showsBelow
        case .snap: m.snaps
        default: tool.map { m.page == .plan && m.tool == $0 }
        }
    }
    @MainActor func isPossible(_ m: PlanModel, typing: Bool) -> Bool {
        // Delete belongs to the text that is being typed
        if typing, [.delete, .duplicate, .selectAll, .turn, .turnBack].contains(self) { return false }
        if m.showsStart { return false }
        switch self {
        case .duplicate: return m.page == .plan && m.canDuplicate
        case .delete: return m.page == .plan && m.canDelete
        case .turn, .turnBack: let f = m.floor; return m.page == .plan && m.picked.contains { f.thing($0) != nil || f.note($0) != nil }
        case .flip: return m.page == .plan && m.floor.opening(m.one).map { $0.kind != .window && $0.kind != .opening } ?? false
        case .setScale: return m.floor.underlay != nil
        case .addFloor, .copyFloor: return m.project.floors.count < Limits.floors
        case .zoomIn, .zoomOut, .fit: return m.page == .plan || m.page == .space
        case .goBack: return m.revision > 0 && m.canGoBack
        default: return true
        }
    }
    @MainActor func run(_ m: PlanModel, _ d: DocumentWindow) {
        if let tool { m.page = .plan; m.tool = tool; return }
        let canvas = d.holder.canvas, space = d.spaceHolder.view
        switch self {
        case .duplicate: m.duplicate()
        case .delete: m.delete()
        case .selectAll: m.page = .plan; m.pickAll()
        case .turn: m.turn(90)
        case .turnBack: m.turn(-90)
        case .flip: m.flip()
        case .addFloor: m.addFloor(copyWalls: false)
        case .copyFloor: m.addFloor(copyWalls: true)
        case .picture: d.choosePicture()
        case .plan: m.page = .plan
        case .space: m.page = .space
        case .rooms: m.page = .rooms
        case .print: m.page = .print
        case .selected: m.page = .plan; m.tab = .selected
        case .settings: m.tab = .plan
        case .checks: m.tab = .checks
        case .things: m.showsThings.toggle()
        case .electric: m.showsElectric.toggle()
        case .dimensions: m.showsDimensions.toggle()
        case .below: m.showsBelow.toggle()
        case .snap: m.snaps.toggle()
        case .zoomIn: if m.page == .space { space?.zoom(0.8) } else { canvas?.zoom(by: 1.25) }
        case .zoomOut: if m.page == .space { space?.zoom(1.25) } else { canvas?.zoom(by: 0.8) }
        case .fit: if m.page == .space { space?.fit() } else { canvas?.fit() }
        case .goBack: m.goBackToOpened()
        default: break
        }
    }
}
