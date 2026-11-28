// TM-04 H05 + H08 (EXPERIMENTAL enterprise reserve): project
// sharing/access-control experiment and enterprise report branding.
// Never enters RC4 / the single-user product without a product
// review.
//
// H05 CONTRACT (sharing):
//   - a ShareGrant is (project, grantee, role, scope): the role
//     reuses the H03 EnterpriseRole matrix - sharing cannot invent
//     privileges the matrix refuses (deny-by-default inheritance)
//   - grants are enumerable + revocable; revocation is terminal
//     for that grant id (re-share mints a NEW id, audit stays)
//   - an effective-access check walks OWN memberships + grants and
//     takes the STRONGEST allowed role - but never exceeds the
//     project-scoped matrix
//
// H08 CONTRACT (branding):
//   - an organization MAY pin branding (logo bytes digest, two
//     brand colors, report footer text) used by the report engine
//   - branding is DATA: no field is required, defaults are the
//     product's own; logo digest is validated (64-hex) so a broken
//     upload cannot poison every report

import Foundation
import WorkCamModels
import WorkCamSync       // UUIDProvider (C14 injection seam)

// MARK: - H05: share grants

public struct ShareGrant: Codable, Sendable, Equatable {
    public enum State: String, Codable, Sendable, Equatable {
        case active
        case revoked
    }

    public let grantID: String
    public let projectID: String
    public let granteeMemberID: String
    public let role: EnterpriseRole
    public let grantedAt: Date
    public var state: State

    public init(grantID: String, projectID: String,
                granteeMemberID: String, role: EnterpriseRole,
                grantedAt: Date) {
        self.grantID = grantID
        self.projectID = projectID
        self.granteeMemberID = granteeMemberID
        self.role = role
        self.grantedAt = grantedAt
        self.state = .active
    }
}

public enum ShareBookkeeping {

    public enum ShareError: Error, Equatable {
        case ownerSeatNotShareable
        case grantAlreadyRevoked(String)
        case unknownGrant(String)
    }

    /// Grant a role on a project. The OWNER seat is not shareable
    /// (org-level protocol owns owner transfers - H02/H03 rule).
    public static func grant(
        projectID: String, to grantee: String,
        role: EnterpriseRole, at: Date,
        uuidProvider: UUIDProvider) throws -> ShareGrant {
        guard role != .owner else {
            throw ShareError.ownerSeatNotShareable
        }
        return ShareGrant(
            grantID: "share-" + uuidProvider.next(),
            projectID: projectID, granteeMemberID: grantee,
            role: role, grantedAt: at)
    }

    /// Revoke by id: terminal. A re-share mints a NEW grant id.
    public static func revoke(_ grantID: String,
                              in grants: [ShareGrant]) throws
            -> [ShareGrant] {
        guard let target = grants.first(where: {
            $0.grantID == grantID }) else {
            throw ShareError.unknownGrant(grantID)
        }
        guard target.state == .active else {
            throw ShareError.grantAlreadyRevoked(grantID)
        }
        return grants.map {
            $0.grantID == grantID
                ? ShareGrant(grantID: $0.grantID,
                             projectID: $0.projectID,
                             granteeMemberID: $0.granteeMemberID,
                             role: $0.role,
                             grantedAt: $0.grantedAt) : $0
        }.map { g in
            var copy = g
            if g.grantID == grantID { copy.state = .revoked }
            return copy
        }
    }

    /// Effective access = the STRONGEST role across active grants.
    /// nil = no access. The caller still gates actions through the
    /// H03 matrix; this never returns .owner (not shareable).
    public static func effectiveRole(
        memberID: String, projectID: String,
        grants: [ShareGrant]) -> EnterpriseRole? {
        let active = grants.filter {
            $0.state == .active
            && $0.projectID == projectID
            && $0.granteeMemberID == memberID
        }
        // strength order for project work: viewer < member <
        // inspector < admin (owner cannot appear - not shareable)
        let strength: [EnterpriseRole: Int] = [
            .viewer: 0, .member: 1, .inspector: 2, .admin: 3,
        ]
        return active.map(\.role)
            .max { (strength[$0] ?? -1) < (strength[$1] ?? -1) }
    }
}

// MARK: - H08: organization branding

public struct OrganizationBranding: Codable, Sendable, Equatable {
    public let logoSHA256: String?     // digest of the logo bytes
    public let primaryColorHex: String?    // "#RRGGBB"
    public let accentColorHex: String?
    public let reportFooter: String?

    public init(logoSHA256: String? = nil,
                primaryColorHex: String? = nil,
                accentColorHex: String? = nil,
                reportFooter: String? = nil) {
        self.logoSHA256 = logoSHA256
        self.primaryColorHex = primaryColorHex
        self.accentColorHex = accentColorHex
        self.reportFooter = reportFooter
    }

    public enum BrandingError: Error, Equatable {
        case invalidDigest(String)
        case invalidColor(String)
        case footerTooLong(Int)
    }

    /// Validation at the SET boundary so every report render after
    /// that point can trust the stored branding.
    public static func validate(_ branding: OrganizationBranding)
            throws {
        if let d = branding.logoSHA256 {
            let ok = d.count == 64
                && d.allSatisfy { $0.isHexDigit }
                && d == d.lowercased()
            guard ok else {
                throw BrandingError.invalidDigest(d)
            }
        }
        for c in [branding.primaryColorHex,
                  branding.accentColorHex] {
            if let c {
                let hex = c.hasPrefix("#") ? String(c.dropFirst()) : c
                guard hex.count == 6,
                      hex.allSatisfy({ $0.isHexDigit }) else {
                    throw BrandingError.invalidColor(c)
                }
            }
        }
        if let f = branding.reportFooter, f.count > 300 {
            throw BrandingError.footerTooLong(f.count)
        }
    }
}
