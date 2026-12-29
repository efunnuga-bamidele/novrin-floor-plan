import AppKit
import FloorCore
import NovrinUI
import PDFKit
import UniformTypeIdentifiers

/// A window with one plan.
@MainActor final class DocumentWindow: NSObject, NSWindowDelegate {
    let model: PlanModel
    let keeper: Keeper
    let holder = CanvasHolder(), spaceHolder = SpaceHolder()
    let window: NSWindow
    var onClose: (DocumentWindow) -> Void = { _ in }
    /// Asks for a place. Tests answer by themselves.
    var askPlace: (NSSavePanel) -> URL? = { $0.runModal() == .OK ? $0.url : nil }
    var askFile: (NSOpenPanel) -> URL? = { $0.runModal() == .OK ? $0.url : nil }
    var ask: (NSAlert) -> NSApplication.ModalResponse = { $0.runModal() }
    /// Is this file open in another window?
    var isOpenElsewhere: (URL) -> Bool = { _ in false }
    static let type = UTType(filenameExtension: FileFormat.ending) ?? .json

    init(_ model: PlanModel, _ keeper: Keeper) {
        self.model = model
        self.keeper = keeper
        let actions = DocumentActions()
        window = AppWindow.make(title: "Novrin Floor Plan", minimum: NSSize(width: 1100, height: 680), content: RootView(model: model, keeper: keeper, holder: holder, spaceHolder: spaceHolder, actions: actions))
        super.init()
        window.delegate = self
        window.tabbingMode = .disallowed
        actions.save = { [weak self] in self?.save() }
        actions.saveAs = { [weak self] in self?.saveAs() }
        actions.replace = { [weak self] in guard let self, let url = keeper.url else { return }; keeper.save(as: url); named() }
        actions.readAgain = { [weak self] in self?.readAgain() }
        actions.export = { [weak self] in self?.export($0) }
        actions.print = { [weak self] in self?.printPages() }
        actions.choosePicture = { [weak self] in self?.choosePicture() }
        named()
    }
    func show(after other: NSWindow? = nil) {
        if let other { window.setFrameOrigin(NSPoint(x: other.frame.minX + 26, y: other.frame.minY - 26)) }
        window.makeKeyAndOrderFront(nil)
        ready()
    }
    func ready() {
        window.contentView?.layoutSubtreeIfNeeded()
        holder.canvas?.fit()
        holder.focus()
    }
    private func named() {
        window.title = keeper.name
        window.representedURL = keeper.url
        if let url = keeper.url { NSDocumentController.shared.noteNewRecentDocumentURL(url) }
    }

    // MARK: Saving

