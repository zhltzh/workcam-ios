// WORKCAM PRODUCT SOURCE - F03: the device enrollment client +
// the enrollment surface. Windows-owned product file.
//
// THE ENROLLMENT CONTRACT (the backend's real route,
// app/api/device_admin.py):
//   POST /api/v1/devices/enroll
//   body  { public_key_b64, device_id, enrollment_code }
//   201   { device_token, key_fingerprint, note }
// The device token IS the identity (the X-Device-Token header on
// every sync call; Keychain-held, rotation = replace).
//
// The enrollment code comes from the site's admin - the client
// never invents one. A device without a token stays FULLY
// offline-capable (capture, SQLite, reports); only sync waits.

import Foundation
import Security
import SwiftUI
import WorkCamModels
import WorkCamSync

// MARK: - the enrollment client (F03)

enum EnrollmentError: Error, Equatable {
    case noEndpoint          // server not configured - nothing sent
    case noSigningKey        // SE key unavailable (simulator) - honest refusal
    case network(String)
    case rejected(status: Int)
    case badResponse(String) // 201 without a token = contract break
}

final class DeviceEnrollmentClient {

    /// Enroll THIS device: the photo-signing key's public half is
    /// the device's cryptographic identity; the server mints the
    /// device token; the Keychain holds it. XCODE_PENDING: the
    /// real key + network run on device; the request shape is the
    /// server's tested contract.
    static func enroll(
            endpoint: URL,
            enrollmentCode: String,
            keyManager: PhotoSigningKeyManager)
            async throws -> String {

        guard let publicKeyB64 = {
            if case .available(let pub) = keyManager.state {
                return pub
            }
            return nil
        }() else {
            throw EnrollmentError.noSigningKey
        }

        // the stable device id: a locally-minted UUID persisted in
        // UserDefaults (V1 honest fact: not Apple's vendor id;
        // the token is the identity server-side, this is DATA)
        let deviceID = UserDefaults.standard
            .string(forKey: "workcam.device.id")
            ?? {
                let fresh = UUID().uuidString
                UserDefaults.standard.set(
                    fresh, forKey: "workcam.device.id")
                return fresh
            }()

        let body: [String: String] = [
            "public_key_b64": publicKeyB64,
            "device_id": deviceID,
            "enrollment_code": enrollmentCode,
        ]
        let data = try JSONEncoder().encode(body)

        var request = URLRequest(url: endpoint
            .appendingPathComponent("api/v1/devices/enroll"))
        request.httpMethod = "POST"
        request.setValue("application/json",
                         forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 15
        request.httpBody = data

        let (respData, response): (Data, URLResponse)
        do {
            (respData, response) = try await URLSession.shared
                .data(for: request)
        } catch {
            throw EnrollmentError.network(
                String(describing: error))
        }
        guard let http = response as? HTTPURLResponse else {
            throw EnrollmentError.network("no HTTP response")
        }
        guard http.statusCode == 201 else {
            throw EnrollmentError.rejected(status: http.statusCode)
        }
        struct EnrollResponse: Decodable {
            let deviceToken: String
            enum CodingKeys: String, CodingKey {
                case deviceToken = "device_token"
            }
        }
        guard let decoded = try? JSONDecoder().decode(
                EnrollResponse.self, from: respData),
              !decoded.deviceToken.isEmpty else {
            throw EnrollmentError.badResponse(
                "201 without a device_token")
        }

        // the token is a credential: Keychain, device-only
        guard KeychainTokenStore.save(decoded.deviceToken) else {
            throw EnrollmentError.badResponse(
                "Keychain write failed - the token was NOT kept")
        }
        return decoded.deviceToken
    }
}

// MARK: - the enrollment surface (Setup)

/// The honest enrollment sheet: the code comes from the site
/// admin; nothing is invented; the result names the exact
/// outcome. A token that exists is SHOWN (never printed in full).
struct DeviceEnrollmentSheet: View {
    @EnvironmentObject var assembly: ProductAssembly

    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var busy = false
    @State private var resultText: String?
    @State private var failed = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if KeychainTokenStore.load() != nil {
                        Label("This device is enrolled.",
                              systemImage: "checkmark.seal")
                            .foregroundStyle(.green)
                        Text("The sync queue uses the stored "
                             + "credential. Re-enrolling replaces "
                             + "it (a rotation).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Not enrolled. Capture, the local "
                             + "database and offline reports all "
                             + "work without enrollment - only "
                             + "server sync waits for it.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Section("Enrollment Code") {
                    TextField("from your site admin",
                              text: $code)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                        .accessibilityIdentifier(
                            "enroll_code_field")
                }
                Section {
                    Button {
                        enroll()
                    } label: {
                        if busy {
                            ProgressView("Enrolling…")
                        } else {
                            Text("Enroll This Device")
                                .frame(maxWidth: .infinity,
                                       minHeight: 44)
                        }
                    }
                    .disabled(busy
                        || code.trimmingCharacters(
                                in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("enroll_button")
                    if let t = resultText {
                        Text(t)
                            .font(.callout)
                            .foregroundStyle(
                                failed ? .orange : .green)
                            .accessibilityIdentifier(
                                "enroll_result")
                    }
                }
            }
            .navigationTitle("Device Enrollment")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .accessibilityIdentifier("device_enrollment_sheet")
    }

    private func enroll() {
        let endpoint = UserDefaults.standard
            .string(forKey: "workcam.server.endpoint")
        guard let endpointString = endpoint,
              let url = URL(string: endpointString) else {
            failed = true
            resultText = "No server endpoint configured "
                + "(Setup -> Server). Nothing was sent."
            return
        }
        busy = true
        failed = false
        resultText = nil
        let keyManager = PhotoSigningKeyManager()
        keyManager.createKeyIfNeeded()
        Task {
            do {
                let token = try await DeviceEnrollmentClient.enroll(
                    endpoint: url,
                    enrollmentCode: code.trimmingCharacters(
                        in: .whitespaces),
                    keyManager: keyManager)
                let suffix = token.count > 8
                    ? String(token.suffix(4)) : "****"
                failed = false
                resultText = "Enrolled. Token ends '\(suffix)' "
                    + "and is stored in the Keychain. The sync "
                    + "queue can drain now."
            } catch let e as EnrollmentError {
                failed = true
                switch e {
                case .noEndpoint:
                    resultText = "No server configured."
                case .noSigningKey:
                    resultText = "The signing key is unavailable "
                        + "(the simulator has no Secure Enclave) "
                        + "- nothing was sent."
                case .network(let why):
                    resultText = "Network failure: \(why). The "
                        + "device stays offline-capable; retry "
                        + "when reachable."
                case .rejected(let status):
                    resultText = status == 403
                        ? "The enrollment code was refused "
                          + "(or revoked)."
                        : "The server refused enrollment "
                          + "(HTTP \(status))."
                case .badResponse(let why):
                    resultText = "Contract violation: \(why)."
                }
            } catch {
                failed = true
                resultText = String(describing: error)
            }
            busy = false
        }
    }
}
