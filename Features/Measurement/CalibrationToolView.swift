// WORKCAM PRODUCT SOURCE - UO-01 H19 (the G09 residue): the
// three-mode calibration tool. The MATH is WorkCamGeometry's
// CalibrationSession (Windows-verified 8/8); this view is the
// field surface: per-mode sample entry, the live verdict, and
// the CSV export (the B19 evaluation record).
//
// THE HONEST CONTRACT (matching the task sheet):
//   - the three modes calibrate INDEPENDENTLY - each tab owns
//     its session; nothing pools
//   - below 5 samples the verdict says "collecting" - never a
//     premature factor
//   - a REFUSED verdict means the samples exist but applying a
//     factor would manufacture precision - the UI says exactly
//     that
//   - the CSV export is the sample record (provenance rides
//     every row); the tool NEVER writes a calibration factor
//     into the measurement path automatically (the factor
//     applies only after a review decides so - today the
//     measurement UI keeps the "geometric, not accuracy-
//     certified" label unconditionally)
//
// XCODE_PENDING: the visual pass; the DEVICE calibration runs
// against real ARKit readouts (DEVICE_PENDING the accuracy
// numbers - the tool records what the user measures).

import SwiftUI
import WorkCamGeometry

struct CalibrationToolView: View {
    @State private var mode: CalibrationMode = .raycast
    @State private var sessions: [CalibrationMode:
                                  CalibrationSession] = [
        .raycast: CalibrationSession(mode: .raycast),
        .sceneDepth: CalibrationSession(mode: .sceneDepth),
        .smoothedSceneDepth:
            CalibrationSession(mode: .smoothedSceneDepth),
    ]
    @State private var knownText = ""
    @State private var measuredText = ""
    @State private var instrument = ""
    @State private var note = ""
    @State private var message: String?

    var body: some View {
        VStack(spacing: 0) {
            Picker("Mode", selection: $mode) {
                ForEach(CalibrationMode.allCases, id: \.self) { m in
                    Text(m.label).tag(m)
                }
            }
            .pickerStyle(.segmented)
            .padding()
            .accessibilityIdentifier("calibration_mode_picker")

            entryForm
            verdictPanel
        }
        .navigationTitle("Calibration")
        .accessibilityIdentifier("calibration_tool_screen")
    }

    private var entryForm: some View {
        Form {
            Section("Record a calibration leg") {
                HStack {
                    TextField("Known (m)", text: $knownText)
                        .keyboardType(.decimalPad)
                        .accessibilityIdentifier(
                            "calibration_known_field")
                    TextField("Measured (m)", text: $measuredText)
                        .keyboardType(.decimalPad)
                        .accessibilityIdentifier(
                            "calibration_measured_field")
                }
                TextField("Reference instrument",
                          text: $instrument)
                    .accessibilityIdentifier(
                        "calibration_instrument_field")
                TextField("Note (surface, distance, light)",
                          text: $note)
                    .accessibilityIdentifier(
                        "calibration_note_field")
                Button("Add sample") { addSample() }
                    .accessibilityIdentifier(
                        "calibration_add_button")
                if let message {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier(
                            "calibration_message")
                }
            }
            Section("Export") {
                Button("Export sample CSV") { exportCSV() }
                    .disabled(currentSession.samples.isEmpty)
                    .accessibilityIdentifier(
                        "calibration_export_button")
            }
        }
    }

    private var currentSession: CalibrationSession {
        sessions[mode] ?? CalibrationSession(mode: mode)
    }

    private var verdictPanel: some View {
        let verdict = currentSession.verdict()
        return Group {
            switch verdict {
            case let .collecting(have, need):
                statusRow(
                    "Collecting: \(have)/\(need) samples",
                    systemImage: "circle.dashed",
                    color: .secondary)
            case let .calibrated(n, bias, rmse, factor, rel):
                statusRow(calibratedText(
                    n: n, bias: bias, rmse: rmse,
                    factor: factor, rel: rel),
                    systemImage: "checkmark.seal",
                    color: .green)
            case let .usableUncalibrated(n, rel):
                statusRow(usableText(n: n, rel: rel),
                    systemImage: "exclamationmark.triangle",
                    color: .orange)
            case let .refused(n, rel):
                statusRow(refusedText(n: n, rel: rel),
                    systemImage: "xmark.octagon",
                    color: .red)
            }
        }
        .padding()
        .background(.thinMaterial)
        .accessibilityIdentifier("calibration_verdict_panel")
    }

    /// The verdict strings build OUTSIDE the interpolation (the
    /// interpolator is single-line by nature - the pre-built
    /// strings keep the switch readable).
    private func calibratedText(n: Int, bias: Double,
                                rmse: Double, factor: Double,
                                rel: Double) -> String {
        let b = String(format: "%.3f", bias)
        let r = String(format: "%.3f", rmse)
        let f = String(format: "%.3f", factor)
        let p = String(format: "%.1f%%", rel * 100)
        return "Calibrated (n=\(n)): bias \(b)m, RMSE \(r)m, "
            + "factor \(f), rel-RMSE \(p)"
    }

    private func usableText(n: Int, rel: Double) -> String {
        let p = String(format: "%.1f%%", rel * 100)
        return "Usable, uncalibrated (n=\(n)): rel-RMSE \(p) - "
            + "values stay labeled geometric"
    }

    private func refusedText(n: Int, rel: Double) -> String {
        let p = String(format: "%.1f%%", rel * 100)
        return "REFUSED (n=\(n)): rel-RMSE \(p) - applying a "
            + "factor would manufacture precision"
    }

    private func statusRow(_ text: String, systemImage: String,
                           color: Color) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: systemImage)
                .foregroundStyle(color)
            Text(text)
                .font(.footnote)
                .foregroundStyle(.primary)
            Spacer()
        }
    }

    private func addSample() {
        guard let known = Double(knownText),
              let measured = Double(measuredText),
              known > 0, measured > 0 else {
            message = "Enter both distances in meters first."
            return
        }
        sessions[mode]?.add(CalibrationSample(
            knownMeters: known, measuredMeters: measured,
            instrument: instrument.isEmpty
                ? "unspecified" : instrument,
            note: note))
        knownText = ""
        measuredText = ""
        note = ""
        message = "Sample recorded for \(mode.label)."
    }

    /// The CSV lands in the app's Documents (calibration-<mode>-<n>.csv);
    /// the share sheet is the delivery path (XCODE_PENDING the run).
    private func exportCSV() {
        let csv = currentSession.csv()
        let name = "calibration-\(mode.rawValue)-"
            + "\(currentSession.samples.count).csv"
        let docs = FileManager.default.urls(
            for: .documentDirectory, in: .userDomainMask).first
        guard let docs else {
            message = "The documents directory is unavailable."
            return
        }
        do {
            try csv.write(to: docs.appendingPathComponent(name),
                          atomically: true, encoding: .utf8)
            let n = currentSession.samples.count
            message = "Exported \(name) - \(n) samples with "
                + "provenance."
        } catch {
            message = "Export failed: \(error)."
        }
    }
}
