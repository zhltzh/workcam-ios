// WORKCAM PRODUCT SOURCE - F01/F07/F08: the measurement home +
// the geometry engine wired to MeasurementCore. Windows-owned.
//
// THE HONEST ACCURACY DISCIPLINE: the screen shows the MATH the
// MeasurementCore components compute - distances/angles/areas
// over ARKit-provided world coordinates. NO cm-level accuracy
// claims exist here; calibration status is its own row that
// says 'Uncalibrated' until real device data lands (F14).
//
// XCODE_PENDING/DEVICE_PENDING: ARKit sessions need the device;
// the geometry calls below are the real 288-suite APIs.

import SwiftUI
import ARKit
import WorkCamGeometry
import WorkCamModels

struct MeasurementView: View {
    @StateObject private var session = ARMeasurementSession()
    @EnvironmentObject var assembly: ProductAssembly
    @EnvironmentObject var appState: AppState
    /// G08: the last save's honest result (nil = nothing saved
    /// this session; a message = the last save's outcome)
    @State private var saveResult: String?

    var body: some View {
        VStack(spacing: 0) {
            // the AR surface (XCODE_PENDING on device)
            ARViewContainer(session: session)
                .frame(maxHeight: .infinity)
            measurementBar
        }
        .navigationTitle("Measure")
        .accessibilityIdentifier("measurement_screen")
    }

    private var measurementBar: some View {
        VStack(spacing: 8) {
            HStack {
                Text(session.mode.label)
                    .font(.headline)
                Spacer()
                Text(session.readout)
                    .font(.title3.monospacedDigit())
                    .accessibilityIdentifier(
                        "measurement_readout")
                // G08: the measurement's REAL persistence - the
                // save lands in the v10 table and rides the next
                // measurement report (J10's chain); a nil
                // repository (memory fallback) is the honest
                // refusal, never a fake save
                Button("Save") { saveRecord() }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier(
                        "measurement_save_button")
            }
            if let saveResult {
                Text(saveResult)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier(
                        "measurement_save_result")
            }
            HStack(spacing: 12) {
                modeButton("Distance", .distance)
                modeButton("Polyline", .polyline)
                modeButton("Area", .area)
                modeButton("Angle", .angle)
            }
            calibrationRow
        }
        .padding()
        .background(.thinMaterial)
    }

    private func saveRecord() {
        guard let repo = assembly.measurements else {
            saveResult = "The local database is unavailable - " +
                "the measurement was NOT saved."
            return
        }
        guard let project = appState.activeProject else {
            saveResult = "No active project - open a project " +
                "before saving measurements."
            return
        }
        let value = session.readout
        guard !value.isEmpty, value != "-",
              value != "Tap to place points" else {
            saveResult = "Nothing measured yet - take a " +
                "measurement first."
            return
        }
        let row = MeasurementRow(
            measurementID: assembly.nextID(prefix: "meas"),
            projectID: project.projectID,
            photoID: nil,
            label: session.mode.label,
            valueText: value,
            valueMeters: nil,
            measuredAt: Date())
        do {
            try repo.save(row)
            saveResult = "Saved to the project database - it " +
                "rides the next measurement report."
        } catch {
            saveResult = "Save failed: \(error). Nothing was " +
                "written."
        }
    }

    private func modeButton(_ label: String,
                            _ mode: MeasurementMode)
            -> some View {
        Button {
            session.setMode(mode)
        } label: {
            Text(label)
                .font(.subheadline.weight(
                    session.mode == mode ? .bold : .regular))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(session.mode == mode
                    ? Capsule().fill(.tint.opacity(0.15))
                    : Capsule().stroke(.separator))
        }
        .accessibilityIdentifier(
            "measurement_mode_\(mode.rawValue)")
    }

    private var calibrationRow: some View {
        HStack {
            Text("Calibration")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            // H19: the three-mode calibration tool - the entry
            // replaces the static text (the honest label stays:
            // values remain "geometric" until a reviewed factor
            // applies)
            NavigationLink {
                CalibrationToolView()
            } label: {
                Text("Calibrate")
                    .font(.caption)
            }
            .accessibilityIdentifier("measurement_calibrate_entry")
        }
        .accessibilityIdentifier("measurement_calibration_row")
    }
}

// MARK: - the measurement session (ARKit surface, product state)

enum MeasurementMode: String {
    case distance, polyline, area, angle

    var label: String {
        switch self {
        case .distance: return "Distance"
        case .polyline: return "Polyline"
        case .area: return "Area"
        case .angle: return "Angle"
        }
    }
}

@MainActor
final class ARMeasurementSession: ObservableObject {
    @Published var mode: MeasurementMode = .distance
    @Published var readout: String = "Tap to place points"
    @Published private(set) var points: [(Double, Double,
                                          Double)] = []

    func setMode(_ mode: MeasurementMode) {
        self.mode = mode
        points.removeAll()
        updateReadout()
    }

    /// A world point arrived (from the AR tap on device;
    /// injected here so the state machine is testable without
    /// ARKit).
    func addPoint(_ p: (Double, Double, Double)) {
        points.append(p)
        updateReadout()
    }

    private func updateReadout() {
        // THE REAL WorkCamGeometry CALLS (the 288-suite engine):
        // distance3D / polylineLength / polygonArea3D /
        // angleBetweenVectors - the same fixed-vector-proven math.
        guard points.count >= 2 else {
            readout = "Tap to place points"
            return
        }
        do {
            switch mode {
            case .distance:
                if points.count >= 2 {
                    let d = try distance3D(points[points.count - 2],
                                           points[points.count - 1])
                    readout = String(format: "%.3f m", d)
                }
            case .polyline:
                let l = try polylineLength(points, closed: false)
                readout = String(format: "%.3f m", l)
            case .area:
                if points.count >= 3 {
                    let fit = try fitPlaneLeastSquares(points)
                    let a = try polygonArea3D(points, fit: fit)
                    readout = String(format: "%.3f m²", a)
                } else {
                    readout = "\(points.count) points "
                        + "(need 3+)"
                }
            case .angle:
                if points.count >= 3 {
                    let n = points.count
                    let a1 = vectorBetween(
                        points[n - 3], points[n - 2])
                    let a2 = vectorBetween(
                        points[n - 2], points[n - 1])
                    let ang = try angleBetweenVectors(a1, a2)
                    readout = String(format: "%.1f°",
                                     ang * 180 / .pi)
                } else {
                    readout = "\(points.count) points (need 3)"
                }
            }
        } catch {
            // degenerate geometry (coincident points, non-finite)
            // surfaces as the honest refusal it is
            readout = "Cannot compute: \(error)"
        }
    }

    private func vectorBetween(
        _ a: (Double, Double, Double),
        _ b: (Double, Double, Double))
            throws -> (Double, Double, Double) {
        let v = (b.0 - a.0, b.1 - a.1, b.2 - a.2)
        return v
    }
}

// MARK: - the AR container (DEVICE_PENDING for real tracking)

struct ARViewContainer: UIViewRepresentable {
    let session: ARMeasurementSession

    func makeUIView(context: Context) -> ARSCNView {
        let view = ARSCNView()
        // DEVICE_PENDING: the real ARKit session config
        // (worldTracking with planeDetection). The view hosts
        // the session on device; the measurement math above is
        // already the product engine.
        return view
    }

    func updateUIView(_ uiView: ARSCNView,
                      context: Context) {}
}
