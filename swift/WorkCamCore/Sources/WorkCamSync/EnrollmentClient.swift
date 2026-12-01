// WORKCAM PRODUCT SOURCE - BREAKTHROUGH-01 D10: the device
// ENROLLMENT client - the package-side twin of the app layer's
// DeviceEnrollmentClient, over the backend's REAL contract:
//   POST /api/v1/devices/enroll
//   { public_key_b64, device_id, enrollment_code }
//   201 -> { device_token, key_fingerprint, note }
// Runs on REAL HTTP (FoundationNetworking on Windows) - the
// two-client end-to-end suite enrolls BOTH devices against the
// LIVE backend and drains real batches with the returned tokens.

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct EnrollmentWire: Codable {
    public let deviceToken: String
    public let keyFingerprint: String?
    public let note: String?

    enum CodingKeys: String, CodingKey {
        case deviceToken = "device_token"
        case keyFingerprint = "key_fingerprint"
        case note
    }
}

public enum EnrollmentHTTPError: Error, Equatable {
    case refused(status: Int, body: String)
    case badResponse(String)
}

/// Enroll one device against the live backend. The public key is
/// the caller's REAL key material (the enrollment binds it); the
/// enrollment code is the out-of-band secret the server owns.
public func enrollDevice(
        endpoint: URL,
        deviceID: String,
        publicKeyB64: String,
        enrollmentCode: String) async throws -> EnrollmentWire {
    struct Body: Codable {
        let publicKeyB64: String
        let deviceID: String
        let enrollmentCode: String
        enum CodingKeys: String, CodingKey {
            case publicKeyB64 = "public_key_b64"
            case deviceID = "device_id"
            case enrollmentCode = "enrollment_code"
        }
    }
    var request = URLRequest(url: endpoint
        .appendingPathComponent("api/v1/devices/enroll"))
    request.httpMethod = "POST"
    request.setValue("application/json",
                     forHTTPHeaderField: "Content-Type")
    request.timeoutInterval = 15
    request.httpBody = try JSONEncoder().encode(Body(
        publicKeyB64: publicKeyB64, deviceID: deviceID,
        enrollmentCode: enrollmentCode))

    let (data, response) = try await URLSession.shared.data(
        for: request)
    guard let http = response as? HTTPURLResponse else {
        throw EnrollmentHTTPError.badResponse("no HTTP response")
    }
    guard http.statusCode == 201 else {
        throw EnrollmentHTTPError.refused(
            status: http.statusCode,
            body: String(data: data.prefix(200), encoding: .utf8)
                ?? "<no body>")
    }
    guard let wire = try? JSONDecoder().decode(
            EnrollmentWire.self, from: data),
          !wire.deviceToken.isEmpty else {
        throw EnrollmentHTTPError.badResponse(
            "201 without a device_token")
    }
    return wire
}
