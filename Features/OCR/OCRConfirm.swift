// WORKCAM PRODUCT SOURCE - I04/I05/I06: the OCR confirmation
// surface + the offline text search. Windows-owned product file.
//
// THE CONTRACT (WorkCamModels OCRReference + the OCRContract
// 9-test suite): OCR text becomes searchable ONLY after the
// explicit human confirmation - never from a confidence
// threshold. This screen enforces the same rule end-to-end: the
// candidate area is clearly "machine suggestion", the Confirm
// button is the only path into the searchable store, and the
// discard is final for that attempt.

import SwiftUI
import WorkCamModels
import WorkCamSync

/// I04: one photo's OCR confirmation sheet - the machine's
/// candidates on the left, the human's verdict as the ONLY way
/// into the searchable store.
struct OCRConfirmSheet: View {
    let photo: PhotoRecord
    /// The machine candidates (the Apple Vision leg produces
    /// these on device - XCODE_PENDING; an empty list is honest).
    let candidates: [(kind: String, text: String)]

    var onConfirmed: (() -> Void)? = nil

    @EnvironmentObject var assembly: ProductAssembly
    @Environment(\.dismiss) private var dismiss
    @State private var selectedKind = "serial_number"
    @State private var editedText = ""
    @State private var operatorName = ""
    @State private var resultText: String?

    private let kinds = ["serial_number", "model_plate",
                         "measurement_reading", "location_label",
                         "date_code", "barcode_text", "other"]

    var body: some View {
        NavigationStack {
            Form {
                Section("Machine Suggestion") {
                    if candidates.isEmpty {
                        Text("No OCR candidates on this device "
                             + "yet (the recognition runs on "
                             + "the phone - never fabricated).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(candidates, id: \.text) { c in
                            Button {
                                selectedKind = c.kind
                                editedText = c.text
                            } label: {
                                HStack {
                                    Text(c.text)
                                        .lineLimit(1)
                                    Spacer()
                                    Text(c.kind)
                                        .font(.caption2)
                                        .foregroundStyle(
                                            .secondary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                Section("Confirm (the searchable store)") {
                    Picker("Field", selection: $selectedKind) {
                        ForEach(kinds, id: \.self) {
                            Text($0.replacingOccurrences(
                                    of: "_", with: " ")
                                .capitalized)
                        }
                    }
                    TextField("The verified text", text: $editedText)
                        .accessibilityIdentifier(
                            "ocr_confirm_text")
                    TextField("Confirmed by (your name)",
                              text: $operatorName)
                        .accessibilityIdentifier(
                            "ocr_confirm_operator")
                    Button("Confirm This Text") {
                        confirm()
                    }
                    .disabled(editedText
                        .trimmingCharacters(
                            in: .whitespaces).isEmpty
                        || operatorName
                            .trimmingCharacters(
                                in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("ocr_confirm_save")
                    Text("Only the confirmed text becomes "
                         + "searchable. Nothing else does.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let r = resultText {
                    Section {
                        Text(r)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Confirm Text")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .accessibilityIdentifier("ocr_confirm_sheet")
    }

    private func confirm() {
        guard let store = assembly.confirmedText else {
            resultText = "The local database is unavailable - "
                + "nothing was stored."
            return
        }
        do {
            try store.confirm(
                photoID: photo.photoID,
                kind: selectedKind,
                text: editedText,
                confirmedBy: operatorName
                    .trimmingCharacters(in: .whitespaces),
                at: Date())
            resultText = "Confirmed. '\(editedText)' is "
                + "searchable now."
            onConfirmed?()
        } catch {
            resultText = "Not stored: \(error)."
        }
    }
}

/// I06: the offline text search - over the CONFIRMED store only
/// (the red line: an OCR guess never matches a search).
struct TextSearchView: View {
    @EnvironmentObject var assembly: ProductAssembly

    @State private var query = ""
    @State private var results: [ConfirmedTextRow] = []
    @State private var searched = false

    var body: some View {
        List {
            Section {
                TextField("e.g. pump serial, panel model",
                          text: $query)
                    .accessibilityIdentifier("text_search_field")
                Button("Search") {
                    results = assembly.confirmedText?
                        .search(query) ?? []
                    searched = true
                }
                .disabled(query.trimmingCharacters(
                        in: .whitespaces).isEmpty)
                .accessibilityIdentifier("text_search_button")
                Text("Searches the human-CONFIRMED text on this "
                     + "device. Machine OCR guesses never "
                     + "appear - only what someone verified.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if searched {
                Section("Results") {
                    if results.isEmpty {
                        Text("No confirmed text matches.")
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier(
                                "text_search_empty")
                    }
                    ForEach(results, id: \.self) { row in
                        VStack(alignment: .leading,
                                spacing: 3) {
                            Text(row.text)
                                .font(.body.weight(.medium))
                            HStack {
                                Text(row.fieldKind
                                    .replacingOccurrences(
                                        of: "_", with: " "))
                                Spacer()
                                Text(row.photoID)
                                    .font(.caption2
                                        .monospaced())
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        .accessibilityIdentifier(
                            "text_search_row_\(row.photoID)")
                    }
                }
            }
        }
        .navigationTitle("Text Search")
        .accessibilityIdentifier("text_search_screen")
    }
}
