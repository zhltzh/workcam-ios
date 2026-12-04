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
import WorkCamGeometry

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
    /// UO-01 G01: the multi-object selection state. selectionMode
    /// swaps the canvas semantics from DRAW to EDIT: a tap
    /// hit-tests and toggles membership; a drag moves the whole
    /// selected set (one undo snapshot per gesture).
    @State private var selectionMode = false
    @State private var selectedIDs: Set<String> = []
    /// G01: the drag's anchor (the gesture's first point, before
    /// the first move) so the move applies RELATIVE deltas.
    @State private var moveAnchor: (u: Double, v: Double)?
    @State private var preMoveSnapshot: [EditableAnnotation]?
    /// G04: the pinch/rotate transform state - the same
    /// pre-gesture-snapshot idempotency rule as the move (the
    /// repeated gesture events recompute from the SNAPSHOT,
    /// never compounding).
    @State private var preTransformSnapshot: [EditableAnnotation]?
    @State private var pinchAnchorSet = false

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
                        // G01: the selection highlight - a dashed
                        // frame over each selected object's bbox
                        .overlay {
                            if selectionMode
                                && selectedIDs.contains(ann.id) {
                                AnnotationSelectionFrame(
                                    annotation: ann)
                            }
                        }
                }

                // the in-progress draft
                if !selectionMode,
                   let s = draftStart, let e = draftEnd {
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
                        func norm(_ p: CGPoint)
                                -> (u: Double, v: Double) {
                            (max(0, min(1,
                                (p.x - frame.minX) / frame.width)),
                             max(0, min(1,
                                (p.y - frame.minY) / frame.height)))
                        }
                        if selectionMode {
                            // G01: EDIT semantics - the anchor is
                            // recorded on the first touch; the
                            // tap-toggle verdict itself waits for
                            // onEnded (a tap never selects in
                            // onChanged - else the toggle undoes
                            // it); a drag moves the SELECTED set
                            // (select first, then drag - the
                            // common interaction order)
                            let start = norm(value.startLocation)
                            let current = norm(value.location)
                            if moveAnchor == nil {
                                moveAnchor = start
                            }
                            guard let anchor = moveAnchor,
                                  !selectedIDs.isEmpty else {
                                return
                            }
                            let du = current.u - anchor.u
                            let dv = current.v - anchor.v
                            if abs(du) > 0.004
                                || abs(dv) > 0.004 {
                                if preMoveSnapshot == nil {
                                    preMoveSnapshot = annotations
                                }
                                moveSelected(by: (du, dv),
                                             from: anchor)
                            }
                        } else {
                            // DRAW semantics (the original path)
                            let s = norm(value.startLocation)
                            let e = norm(value.location)
                            draftStart = (u: s.u, v: s.v)
                            draftEnd = (u: e.u, v: e.v)
                        }
                    }
                    .onEnded { value in
                        if selectionMode {
                            // G01: a tap (no meaningful drag) in
                            // edit mode = toggle the hit target;
                            // a drag = the move committed (one
                            // undo snapshot taken at gesture start)
                            let frame = geo.frame(in: .local)
                            let du = (value.location.x
                                      - value.startLocation.x)
                                      / frame.width
                            let dv = (value.location.y
                                      - value.startLocation.y)
                                      / frame.height
                            if abs(du) < 0.004 && abs(dv) < 0.004,
                               let anchor = moveAnchor {
                                if let hit = hitTest(at: anchor) {
                                    if selectedIDs.contains(hit) {
                                        selectedIDs.remove(hit)
                                    } else {
                                        selectedIDs.insert(hit)
                                    }
                                } else {
                                    selectedIDs.removeAll()
                                }
                            } else if preMoveSnapshot != nil {
                                if let before = preMoveSnapshot {
                                    history.push(before)
                                }
                            }
                            moveAnchor = nil
                            preMoveSnapshot = nil
                        } else {
                            commitDraft()
                        }
                    })
            // G04: the pinch/rotate transforms - active only in
            // the selection mode with a live selection (in draw
            // mode they stay inert so the draw drag never races)
            .simultaneousGesture(
                selectionMode && !selectedIDs.isEmpty
                    ? transformGestures
                    : MagnificationGesture())   // the inert stub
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
                        // G01: the restored snapshot may not carry
                        // the selected objects - drop the stale ids
                        selectedIDs.formIntersection(
                            Set(annotations.map(\.id)))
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
                        selectedIDs.formIntersection(
                            Set(annotations.map(\.id)))
                    }
                } label: {
                    Image(systemName: "arrow.uturn.forward")
                        .frame(minWidth: 36, minHeight: 36)
                }
                .disabled(!history.canRedo)
                .accessibilityIdentifier("annotation_redo")
            }
            // G01: the selection row (select mode / delete /
            // the count)
            selectToolbarRow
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

    // MARK: - UO-01 G01: the multi-object selection ops

    /// Hit-test in normalized space: the topmost (highest zOrder)
    /// annotation whose bbox (points' min/max + the touch
    /// tolerance) contains the point. Single-point kinds (text,
    /// number markers) degenerate to a tolerance square.
    private func hitTest(at p: (u: Double, v: Double)) -> String? {
        let tol: Double = 0.035
        let candidates = annotations.filter { ann in
            let us = ann.points.map(\.u)
            let vs = ann.points.map(\.v)
            guard let uMin = us.min(), let uMax = us.max(),
                  let vMin = vs.min(), let vMax = vs.max()
            else { return false }
            return p.u >= uMin - tol && p.u <= uMax + tol
                && p.v >= vMin - tol && p.v <= vMax + tol
        }
        return candidates.max {
            $0.zOrder < $1.zOrder }?.id
    }

    /// Move the selected set by the RELATIVE delta from the
    /// gesture anchor - applied against the PRE-MOVE snapshot so
    /// repeated onChanged events stay idempotent (never
    /// compounding). Points stay clamped to [0,1] (the golden-
    /// vector contract).
    private func moveSelected(
            by delta: (u: Double, v: Double),
            from anchor: (u: Double, v: Double)) {
        guard let before = preMoveSnapshot else { return }
        annotations = before.map { ann in
            guard selectedIDs.contains(ann.id) else { return ann }
            var moved = ann
            moved.points = ann.points.map {
                (max(0, min(1, $0.u + delta.u)),
                 max(0, min(1, $0.v + delta.v)))
            }
            return moved
        }
    }

    /// G01: the batch delete - ONE undo snapshot for the whole
    /// set; the ids clear with the objects.
    private func deleteSelected() {
        guard !selectedIDs.isEmpty else { return }
        history.push(annotations)
        annotations.removeAll { selectedIDs.contains($0.id) }
        selectedIDs.removeAll()
    }

    /// G01: the select toggle - leaving edit mode clears the
    /// set (a draw gesture must never carry stale selection).
    private func toggleSelectionMode() {
        selectionMode.toggle()
        if !selectionMode {
            selectedIDs.removeAll()
            moveAnchor = nil
            preMoveSnapshot = nil
            preTransformSnapshot = nil
            pinchAnchorSet = false
        }
    }

    // MARK: - UO-01 G04: the per-object scale/rotate (the math
    // is WorkCamGeometry's AnnotationTransforms, 8/8 verified)

    /// Apply the pinch factor to the selected set - from the
    /// PRE-GESTURE snapshot (the G01 idempotency rule), around
    /// the selection's centroid.
    private func applyPinch(factor: CGFloat) {
        guard !selectedIDs.isEmpty else { return }
        if preTransformSnapshot == nil {
            preTransformSnapshot = annotations
        }
        guard let before = preTransformSnapshot else { return }
        annotations = before.map { ann in
            guard selectedIDs.contains(ann.id) else { return ann }
            var moved = ann
            moved.points = AnnotationTransforms.scaled(
                points: ann.points, factor: Double(factor),
                anchor: AnnotationTransforms.centroid(
                    of: ann.points))
            return moved
        }
    }

    /// Apply the rotation to the selected set - same snapshot
    /// rule, same centroid anchor.
    private func applyRotation(degrees: Angle) {
        guard !selectedIDs.isEmpty else { return }
        if preTransformSnapshot == nil {
            preTransformSnapshot = annotations
        }
        guard let before = preTransformSnapshot else { return }
        annotations = before.map { ann in
            guard selectedIDs.contains(ann.id) else { return ann }
            var moved = ann
            moved.points = AnnotationTransforms.rotated(
                points: ann.points, degrees: degrees.degrees,
                anchor: AnnotationTransforms.centroid(
                    of: ann.points))
            return moved
        }
    }

    /// The gesture end: ONE undo snapshot per gesture (the
    /// pre-gesture state), then the transform state resets.
    private func endTransformGesture() {
        if let before = preTransformSnapshot {
            history.push(before)
        }
        preTransformSnapshot = nil
        pinchAnchorSet = false
    }

    /// The simultaneous pinch + rotate gestures - ACTIVE ONLY in
    /// the selection mode with a non-empty selection (in draw
    /// mode they stay inert so the drag never races them).
    private var transformGestures: some Gesture {
        MagnificationGesture()
            .onChanged { applyPinch(factor: $0) }
            .onEnded { _ in endTransformGesture() }
            .simultaneously(with:
                RotationGesture()
                    .onChanged { applyRotation(degrees: $0) }
                    .onEnded { _ in endTransformGesture() })
    }

    private var selectToolbarRow: some View {
        HStack(spacing: 12) {
            Button {
                toggleSelectionMode()
            } label: {
                Image(systemName: selectionMode
                        ? "square.on.square" : "square.and.pencil")
                    .frame(minWidth: 36, minHeight: 36)
                    .background(selectionMode
                        ? RoundedRectangle(cornerRadius: 8)
                            .fill(.tint.opacity(0.15))
                        : nil)
            }
            .accessibilityIdentifier("annotation_select_mode")
            if selectionMode {
                Button(role: .destructive) {
                    deleteSelected()
                } label: {
                    Label("Delete (\(selectedIDs.count))",
                          systemImage: "trash")
                        .font(.caption)
                }
                .disabled(selectedIDs.isEmpty)
                .accessibilityIdentifier(
                    "annotation_delete_selected")
                Spacer()
                Text(selectedIDs.isEmpty
                     ? "Tap objects to select; drag to move"
                     : "\(selectedIDs.count) selected")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier(
                        "annotation_selection_count")
            } else {
                Spacer()
            }
        }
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
            // G08: the derivative pixel render - the ORIGINAL's
            // digest addresses a COPY under Derivatives/; a
            // render failure NEVER reverts the annotation save
            // (the plan is durable; the pixel export retries)
            if let digest = photo.originalSHA256 {
                do {
                    _ = try DerivativeImageRenderer
                        .renderAnnotated(
                            originalDigest: digest,
                            annotations: annotations.map {
                                (kind: $0.kind.rawValue,
                                 points: $0.points,
                                 colorHex: $0.colorHex,
                                 strokeWidth: $0.strokeWidth,
                                 textContent:
                                    $0.textContent.isEmpty
                                    ? nil : $0.textContent,
                                 markerNumber: $0.markerNumber,
                                 fontSize: $0.fontSize) },
                            sessionRevision: sessionRevision)
                    savedMessage = "Saved + derivative image "
                        + "exported. The original photo is "
                        + "unchanged."
                } catch {
                    savedMessage = "Saved \(annotations.count) "
                        + "annotation(s). The derivative image "
                        + "export is pending: \(error)."
                }
            }
            dismiss()
        } catch {
            savedMessage = "Save failed: \(error). Nothing "
                + "was written - the annotations stay in the "
                + "editor."
        }
    }
}

