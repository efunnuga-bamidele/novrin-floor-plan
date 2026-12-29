import FloorCore
import NovrinUI
import PDFKit
import SwiftUI

/// All rooms with their areas.
struct RoomsPage: View {
    let model: PlanModel
    let actions: DocumentActions
    var body: some View {
        let p = model.project, all = Lists.rooms(p, model.shapes), failed = Lists.failed(p, model.shapes)
        PaperPanel {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(all.count == 1 ? "1 room" : "\(all.count) rooms").font(.system(size: 17, weight: .semibold)).foregroundStyle(Tone.ink)
                    Spacer()
                    Button("Save as CSV…") { actions.export(.rooms) }.buttonStyle(PaperButton()).disabled(all.isEmpty)
                }
                .padding(.bottom, 10)
                if !failed.isEmpty { Text("On “\(failed.joined(separator: "”, “"))” the rooms could not be found, so they are missing here.").font(.system(size: 13, weight: .medium)).foregroundStyle(Color(hex: 0xC22B20)).padding(.bottom, 8) }
                row("Floor", "Room", "Floor area", "Outline", isHead: true)
                GeometryReader { g in
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(Array(all.enumerated()), id: \.offset) { _, r in row(r.floor, r.name, Lengths.area(r.area, p.unit), model.text(r.outline)) }
                            if all.isEmpty { Text("No rooms yet. A room is a closed area between walls.").font(.system(size: 13)).foregroundStyle(Tone.inkSecondary).padding(.top, 30) } else {
                                ForEach(p.floors) { f in
                                    let mine = model.shapes[f.id]?.rooms ?? []
                                    if p.floors.count > 1, !mine.isEmpty { row(f.name, "Together", Lengths.area(mine.reduce(0) { $0 + $1.area }, p.unit), "", isSum: true) }
                                }
                                row(p.floors.count > 1 ? "All floors" : "", "All together", failed.isEmpty ? Lengths.area(all.reduce(0) { $0 + $1.area }, p.unit) : "not known", "", isSum: true)
                            }
                        }
                        .frame(width: g.size.width)
                    }
                }
                Text("Measured between the faces of the walls, as drawn. Free columns are taken off; furniture, stairs, sloping ceilings and the floor in door openings are not counted specially. Not the living space by the rules of a country. Check all measures on site.")
                    .font(.system(size: 12)).foregroundStyle(Tone.inkSecondary).fixedSize(horizontal: false, vertical: true).padding(.top, 10)
            }
            .padding(18).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .environment(\.colorScheme, .light)
    }
    private func row(_ a: String, _ b: String, _ c: String, _ d: String, isHead: Bool = false, isSum: Bool = false) -> some View {
        HStack(spacing: 10) {
            Text(a).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            Text(b).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            Text(c).monospacedDigit().frame(width: 120, alignment: .trailing)
            Text(d).monospacedDigit().frame(width: 120, alignment: .trailing)
        }
        .font(.system(size: 13, weight: isHead || isSum ? .semibold : .regular)).foregroundStyle(isHead ? Tone.inkSecondary : Tone.ink)
        .padding(.horizontal, 8).frame(height: 30).background(isSum ? Tone.rule.opacity(0.6) : .clear)
        .overlay(alignment: .bottom) { Rectangle().fill(Tone.rule).frame(height: 1) }
        .accessibilityElement(children: .combine)
    }
}

