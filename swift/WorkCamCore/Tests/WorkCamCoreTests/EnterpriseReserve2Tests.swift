// TM-04 H05/H08/H09/H10 tests: the remaining enterprise reserve.
// REAL Windows execution. EXPERIMENTAL target - never in RC4.

import XCTest
import WorkCamSync
import WorkCamEnterprise

final class SharingBrandingBackupIsolationTests: XCTestCase {

    // MARK: H05 sharing

    func test_owner_seat_is_not_shareable() {
        XCTAssertThrowsError(
            try ShareBookkeeping.grant(
                projectID: "p1", to: "m2", role: .owner,
                at: Date(),
                uuidProvider: SequentialUUIDProvider())) { e in
            XCTAssertEqual(
                e as? ShareBookkeeping.ShareError,
                .ownerSeatNotShareable)
        }
    }

    func test_grant_revoke_is_terminal_and_named() throws {
        let g = try ShareBookkeeping.grant(
            projectID: "p1", to: "m2", role: .inspector,
            at: Date(), uuidProvider: SequentialUUIDProvider())
        let revoked = try ShareBookkeeping.revoke(
            g.grantID, in: [g])
        XCTAssertEqual(revoked[0].state, .revoked)
        // revoking AGAIN is a named refusal (no silent idempotence
        // hiding a protocol bug)
        XCTAssertThrowsError(
            try ShareBookkeeping.revoke(g.grantID, in: revoked)) {
                e in
            XCTAssertEqual(
                e as? ShareBookkeeping.ShareError,
                .grantAlreadyRevoked(g.grantID))
        }
        XCTAssertThrowsError(
            try ShareBookkeeping.revoke("ghost", in: revoked)) {
                e in
            XCTAssertEqual(
                e as? ShareBookkeeping.ShareError,
                .unknownGrant("ghost"))
        }
    }

    func test_effective_role_takes_strongest_active_grant() throws {
        let uuid = SequentialUUIDProvider()
        var grants = [try ShareBookkeeping.grant(
            projectID: "p1", to: "m2", role: .viewer,
            at: Date(), uuidProvider: uuid)]
        grants.append(try ShareBookkeeping.grant(
            projectID: "p1", to: "m2", role: .inspector,
            at: Date(), uuidProvider: uuid))
        grants.append(try ShareBookkeeping.grant(
            projectID: "p1", to: "m3", role: .member,
            at: Date(), uuidProvider: uuid))
        // strongest for m2 on p1
        XCTAssertEqual(
            ShareBookkeeping.effectiveRole(
                memberID: "m2", projectID: "p1", grants: grants),
            .inspector)
        // other member, same project
        XCTAssertEqual(
            ShareBookkeeping.effectiveRole(
                memberID: "m3", projectID: "p1", grants: grants),
            .member)
        // no grants at all
        XCTAssertNil(ShareBookkeeping.effectiveRole(
            memberID: "ghost", projectID: "p1", grants: grants))
        // other project: nothing
        XCTAssertNil(ShareBookkeeping.effectiveRole(
            memberID: "m2", projectID: "p2", grants: grants))
    }

    func test_revoked_grant_stops_conferring_access() throws {
        let g = try ShareBookkeeping.grant(
            projectID: "p1", to: "m2", role: .admin,
            at: Date(), uuidProvider: SequentialUUIDProvider())
        let revoked = try ShareBookkeeping.revoke(g.grantID,
                                                  in: [g])
        XCTAssertNil(ShareBookkeeping.effectiveRole(
            memberID: "m2", projectID: "p1", grants: revoked))
    }

    // MARK: H08 branding

    private func branding(logo: String? = nil,
                          color: String? = nil,
                          footer: String? = nil)
            -> OrganizationBranding {
        OrganizationBranding(
            logoSHA256: logo, primaryColorHex: color,
            accentColorHex: nil, reportFooter: footer)
    }

    func test_valid_branding_passes() {
        XCTAssertNoThrow(try OrganizationBranding.validate(
            branding(
                logo: String(repeating: "a", count: 64),
                color: "#1A2B3C", footer: "ACME Construction Ltd.")))
        XCTAssertNoThrow(try OrganizationBranding.validate(
            OrganizationBranding()))   // all-optional defaults OK
    }

