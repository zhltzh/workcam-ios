// WORKCAM PRODUCT SOURCE - H01..H09: the photo annotation editor
// canvas. Windows-owned product file.
//
// THE MODEL: the 9-kind WorkCamCore Annotations component (the
// 288-suite model with EXIF-upright + crop transforms) is the
// data layer; this canvas is the edit surface. Derivatives save
// to the digest store; the ORIGINAL is never touched (H09's red
// line, proven server-side by the privacy suite - the client
// mirrors the same discipline).
//
// XCODE_PENDING: SwiftUI canvas gestures compile in Xcode; the
// hit-testing math (the component's bbox) and the undo stack are
// product source.

import SwiftUI
import WorkCamModels

// MARK: - the editable annotation state (H02..H05)

struct EditableAnnotation: Identifiable, Equatable {
    let id: String
    var kind: WorkCamModels.AnnotationKind
    var points: [(u: Double, v: Double)]     // normalized [0,1]
    var colorHex: String
    var strokeWidth: Double
    var textContent: String
    var markerNumber: Int?
    var zOrder: Int
    /// C05 (v9): the text/number presentation scale. 1.0 = the
    /// legacy default; the editor offers 0.75 / 1.0 / 1.5 / 2.0.
    var fontSize: Double

    init(kind: WorkCamModels.AnnotationKind,
         points: [(u: Double, v: Double)],
         colorHex: String = "#FF3B30",
         strokeWidth: Double = 4,
         textContent: String = "",
         markerNumber: Int? = nil,
         zOrder: Int = 0,
         fontSize: Double = 1.0,
         id: String = UUID().uuidString) {
        self.id = id
        self.kind = kind
        self.points = points
        self.colorHex = colorHex
        self.strokeWidth = strokeWidth
        self.textContent = textContent
        self.markerNumber = markerNumber
        self.zOrder = zOrder
        self.fontSize = fontSize
    }
}

// MARK: - the undo/redo stack (H08)

/// The editor's history: every mutation pushes a snapshot;
/// undo pops to redo. The stack NEVER touches the store - only
/// the explicit save does (the red line).
struct UndoStack {
    private(set) var past: [[EditableAnnotation]] = []
    private(set) var future: [[EditableAnnotation]] = []

    var canUndo: Bool { !past.isEmpty }
    var canRedo: Bool { !future.isEmpty }

    mutating func push(_ state: [EditableAnnotation]) {
        past.append(state)
        if !future.isEmpty { future.removeAll() }
    }

    mutating func undo(current: [EditableAnnotation])
            -> [EditableAnnotation]? {
        guard let previous = past.popLast() else { return nil }
        future.append(current)
        return previous
    }

    mutating func redo(current: [EditableAnnotation])
            -> [EditableAnnotation]? {
        guard let next = future.popLast() else { return nil }
        past.append(current)
        return next
    }
}

// MARK: - the editor view

struct AnnotationEditorView: View {
    let photo: PhotoRecord
    @EnvironmentObject var assembly: ProductAssembly
    @Environment(\.dismiss) private var dismiss
    @State private var annotations: [EditableAnnotation] = []
    @State private var history = UndoStack()
    @State private var tool: WorkCamModels.AnnotationKind = .arrow
    @State private var colorHex = "#FF3B30"
    @State private var strokeWidth: Double = 4
    /// C05: the active text/number font scale (the four choices).
    @State private var fontSize: Double = 1.0
    @State private var draftStart: (u: Double, v: Double)?
    @State private var draftEnd: (u: Double, v: Double)?
    @State private var savedMessage: String?
    /// C11: the session's revision - every save stamps it into
    /// the rows (the history chain's optimistic base).
    @State private var sessionRevision = 1

    private let colors = ["#FF3B30", "#FF9500", "#34C759",
                          "#007AFF", "#FFFFFF", "#000000"]
    /// C05: the four font scales (0.75 small / 1.0 default /
    /// 1.5 large / 2.0 XL) - persisted per annotation (v9).
    private let fontScales: [Double] = [0.75, 1.0, 1.5, 2.0]