struct PrintPage: View {
    @Bindable var model: PlanModel
    let actions: DocumentActions
    @State private var pdf: PDFDocument?
    @State private var number = 0
    @State private var isOld = true
    @State private var problem: String?
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            PaperPanel { ScrollView { options.frame(width: 212).padding(14) }.scrollIndicators(.never) }.frame(width: 240).environment(\.colorScheme, .light)
            VStack(spacing: 8) {
                Group {
                    if let problem { Text(problem).font(.system(size: 14, weight: .medium)).multilineTextAlignment(.center).frame(maxWidth: 380) } else if let pdf, let page = pdf.page(at: min(number, pdf.pageCount - 1)) {
                        Image(nsImage: page.thumbnail(of: NSSize(width: 1800, height: 1800), for: .mediaBox)).resizable().interpolation(.high).scaledToFit().shadow(color: .black.opacity(0.35), radius: 12, y: 5).opacity(isOld ? 0.5 : 1)
                            .accessibilityLabel("Page \(min(number, pdf.pageCount - 1) + 1): \(page.string?.prefix(300) ?? "")")
                    } else { ProgressView() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                if problem == nil, let n = pdf?.pageCount, n > 1 {
                    let now = min(number, n - 1)
                    HStack(spacing: 12) {
                        Button { number = max(0, now - 1) } label: { Image(systemName: "chevron.left") }.disabled(now == 0).accessibilityLabel("Page before")
                        Text("Page \(now + 1) of \(n)").monospacedDigit().font(.system(size: 13))
                        Button { number = min(n - 1, now + 1) } label: { Image(systemName: "chevron.right") }.disabled(now >= n - 1).accessibilityLabel("Next page")
                    }
                    .buttonStyle(.chip)
                }
            }
        }
        .task(id: Key(revision: model.revision, options: model.paper)) {
            isOld = true
            // Not for every key press
            if pdf != nil { try? await Task.sleep(for: .milliseconds(200)) }
            guard !Task.isCancelled else { return }
            let p = model.project, s = model.shapes, o = model.paper
            let r = await Task.detached(priority: .userInitiated) { () -> Result<Data, Trouble> in do throws(Trouble) { return .success(try Paper.pdf(p, s, o)) } catch { return .failure(error) } }.value
            guard !Task.isCancelled else { return }
            switch r { case .success(let d): pdf = PDFDocument(data: d); problem = nil; case .failure(let t): problem = t.text }
            isOld = false
        }
        .onChange(of: model.paper) { number = 0 }
    }
    private struct Key: Equatable { let revision: Int, options: PaperOptions }
    private var options: some View {
        let p = model.project, best = Paper.best(p, model.shapes, model.paper)
        return VStack(alignment: .leading, spacing: 11) {
            Pick("Scale", model.paper.scale, Paper.scales.map { (Paper.title($0), $0) }) { model.paper.scale = $0 }
            if best != model.paper.scale { Button { model.paper.scale = best } label: { Text("One Page: \(Paper.title(best))").frame(maxWidth: .infinity) }.buttonStyle(PaperButton()) }
            Pick("Paper", model.paper.paper, PaperSize.allCases.map { ($0.title, $0) }) { model.paper.paper = $0 }
            Pick("Direction", model.paper.turn, PaperOptions.Turn.allCases.map { ($0.title, $0) }) { model.paper.turn = $0 }
            if p.floors.count > 1 { Pick("Floors", model.paper.floor, [("All floors", nil)] + p.floors.map { ($0.name.isEmpty ? "Floor" : $0.name, Optional($0.id)) }) { model.paper.floor = $0 } }
            VStack(alignment: .leading, spacing: 5) {
                Toggle("Furniture", isOn: $model.paper.things); Toggle("Electrical points", isOn: $model.paper.electric); Toggle("Dimensions", isOn: $model.paper.dimensions)
                Toggle("Colours", isOn: $model.paper.colours); Toggle("Picture of the old plan", isOn: $model.paper.underlay); Toggle("Page with the room list", isOn: $model.paper.roomList)
            }
            .toggleStyle(.checkbox).font(.system(size: 12.5)).foregroundStyle(Tone.ink)
            VStack(spacing: 7) {
                Button { actions.print() } label: { Text("Print…").frame(maxWidth: .infinity) }
                Button { actions.export(.pdf) } label: { Text("Save as PDF…").frame(maxWidth: .infinity) }
                Button { actions.export(.picture) } label: { Text("Floor as Picture…").frame(maxWidth: .infinity) }
                Button { actions.export(.dxf) } label: { Text("Floor as DXF…").frame(maxWidth: .infinity) }
            }
            .buttonStyle(PaperButton()).padding(.top, 2)
            Hint("Every page has a check line of \(model.paper.paper == .letter || model.paper.paper == .tabloid ? "4 inches" : "100 mm"). Measure it on the paper.")
        }
    }
}
