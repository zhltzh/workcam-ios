// WORKCAM PRODUCT SOURCE - B08: the capture-destination picker
// (project area / floor / room - C09's requirement: chosen
// BEFORE the shutter so a photo is never orphaned).
// Windows-owned product file.
//
// The location model is the WorkCamModels LocationPath (TM-04
// D07 - the 11-test + 12-parity component): four levels,
// segment-aligned prefix matching, explicitness rule.

import SwiftUI
import WorkCamModels

struct CaptureDestinationSheet: View {
    @Environment(\.dismiss) private var dismiss

    @Binding var area: String
    @Binding var floor: String
    @Binding var room: String

    @State private var newArea = ""
    @State private var newFloor = ""
    @State private var newRoom = ""
    @State private var validationError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Area") {
                    TextField("e.g. Building A", text: $newArea)
                        .accessibilityIdentifier(
                            "dest_area_field")
                }
                Section("Floor") {
                    TextField("e.g. Level 3 (optional)",
                              text: $newFloor)
                        .accessibilityIdentifier(
                            "dest_floor_field")
                }
                Section("Room / Spot") {
                    TextField("e.g. Room 12 (optional)",
                              text: $newRoom)
                    Text("Up to four levels: area / floor / "
                         + "room / spot. Deeper nesting is "
                         + "refused, empty middle levels are "
                         + "refused - locations are explicit.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Location")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Set") {
                        apply()
                    }
                    .accessibilityIdentifier("dest_confirm")
                }
            }
            .onAppear { loadExisting() }
            .alert("Invalid location",
                   isPresented: .init(
                    get: { validationError != nil },
                    set: { _ in validationError = nil })) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(validationError ?? "")
            }
        }
    }

    private func loadExisting() {
        newArea = area
        newFloor = floor
        newRoom = room
    }

    private func apply() {
        // the LocationPath component validates (the same rules
        // as the 11-test suite: empty middles refused, >4
        // levels refused, traversal strings refused)
        var segments = [newArea.trimmingCharacters(
                            in: .whitespaces)]
        if !newFloor.isEmpty {
            segments.append(newFloor.trimmingCharacters(
                in: .whitespaces))
        }
        if !newRoom.isEmpty {
            segments.append(newRoom.trimmingCharacters(
                in: .whitespaces))
        }
        do {
            // a floor without an area is an explicit-level
            // violation the component itself refuses
            let path = try LocationPath(segments)
            area = path.area
            floor = path.floor ?? ""
            room = path.room ?? ""
            dismiss()
        } catch {
            validationError = "Location rejected: \(error)"
        }
    }
}
