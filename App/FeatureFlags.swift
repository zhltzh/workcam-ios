// WORKCAM PRODUCT SOURCE - B14 FeatureFlag isolation.
// Windows-owned product file. The stable/candidate boundary the
// task sheets have been enforcing in the backend lives here as
// the app-side compile-time + runtime gate.
//
// RULES (the marathon's own):
//   - candidates are LINK-ABLE but OFF by default: shipping
//     binaries never run experimental algorithms unless a
//     build flag explicitly turns them on
//   - every flag names its review state in the comments; turning
//     one on is a PRODUCT decision, never a code slip

import Foundation

struct FeatureFlags {
    // MARK: - stable (first-release scope)

    // (nothing needs a flag: capture, projects, evidence
    // signing V1.1, offline queue, reports, measurement basics
    // are the product)

    // MARK: - experimental candidates (default OFF)

    /// V2 evidence protocol candidate. REVIEW_REQUIRED: the B10
    /// review package's five decision points (Mac + lead signoff
    /// required). OFF = the app signs V1.1 only (the stable,
    /// historical, never-modified format).
    var evidenceV2Candidate = false

    /// Registration candidate (E07). EXPERIMENTAL: real-photo
    /// validation pending (Mac device pass); the compare view
    /// still offers MANUAL alignment when this is off.
    var autoRegistration = false

    /// Scene classification candidate (E12). EXPERIMENTAL: the
    /// research doc rejected third-party taggers on license
    /// grounds; the heuristic prototype is advisory-only and off
    /// until a real-photo review on the E14 set.
    var sceneClassification = false

    /// Flatness (D10) and volume (E14) measurement candidates.
    /// EXPERIMENTAL: no tolerance/verdict APIs exist - product
    /// must decide engineering tolerances first.
    var advancedMeasurement = false

    /// OCR label capture (E09). The CONTRACT + confirmation
    /// machine is stable (tested), but ON-DEVICE recognition
    /// needs Apple Vision - DEVICE_PENDING. OFF hides the UI
    /// until the Mac device pass reports accuracy on the
    /// 108-sample set.
    var ocrLabeling = false

    /// Enterprise components. Isolated by DESIGN (the
    /// WorkCamEnterprise package target is not even linked into
    /// the app product dependencies); this flag exists so any
    /// future link keeps the default off.
    var enterpriseFeatures = false
}
