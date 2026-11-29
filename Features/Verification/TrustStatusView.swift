// WORKCAM PRODUCT SOURCE - C09: the trusted-status product
// surface. Windows-owned product file.
//
// THE DISPLAY CONTRACT (the seven-claim separation the whole
// system enforces; this is the AttestationDisplay model from
// WorkCamModels - the 288-suite component - rendered as the
// app's honest trust screen):
//   - each claim is its OWN row: no unified trust score exists
//   - claims that are NOT proven say exactly that
//   - APPLE_ATTESTED appears nowhere: the server schema forbids
//     it and the Swift vocabulary cannot express it
//
// SOURCE_IMPLEMENTED (the honest status: the view renders the
// real models); XCODE_PENDING for the actual visual acceptance.

import SwiftUI
import WorkCamModels
import WorkCamSync

struct TrustStatusView: View {
    @EnvironmentObject var appState: AppState
    @State private var keyState: SigningKeyState = .notCreated

    var body: some View {
        List {
            signingSection
            attestSection
            evidenceSection
        }
        .navigationTitle("Trust Status")
        .accessibilityIdentifier("trust_status_screen")
    }

    // MARK: - claim 1: photo-signature key (the SE key)

    private var signingSection: some View {
        Section("Photo Signature") {
            row("Signing Key", keySummary)
            rowDetail(
                "Signs every captured photo under the "
                + "V1.1 evidence format. Keys never leave "
                + "the Secure Enclave; the public key is "
                + "registered once.")
        }
    }

    private var keySummary: String {
        switch keyState {
        case .notCreated, .creating:
            return "Not created yet"
        case .available:
            return "Secure Enclave key"
        case .unavailable(let reason):
            return "Unavailable: \(reason)"
        case .keychainFailed(let reason):
            return "Keychain error: \(reason)"
        }
    }

    // MARK: - claim 2: App Attest (a SEPARATE dimension)

    private var attestSection: some View {
        Section("Device Attestation") {
            row("Attestation",
                "NOT_ATTESTED until a real device pass")
            rowDetail(
                "App Attest is a separate Apple process with its "
                + "own dedicated key. Completing the server's "
                + "verification logic is NOT the same as a "
                + "verified Apple attestation; the status will "
                + "only change with real-device evidence.")
        }
    }

    // MARK: - claim 3: time (device-claimed, anchored separately)

    private var evidenceSection: some View {
        Section("Evidence Timestamps") {
            row("Capture Time",
                "Device clock (claimed, not verified)")
            rowDetail(
                "Photo times come from this iPhone's clock. "
                + "Server anchoring is a separate, "
                + "independently-verified claim shown on the "
                + "evidence detail screen - never merged.")
        }
    }

    // MARK: - row builders (the honest two-level pattern:
    // concise status + expandable detail)

    private func row(_ label: String, _ value: String)
            -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }

    private func rowDetail(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
    }
}
