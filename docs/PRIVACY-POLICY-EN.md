# WorkCam Privacy Policy (DRAFT — Account Pending)

> **Status: REVIEW_REQUIRED.** Candidate draft; must be
> reviewed before any App Store submission. Written to match
> the code at `fe56afd`.

## What WorkCam does

WorkCam is an offline-first field documentation app for
construction professionals. It captures site photos with
engineering watermarks, records evidence metadata, manages
projects, and generates reports — on your device, without
requiring a network connection.

## Data we collect

**Photos.** Captured via the device camera when you tap the
shutter. Stored locally in the app's documents directory.
Camera access is requested via the standard iOS permission
dialog.

**Location.** When you grant "While Using" location access,
WorkCam records approximate GPS coordinates at capture time.
Foreground-only; never background tracking.

**Device metadata.** Each photo's record includes the device
model, capture timestamp, a location label, and a SHA-256
hash of the photo bytes. Stored in a local SQLite database.

## What we do NOT do

- No upload without explicit sync configuration.
- No analytics SDKs, ads, or third-party trackers.
- No sale or sharing of data.
- No access to contacts, photo library, microphone, or any
  other iOS data domain.
- No account required; all features work fully offline.

## Data storage and security

All data is stored on-device in the app's sandboxed
containers. On devices with Secure Enclave, the signing key
is generated and held inside the Secure Enclave and never
leaves the device; only the public key is shared upon sync
enrollment.

Default configuration points to no server. If you configure
one (Setup → Server), the app uploads only what you choose.

## Data deletion

Delete the app — iOS removes the entire sandboxed container.

## Permissions requested

| Permission | When | Purpose |
|---|---|---|
| Camera | First Shoot use | Capture photos |
| Location (While Using) | First capture | Record capture location |

No other permissions.

## Third-party dependencies

Zero third-party runtime dependencies in the app target.
The SBOM (`docs/management/windows/TM04-SBOM.json`) carries
the full inventory with zero known vulnerabilities.

## Reviewer's code-consistency checklist

- [ ] Camera: `Features/Camera/ProfessionalCameraView.swift`
- [ ] Location: `Features/Camera/CameraView.swift` —
      foreground-only, no background modes
- [ ] No analytics: grep returns nothing
- [ ] No third-party deps in the app target
- [ ] Local-only default: `ProductAssembly.swift` —
      transport=nil until configured
- [ ] SE key: `Core/Security/PhotoSigningKeyManager.swift`
- [ ] SBOM current: 0 known vulnerabilities