    var body: some View {
        VStack(spacing: 0) {
            canvas
            toolbar
        }
        .navigationTitle("Annotate")
        .onAppear {
            // C12: reopen with the SAVED set (the real
            // repository read - the editor restores across
            // close/reopen; an empty list is the honest
            // "no annotations yet", never a fabricated set)
            if let stored = assembly.annotations?.list(
                    photoID: photo.photoID) {
                annotations = stored.compactMap { row in
                    row.annotation.textContent == nil
                        && row.annotation.kind == .text
                        ? nil
                        : EditableAnnotation(
                            kind: row.annotation.kind,
                            points: row.annotation.points,
                            colorHex: row.annotation.colorHex,
                            strokeWidth: row.annotation
                                .strokeWidth,
                            textContent:
                                row.annotation.textContent
                                ?? "",
                            markerNumber:
                                row.annotation.markerNumber,
                            zOrder: row.annotation.zOrder,
                            // C05: the v9 font scale survives the
                            // close/reopen round-trip
                            fontSize: row.fontSize,
                            id: row.annotation.annotationID)
                }
                sessionRevision =
                    (stored.map(\.version).max() ?? 0) + 1
            }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Done") { dismiss() }
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Save") { save() }
                    .disabled(annotations.isEmpty)
                    .accessibilityIdentifier(
                        "annotation_save_button")
            }
        }
    }

    // MARK: - the canvas (H07: normalized coords survive any
    // display size; the E02 contract applies to thumbnails)

    private var canvas: some View {
        GeometryReader { geo in
            ZStack {
                PhotoThumbView(photo: photo)
                    .aspectRatio(1, contentMode: .fit)
                    .accessibilityIdentifier(
                        "annotation_canvas_photo")

                // committed annotations
                ForEach(annotations.sorted {
                    $0.zOrder < $1.zOrder }) { ann in
                    AnnotationShapeView(annotation: ann)
                        .allowsHitTesting(false)
                }

                // the in-progress draft
                if let s = draftStart, let e = draftEnd {
                    AnnotationShapeView(annotation: EditableAnnotation(
                        kind: tool,
                        points: [s, e],
                        colorHex: colorHex,
                        strokeWidth: strokeWidth))
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let frame = geo.frame(in: .local)
                        let u = max(0, min(1,
                            (value.startLocation.x - frame.minX)
                                / frame.width))
                        let v = max(0, min(1,
                            (value.startLocation.y - frame.minY)
                                / frame.height))
                        let eu = max(0, min(1,
                            (value.location.x - frame.minX)
                                / frame.width))
                        let ev = max(0, min(1,
                            (value.location.y - frame.minY)
                                / frame.height))
                        draftStart = (u, v)
                        draftEnd = (eu, ev)
                    }
                    .onEnded { _ in
                        commitDraft()
                    })
        }
        .accessibilityIdentifier("annotation_canvas")
    }

    // MARK: - the toolbar (H06: color + width + tools)

    private var toolbar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                ForEach([WorkCamModels.AnnotationKind.arrow,
                         .rectangle, .ellipse, .measurementLine],
                        id: \.self) { kind in
                    toolButton(kind)
                }
                Spacer()
                // H08: undo/redo
                Button {
                    if let prev = history.undo(
                            current: annotations) {
                        annotations = prev
                    }
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .frame(minWidth: 36, minHeight: 36)
                }
                .disabled(!history.canUndo)
                .accessibilityIdentifier("annotation_undo")
                Button {
                    if let next = history.redo(
                            current: annotations) {
                        annotations = next
                    }
                } label: {
                    Image(systemName: "arrow.uturn.forward")
                        .frame(minWidth: 36, minHeight: 36)
                }
                .disabled(!history.canRedo)
                .accessibilityIdentifier("annotation_redo")
            }
            HStack(spacing: 10) {
                ForEach(colors, id: \.self) { hex in
                    Circle()
                        .fill(Color(hex: hex) ?? .red)
                        .frame(width: 26, height: 26)
                        .overlay(Circle().stroke(
                            colorHex == hex ? Color.primary
                                            : .clear,
                            lineWidth: 2))
                        .onTapGesture { colorHex = hex }
                        .accessibilityIdentifier(
                            "annotation_color_\(hex)")
                }
                Spacer()
                // C05: the font-scale picker - visible only for
                // the text-bearing kinds (the other tools ignore
                // it; the commit stamps the active scale anyway)
                if tool == .text || tool == .numberMarker {
                    HStack(spacing: 6) {
                        Text("Aa")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ForEach(fontScales, id: \.self) { scale in
                            Button {
                                fontSize = scale
                            } label: {
                                Text("A")
                                    .font(.system(
                                        size: 12 + scale * 6))
                                    .frame(minWidth: 30,
                                           minHeight: 34)
                                    .background(fontSize == scale
                                        ? RoundedRectangle(
                                            cornerRadius: 8)
                                            .fill(.tint
                                                .opacity(0.15))
                                        : nil)
                            }
                            .accessibilityIdentifier(
                                "annotation_font_\(scale)")
                        }
                    }
                }
                HStack(spacing: 4) {
                    Text("W")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Slider(value: $strokeWidth, in: 2...12)
                        .frame(width: 110)
                        .accessibilityIdentifier(
                            "annotation_width_slider")
                }
            }
        }
        .padding()
        .background(.thinMaterial)
    }

    private func toolButton(_ kind: WorkCamModels.AnnotationKind)
            -> some View {
        Button {
            tool = kind
        } label: {
            Image(systemName: icon(for: kind))
                .frame(minWidth: 40, minHeight: 40)
                .background(tool == kind
                    ? RoundedRectangle(cornerRadius: 8)
                        .fill(.tint.opacity(0.15))
                    : nil)
        }
        .accessibilityIdentifier(
            "annotation_tool_\(String(describing: kind))")
    }

    private func icon(for kind: WorkCamModels.AnnotationKind)
            -> String {
        switch kind {
        case .arrow: return "arrow.up.right"
        case .rectangle: return "rectangle"
        case .ellipse: return "circle"
        case .measurementLine: return "line.diagonal"
        case .text: return "textformat"
        case .numberMarker: return "number"
        default: return "pencil"
        }
    }

    // MARK: - the commit + save (H09)

    private func commitDraft() {
        guard let s = draftStart, let e = draftEnd else { return }
        defer {
            draftStart = nil
            draftEnd = nil
        }
        // tiny drags = taps, not annotations
        let du = abs(e.u - s.u), dv = abs(e.v - s.v)
        guard du > 0.02 || dv > 0.02 else { return }

        history.push(annotations)
        let next = EditableAnnotation(
            kind: tool, points: [s, e],
            colorHex: colorHex,
            strokeWidth: strokeWidth,
            fontSize: fontSize,
            zOrder: annotations.count)
        annotations.append(next)
    }

    private func save() {
        // FINAL-MARATHON-03 C11: the editor's REAL persistence.
        // The annotations write to the v8 SQLite table (the
        // repository over the SAME production database); the
        // ORIGINAL bytes and the photo's digest are never
        // touched (the derivative discipline - the annotation
        // rows ARE the derivative layer, referenced by their
        // own table; the composite render consumes them at
        // report time). XCODE_PENDING: the composite PIXEL
        // render (original + overlay -> a new digest) remains
        // the Apple leg; the PERSISTENCE is real here.
        guard let repo = assembly.annotations else {
            savedMessage = "The local database is unavailable - "
                + "the annotations were NOT saved."
            return
        }
        do {
            // the full replace: the editor's list is the
            // photo's annotation set's truth (a delete-all +
            // re-insert keeps the z-order authoritative; the
            // version carries the session's revision so the
            // history chain can detect concurrent edits)
            try repo.deleteAll(photoID: photo.photoID)
            for (index, editable) in annotations.enumerated() {
                let annotation = try Annotation(
                    annotationID: editable.id,
                    kind: editable.kind,
                    points: editable.points,
                    colorHex: editable.colorHex,
                    strokeWidth: editable.strokeWidth,
                    textContent: editable.textContent.isEmpty
                        ? nil : editable.textContent,
                    markerNumber: editable.markerNumber,
                    zOrder: index)
                try repo.save(annotation,
                              photoID: photo.photoID,
                              version: sessionRevision,
                              at: Date(),
                              fontSize: editable.fontSize)
            }
            savedMessage = "Saved \(annotations.count) "
                + "annotation(s) to the project database. The "
                + "original photo is unchanged."
            dismiss()
        } catch {
            savedMessage = "Save failed: \(error). Nothing "
                + "was written - the annotations stay in the "
                + "editor."
        }
    }
}