    /// Text that is still being composed goes into the plan first.
    private func endTyping() { if window.firstResponder is NSText { window.makeFirstResponder(nil) } }
    @discardableResult func save() -> Bool {
        endTyping()
        if keeper.url == nil || keeper.problem?.kind == .gone { return saveAs() }
        return keeper.saveNow()
    }
    @discardableResult func saveAs() -> Bool {
        endTyping()
        let p = NSSavePanel()
        p.allowedContentTypes = [Self.type]
        p.nameFieldStringValue = keeper.name
        if let url = keeper.url { p.directoryURL = url.deletingLastPathComponent() }
        guard let url = askPlace(p) else { return false }
        guard !isOpenElsewhere(url) else { alert("“\(url.lastPathComponent)” is open in another window.", "Choose another name, or close that window first."); return false }
        let done = keeper.save(as: url)
        if done { named() }
        return done
    }
    private func readAgain() {
        do throws(Trouble) { try keeper.readAgain() } catch { alert("The file cannot be opened.", error.text + " Your plan is still here.") }
    }
    private func alert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        _ = ask(a)
    }

    /// True when the window may go: everything is in a file, or the user does not want it.
    func mayClose() -> Bool {
        endTyping()
        model.drop()
        if keeper.url != nil, keeper.saveNow() { return true }
        guard keeper.hasUnsaved else { return true }
        let a = NSAlert()
        a.messageText = "Save “\(keeper.name)”?"
        a.informativeText = keeper.problem?.text ?? "The plan is not in a file yet. If you do not save it, it will be lost."
        a.addButton(withTitle: "Save…")
        a.addButton(withTitle: "Cancel")
        a.addButton(withTitle: "Delete Changes").hasDestructiveAction = true
        window.deminiaturize(nil)
        return switch ask(a) { case .alertFirstButtonReturn: saveAs(); case .alertThirdButtonReturn: true; default: false }
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool { mayClose() }
    func windowWillClose(_ notification: Notification) { keeper.finish(); onClose(self) }

    // MARK: Picture under the plan

    func choosePicture() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.image, .pdf]
        p.message = "Choose a picture or a PDF of an old plan. It is copied into your plan."
        guard let url = askFile(p) else { return }
        takePicture(url)
    }
    func takePicture(_ url: URL) {
        model.page = .plan
        model.tab = .plan
        // About as wide as what is seen now, until its scale is set
        let wide = min(100_000, max(1000, (holder.canvas?.visible.width ?? 12_500) * 0.8)), middle = holder.canvas?.centre ?? .zero, floor = model.floorID
        model.say("Reading “\(url.lastPathComponent)”…")
        Task {
            let r = await Task.detached(priority: .userInitiated) { () -> Result<Underlay, Trouble> in do throws(Trouble) { return .success(try Pictures.underlay(url, wide: wide)) } catch { return .failure(error) } }.value
            switch r {
            case .success(let u): model.show(floor: floor); model.setUnderlay(u, middle: middle)
            case .failure(let t): model.say(""); alert("The picture cannot be used.", t.text)
            }
        }
    }

    // MARK: Export

    enum Kind { case pdf, picture, dxf, rooms }
    func data(_ k: Kind) throws -> Data {
        let p = model.project, f = model.floor, s = model.shapes
        switch k {
        case .pdf: return try Paper.pdf(p, s, model.paper)
        case .dxf: return DXF.write(f, s[f.id] ?? FloorShape(f), p.unit)
        case .rooms: return Lists.csv(Lists.rows(p, s))
        case .picture:
            guard let i = Paper.picture(p, f, s[f.id] ?? FloorShape(f), model.paper), let d = NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:]) else { throw Trouble(.disk, "The picture could not be made.") }
            return d
        }
    }
    func export(_ k: Kind) {
        endTyping()
        let p = NSSavePanel(), floor = model.project.floors.count > 1 ? " " + model.floor.name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-") : ""
        p.allowedContentTypes = [k == .pdf ? .pdf : k == .picture ? .png : k == .rooms ? .commaSeparatedText : UTType(filenameExtension: "dxf") ?? .data]
        p.nameFieldStringValue = keeper.name + (k == .rooms ? " rooms" : k == .pdf ? "" : floor)
        do {
            let d = try data(k)
            guard let url = askPlace(p) else { return }
            try d.write(to: url, options: .atomic)
            model.say("Saved as “\(url.lastPathComponent)”.")
        } catch { alert("The export did not work.", (error as? Trouble)?.text ?? error.localizedDescription) }
    }
    /// Always true to scale: printing never makes the page smaller or larger.
    func printing(_ info: NSPrintInfo = .shared) -> NSPrintOperation? {
        guard let d = try? data(.pdf), let pages = PDFDocument(data: d), let first = pages.page(at: 0)?.bounds(for: .mediaBox).size else { return nil }
        let info = info.copy() as! NSPrintInfo
        info.topMargin = 0; info.bottomMargin = 0; info.leftMargin = 0; info.rightMargin = 0
        info.scalingFactor = 1
        // Upright paper; lying pages are turned
        info.orientation = .portrait
        info.paperSize = NSSize(width: min(first.width, first.height), height: max(first.width, first.height))
        let op = pages.printOperation(for: info, scalingMode: .pageScaleNone, autoRotate: true)
        op?.jobTitle = keeper.name
        return op
    }
    func printPages() {
        endTyping()
        do { _ = try data(.pdf) } catch { return alert("This cannot be printed.", (error as? Trouble)?.text ?? error.localizedDescription) }
        printing()?.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
    }
}
