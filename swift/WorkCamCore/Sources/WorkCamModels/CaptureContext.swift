// TM-05 C02: versioned CaptureContext - the metadata snapshot
// FIXED AT CAPTURE TIME that Mac KEY-03 binds into the evidence
// protocol. Pure Foundation: compiled AND unit-tested on the real
// Windows Swift toolchain; Mac adopts the struct and injects real
// Core Location/EXIF values.
//
// CONTRACT (the honesty rules made structural):
//   - SCHEMA VERSIONED: context captures carry context_schema; an
//     unknown schema PARSES (forward compat) but is REFUSED for
//     signing (a context we cannot interpret must not enter
//     evidence).
//   - TIME IS CLAIMED, NOT TRUE: sampleTime carries an explicit
//     trust label (device time only at capture; server anchoring
//     happens later and separately). No "taken at" lies.
//   - LOCATION IS OPTIONAL WITH A REASON: a missing location is a
//     FIRST-CLASS state with a recorded reason (denied / off /
//     unavailable / not-yet) - never zeros, never a silent nil.
//   - BURST ISOLATION: every capture carries a captureSessionID;
//     burst photos share the session but each has its own
//     context instance with its own sample times (C03).
//   - SEPARATION OF CONCERNS: file integrity, signature validity,
//     hardware origin, device attestation, time source, location
//     quality are DISTINCT claims - this struct only DESCRIBES the
//     capture; it proves nothing and asserts nothing.

import Foundation

// MARK: - schema

public enum CaptureContextSchema: String, Codable, Sendable,
                                 Equatable {
    /// v1: photo id, capture session, sample time (device),
    /// optional location with source/accuracy, missing-reason.
    case v1 = "capture-context/1"

    public static let known: [CaptureContextSchema] = [.v1]
}

// MARK: - time trust

public enum SampleTimeTrust: String, Codable, Sendable, Equatable {
    /// Device clock at capture - UNTRUSTED (clock rollback /
    /// timezone games are real); server anchoring is a separate
    /// later claim.
    case deviceClaimed = "device_claimed"
}

// MARK: - location

public enum CaptureLocationSource: String, Codable, Sendable,
                                    Equatable {
    case coreLocationGNSS = "core_location_gnss"
    case coreLocationWifi = "core_location_wifi"
    case manual
    /// TM-06 B12: simulated locations (simulators, GPX replay,
    /// mock providers) are NEVER presented as real fixes - the
    /// source label is the honest boundary.
    case simulated
    /// TM-06 B12: external accessory (NMEA-over-Bluetooth GNSS
    /// dongles etc.) - labeled distinctly so quality review can
    /// treat it with its own policy.
    case externalAccessory = "external_accessory"
}

public enum LocationMissingReason: String, Codable, Sendable,
                                   Equatable {
    case permissionDenied = "permission_denied"
    case servicesOff = "services_off"
    case noFixYet = "no_fix_yet"
    case userDeclinedForPrivacy = "user_declined_for_privacy"
}

public enum CaptureLocation: Codable, Sendable, Equatable {
    /// fixTime = when the location FIX was sampled (Core
    /// Location's timestamp), NOT when the photo was taken. The
    /// gap between fixTime and the context's sampleTime is the
    /// SNAPSHOT AGE (C03) - the honest freshness signal.
    case present(latitude: Double, longitude: Double,
                 accuracyM: Double?, source: CaptureLocationSource,
                 fixTime: Date?)
    case missing(reason: LocationMissingReason)

    private enum CodingKeys: String, CodingKey {
        case kind, latitude, longitude, accuracyM = "accuracy_m",
             source, reason, fixTime = "fix_time"
    }
    private enum Kind: String, Codable {
        case present, missing
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(Kind.self, forKey: .kind) {
        case .present:
            self = .present(
                latitude: try c.decode(Double.self, forKey: .latitude),
                longitude: try c.decode(Double.self, forKey: .longitude),
                accuracyM: try c.decodeIfPresent(
                    Double.self, forKey: .accuracyM),
                source: try c.decode(
                    CaptureLocationSource.self, forKey: .source),
                fixTime: try c.decodeIfPresent(
                    Date.self, forKey: .fixTime))
        case .missing:
            self = .missing(
                reason: try c.decode(
                    LocationMissingReason.self, forKey: .reason))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .present(let lat, let lon, let acc, let src, let fix):
            try c.encode(Kind.present, forKey: .kind)
            try c.encode(lat, forKey: .latitude)
            try c.encode(lon, forKey: .longitude)
            try c.encodeIfPresent(acc, forKey: .accuracyM)
            try c.encode(src, forKey: .source)
            try c.encodeIfPresent(fix, forKey: .fixTime)
        case .missing(let reason):
            try c.encode(Kind.missing, forKey: .kind)
            try c.encode(reason, forKey: .reason)
        }
    }
}

