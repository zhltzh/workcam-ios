// WORKCAM PRODUCT SOURCE - BREAKTHROUGH-02 H07: the upload
// session-expiry policy - the pure decision the App layer's byte
// uploader consults. FOUND AS DEFECT #47: a resume against an
// EXPIRED server session (the server GC'd it; the status probe
// 404s) left the bookkeeping id in place forever - the client
// would retry the dead id on every attempt, never recovering
// without a manual clear.
//
// THE POLICY (pure, Windows-testable): an error describing the
// session as GONE (404/410/not found/expired) means the resume
// path is dead - the honest recovery is to CLEAR the stale id
// and START A FRESH SESSION on the same attempt. A mismatched
// echo keeps the existing clear-and-refuse semantics (a
// proxied/stale OPEN response is unsafe to build on - a hostile
// middlebox is not an expiry; restarting blindly against it
// would be wrong). Every other error (network, 5xx, disk)
// stays the caller's business - the session may still be alive.

import Foundation

public enum UploadRecovery {

    /// The session-expiry signatures the typed refusals carry
    /// (the URLSessionUploadTransport wraps HTTP status codes
    /// into "HTTP <code>" strings; the backend speaks the same
    /// shapes). Exposed for the tests - every signature is
    /// pinned through this accessor.
    public static let expiredSignatures: [String] = [
        "HTTP 404", "HTTP 410",
        "not found", "no such session",
        "session expired", "session_expired",
        "upload session not found",
    ]

    /// H07: after a failed RESUME, is the saved session id dead
    /// (expired server-side) - meaning the honest recovery is to
    /// clear it and start a FRESH session on this same attempt?
    public static func sessionExpired(
            _ errorDescription: String) -> Bool {
        let lowered = errorDescription.lowercased()
        return expiredSignatures.contains {
            lowered.contains($0.lowercased())
        }
    }

    /// The echo-mismatch refusal (the existing, unchanged
    /// semantics): a stale/proxied OPEN response - unsafe to
    /// build on; the id clears but the attempt does NOT restart.
    public static func echoMismatch(
            _ errorDescription: String) -> Bool {
        errorDescription.contains(
            "session open response echoes")
    }
}