    func test_bad_logo_digest_refused_by_name() {
        XCTAssertThrowsError(
            try OrganizationBranding.validate(
                branding(logo: "nothex"))) { e in
            XCTAssertEqual(
                e as? OrganizationBranding.BrandingError,
                .invalidDigest("nothex"))
        }
        // uppercase hex refused (canonical form is lowercase)
        XCTAssertThrowsError(
            try OrganizationBranding.validate(
                branding(logo: String(repeating: "A", count: 64))))
    }

    func test_bad_color_refused() {
        for bad in ["#12", "12345", "#GGHHII", "blue"] {
            XCTAssertThrowsError(
                try OrganizationBranding.validate(
                    branding(color: bad))) { e in
                XCTAssertEqual(
                    e as? OrganizationBranding.BrandingError,
                    .invalidColor(bad))
            }
        }
    }

    func test_footer_length_bounded() {
        let long = String(repeating: "x", count: 301)
        XCTAssertThrowsError(
            try OrganizationBranding.validate(
                branding(footer: long))) { e in
            XCTAssertEqual(
                e as? OrganizationBranding.BrandingError,
                .footerTooLong(301))
        }
    }

    // MARK: H09 backup / portability

    private func backup(counts: (Int, Int, Int, Int))
            -> OrgBackupRecord {
        OrgBackupRecord(
            organizationID: "org-1",
            contentSHA256: String(repeating: "f", count: 64),
            projectCount: counts.0, originalPhotoCount: counts.1,
            issueCount: counts.2, auditEntryCount: counts.3,
            createdAt: Date(timeIntervalSince1970: 1))
    }

    func test_reconciled_manifest_passes() throws {
        let b = backup(counts: (3, 120, 45, 500))
        let m = PortabilityManifest(
            organizationID: "org-1", projectCount: 3,
            originalPhotoCount: 120, issueCount: 45,
            auditEntryCount: 500)
        XCTAssertNoThrow(try m.reconcile(with: b))
    }

    func test_count_mismatch_refused_by_name() {
        let b = backup(counts: (3, 120, 45, 500))
        let m = PortabilityManifest(
            organizationID: "org-1", projectCount: 3,
            originalPhotoCount: 119, issueCount: 45,
            auditEntryCount: 500)
        XCTAssertThrowsError(
            try m.reconcile(with: b)) { e in
            XCTAssertEqual(
                e as? PortabilityManifest.ReconcileError,
                .countMismatch(field: "originalPhotoCount",
                                backup: 120, export: 119))
        }
    }

    func test_restore_verifies_digest_first_named_refusal() {
        let b = backup(counts: (1, 1, 1, 1))
        XCTAssertNoThrow(try OrgRestore.verify(
            backup: b,
            actualContentSHA256: b.contentSHA256))
        XCTAssertThrowsError(
            try OrgRestore.verify(
                backup: b,
                actualContentSHA256: String(
                    repeating: "0", count: 64))) { e in
            XCTAssertEqual(
                e as? OrgRestore.RestoreError,
                .digestMismatch(
                    expected: b.contentSHA256,
                    actual: String(repeating: "0", count: 64)))
        }
    }

    // MARK: H10 isolation gate

    func test_cross_tenant_read_refuses_as_not_found() {
        XCTAssertEqual(
            TenantIsolationGate.check(
                rowTenantID: "t-a", queryTenantID: "t-b",
                resourceID: "res-1"),
            .refuseAsNotFound(resourceID: "res-1"))
        XCTAssertEqual(
            TenantIsolationGate.check(
                rowTenantID: "t-a", queryTenantID: "t-a",
                resourceID: "res-1"),
            .allow)
    }

    func test_listing_drops_foreign_rows_entirely() {
        let rows: [(tenantID: String, value: String)] = [
            ("t-a", "mine-1"), ("t-b", "theirs-1"),
            ("t-a", "mine-2"), ("t-c", "theirs-2"),
        ]
        let visible = TenantIsolationGate.filter(
            rows: rows, queryTenantID: "t-a")
        XCTAssertEqual(visible, ["mine-1", "mine-2"])
        // t-b sees only its own - and CANNOT learn that t-a rows
        // exist at all (not-found semantics, no leaks)
        let theirs = TenantIsolationGate.filter(
            rows: rows, queryTenantID: "t-b")
        XCTAssertEqual(theirs, ["theirs-1"])
    }
}