// MARK: - the context

public struct CaptureContext: Codable, Sendable, Equatable {

    public let schema: CaptureContextSchema

    enum CodingKeys: String, CodingKey {
        case schema = "context_schema"
        case photoID = "photo_id"
        case captureSessionID = "capture_session_id"
        case sampleTime = "sample_time"
        case sampleTimeTrust = "sample_time_trust"
        case location, deviceModel = "device_model"
    }

    /// Stable photo identifier (the server photo id once
    /// registered; the local id before that).
    public let photoID: String

    /// Burst-isolation key (C03): one session = one continuous
    /// capture episode; every photo in a burst shares it, no two
    /// episodes share it.
    public let captureSessionID: String

    /// Device-claimed capture time. UNTRUSTED BY DESIGN - the
    /// watermark and evidence views must keep saying so.
    public let sampleTime: Date
    public let sampleTimeTrust: SampleTimeTrust

    public let location: CaptureLocation

    /// Device make/model as REPORTED (untrusted, informational).
    public let deviceModel: String?

    public init(schema: CaptureContextSchema = .v1,
                photoID: String, captureSessionID: String,
                sampleTime: Date,
                location: CaptureLocation,
                deviceModel: String? = nil) {
        self.schema = schema
        self.photoID = photoID
        self.captureSessionID = captureSessionID
        self.sampleTime = sampleTime
        self.sampleTimeTrust = .deviceClaimed
        self.location = location
        self.deviceModel = deviceModel
    }

    public enum ValidationError: Error, Equatable {
        case emptyPhotoID
        case emptySessionID
        case nonFiniteCoordinate
        case latitudeOutOfRange(Double)
        case longitudeOutOfRange(Double)
        case negativeAccuracy(Double)
    }

    /// Structural validation BEFORE the context can be signed
    /// (C04's gate). An invalid context is refused by name - it
    /// must never enter the evidence protocol.
    public func validateForSigning() throws {
        guard !photoID.isEmpty else {
            throw ValidationError.emptyPhotoID
        }
        guard !captureSessionID.isEmpty else {
            throw ValidationError.emptySessionID
        }
        guard case .present(let lat, let lon, let acc, _, _)
                = location else {
            return          // missing-with-reason is valid
        }
        guard lat.isFinite, lon.isFinite else {
            throw ValidationError.nonFiniteCoordinate
        }
        guard abs(lat) <= 90 else {
            throw ValidationError.latitudeOutOfRange(lat)
        }
        guard abs(lon) <= 180 else {
            throw ValidationError.longitudeOutOfRange(lon)
        }
        if let a = acc, !(a.isFinite && a >= 0) {
            throw ValidationError.negativeAccuracy(a)
        }
    }
}

// MARK: - forward-compatibility rule

public enum CaptureContextParsing {

    public enum ParseOutcome: Equatable {
        /// Known schema: the context may proceed to signing gates.
        case known(CaptureContext)
        /// Unknown schema version: PARSES (data is data) but must
        /// NEVER be treated as signable - the caller refuses with
        /// this name.
        case unknownSchema(rawVersion: String)
    }

    public static func decode(_ data: Data) throws -> ParseOutcome {
        let raw = try JSONDecoder().decode(
            RawProbe.self, from: data)
        if let schema = CaptureContextSchema(
            rawValue: raw.contextSchema) {
            let ctx = try JSONDecoder().decode(
                CaptureContext.self, from: data)
            return .known(ctx)
        }
        return .unknownSchema(rawVersion: raw.contextSchema)
    }

    private struct RawProbe: Decodable {
        let contextSchema: String

        enum CodingKeys: String, CodingKey {
            case contextSchema = "context_schema"
        }
    }
}