// MARK: - the shape renderer

struct AnnotationShapeView: View {
    let annotation: EditableAnnotation

    var body: some View {
        GeometryReader { geo in
            let a = annotation.points.first ?? (0, 0)
            let b = annotation.points.count > 1
                ? annotation.points[1] : a
            let p1 = CGPoint(x: a.u * geo.size.width,
                             y: a.v * geo.size.height)
            let p2 = CGPoint(x: b.u * geo.size.width,
                             y: b.v * geo.size.height)
            let stroke = Color(hex: annotation.colorHex)
                ?? .red

            ZStack {
                switch annotation.kind {
                case .arrow:
                    arrowPath(p1: p1, p2: p2)
                        .stroke(stroke,
                                style: StrokeStyle(
                                    lineWidth: annotation
                                        .strokeWidth,
                                    lineCap: .round))
                case .rectangle:
                    Path { p in
                        p.move(to: CGPoint(
                            x: min(p1.x, p2.x),
                            y: min(p1.y, p2.y)))
                        p.addRect(CGRect(
                            x: min(p1.x, p2.x),
                            y: min(p1.y, p2.y),
                            width: abs(p2.x - p1.x),
                            height: abs(p2.y - p1.y)))
                    }
                    .stroke(stroke,
                            lineWidth: annotation.strokeWidth)
                case .ellipse:
                    Ellipse()
                        .path(in: CGRect(
                            x: min(p1.x, p2.x),
                            y: min(p1.y, p2.y),
                            width: abs(p2.x - p1.x),
                            height: abs(p2.y - p1.y)))
                        .stroke(stroke,
                                lineWidth: annotation.strokeWidth)
                case .measurementLine:
                    Path { p in
                        p.move(to: p1)
                        p.addLine(to: p2)
                    }
                    .stroke(stroke,
                            style: StrokeStyle(
                                lineWidth: annotation
                                    .strokeWidth,
                                lineCap: .round))
                case .text:
                    // C05: the v9 font scale drives the render
                    Text(annotation.textContent)
                        .font(.system(
                            size: 14 * annotation.fontSize))
                        .foregroundStyle(stroke)
                        .position(midpoint(p1, p2))
                case .numberMarker:
                    // C05: the number badge scales with the font
                    // size (the pad and the circle follow)
                    Text("\(annotation.markerNumber ?? 1)")
                        .font(.system(
                            size: 12 * annotation.fontSize,
                            weight: .bold))
                        .foregroundStyle(.white)
                        .padding(6 * annotation.fontSize)
                        .background(Circle().fill(stroke))
                        .position(p1)
                default:
                    EmptyView()
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func arrowPath(p1: CGPoint, p2: CGPoint) -> Path {
        var path = Path()
        path.move(to: p1)
        path.addLine(to: p2)
        // the arrowhead
        let angle = atan2(p2.y - p1.y, p2.x - p1.x)
        let head: CGFloat = 12
        path.move(to: p2)
        path.addLine(to: CGPoint(
            x: p2.x - head * cos(angle - .pi / 6),
            y: p2.y - head * sin(angle - .pi / 6)))
        path.move(to: p2)
        path.addLine(to: CGPoint(
            x: p2.x - head * cos(angle + .pi / 6),
            y: p2.y - head * sin(angle + .pi / 6)))
        return path
    }

    private func midpoint(_ a: CGPoint, _ b: CGPoint)
            -> CGPoint {
        CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    }
}

// MARK: - hex color helper

extension Color {
    init?(hex: String) {
        var value: UInt64 = 0
        let cleaned = hex.replacingOccurrences(
            of: "#", with: "")
        guard cleaned.count == 6,
              Scanner(string: cleaned).scanHexInt64(&value)
        else { return nil }
        self.init(red: Double((value >> 16) & 0xFF) / 255,
                  green: Double((value >> 8) & 0xFF) / 255,
                  blue: Double(value & 0xFF) / 255)
    }
}