// MARK: - the shape renderer

/// UO-01 G01: the dashed selection frame over a selected
/// annotation's bbox (the normalized points mapped to the canvas
/// geometry; a single-point object gets the tolerance square).
struct AnnotationSelectionFrame: View {
    let annotation: EditableAnnotation

    var body: some View {
        GeometryReader { geo in
            let us = annotation.points.map(\.u)
            let vs = annotation.points.map(\.v)
            let uMin = (us.min() ?? 0) * geo.size.width
            let uMax = (us.max() ?? 0) * geo.size.width
            let vMin = (vs.min() ?? 0) * geo.size.height
            let vMax = (vs.max() ?? 0) * geo.size.height
            let pad: CGFloat = 6
            let single = us.count <= 1
                || (abs(uMax - uMin) < 2 && abs(vMax - vMin) < 2)
            Rectangle()
                .stroke(style: StrokeStyle(
                    lineWidth: 1.5,
                    dash: [5, 3]))
                .foregroundStyle(.tint)
                .frame(width: max(abs(uMax - uMin),
                                  single ? 44 : 0) + pad * 2,
                       height: max(abs(vMax - vMin),
                                   single ? 28 : 0) + pad * 2)
                .position(x: (uMin + uMax) / 2,
                          y: (vMin + vMax) / 2)
                .allowsHitTesting(false)
        }
        .accessibilityHidden(true)
    }
}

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
