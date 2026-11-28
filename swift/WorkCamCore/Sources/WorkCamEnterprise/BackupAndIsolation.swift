// TM-04 H09 + H10 (EXPERIMENTAL enterprise reserve): organization
// backup/restore/data-portability records, and the cross-tenant
// isolation gate model.
//
// H09 CONTRACT:
//   - an org backup is a RECORD: content digest + item counts +
//     timestamp. Restoring must verify the digest FIRST; a mismatch
//     is a named refusal, never a partial import
//   - portability export enumerates what leaves the org: projects,
//     originals, issues, audit - the counts must reconcile with the
//     backup record (no silent set differences)
//
// H10 CONTRACT (isolation gate, model level):
//   - an isolation CHECK is (tenantID, scope): every access query
//     the future deployment will run must carry both; the gate
//     asserts that a resource row's tenantID EQUALS the querying
//     tenant - the model mirrors what B13 proved on the single-user
//     backend (cross-owner = 404) and what the multi-tenant
//     deployment MUST enforce per row
//   - the gate is pure: callers feed (row tenant, query tenant,
//     resource id) and get allow/refuse-by-name

import Foundation

// MARK: - H09: org backup record

public struct OrgBackupRecord: Codable, Sendable, Equatable {
    public let organizationID: String
    public let contentSHA256: String
    public let projectCount: Int
    public let originalPhotoCount: Int
    public let issueCount: Int
    public let auditEntryCount: Int
    public let createdAt: Date

    public init(organizationID: String, contentSHA256: String,
                projectCount: Int, originalPhotoCount: Int,
                issueCount: Int, auditEntryCount: Int,
                createdAt: Date) {
        self.organizationID = organizationID
        self.contentSHA256 = contentSHA256
        self.projectCount = projectCount
        self.originalPhotoCount = originalPhotoCount
        self.issueCount = issueCount
        self.auditEntryCount = auditEntryCount
        self.createdAt = createdAt
    }
}

public struct PortabilityManifest: Codable, Sendable, Equatable {
    public let organizationID: String
    public let projectCount: Int
    public let originalPhotoCount: Int
    public let issueCount: Int
    public let auditEntryCount: Int

    public init(organizationID: String, projectCount: Int,
                originalPhotoCount: Int, issueCount: Int,
                auditEntryCount: Int) {
        self.organizationID = organizationID
        self.projectCount = projectCount
        self.originalPhotoCount = originalPhotoCount
        self.issueCount = issueCount
        self.auditEntryCount = auditEntryCount
    }

    /// Reconciliation against a backup record: every count must
    /// match EXACTLY - a portability export that silently drops or
    /// duplicates a category is refused by name.
    public enum ReconcileError: Error, Equatable {
        case countMismatch(field: String, backup: Int, export: Int)
    }

    public func reconcile(with backup: OrgBackupRecord) throws {
        let pairs: [(String, Int, Int)] = [
            ("projectCount", backup.projectCount, projectCount),
            ("originalPhotoCount", backup.originalPhotoCount,
             originalPhotoCount),
            ("issueCount", backup.issueCount, issueCount),
            ("auditEntryCount", backup.auditEntryCount,
             auditEntryCount),
        ]
        for (field, b, e) in pairs {
            guard b == e else {
                throw ReconcileError.countMismatch(
                    field: field, backup: b, export: e)
            }
        }
    }
}

public enum OrgRestore {
    public enum RestoreError: Error, Equatable {
        case digestMismatch(expected: String, actual: String)
    }

    /// Verify-then-restore: the digest check happens BEFORE any
    /// import step is allowed to begin.
    public static func verify(
        backup: OrgBackupRecord,
        actualContentSHA256: String) throws {
        guard backup.contentSHA256 == actualContentSHA256 else {
            throw RestoreError.digestMismatch(
                expected: backup.contentSHA256,
                actual: actualContentSHA256)
        }
    }
}

// MARK: - H10: tenant isolation gate (model level)

public enum TenantIsolationGate {

    public enum Verdict: Equatable, Sendable {
        case allow
        /// Cross-tenant reads must look like NOT FOUND (never a
        /// 403 that leaks existence) - mirrors the B13 finding.
        case refuseAsNotFound(resourceID: String)
    }

    public static func check(
        rowTenantID: String, queryTenantID: String,
        resourceID: String) -> Verdict {
        guard rowTenantID == queryTenantID else {
            return .refuseAsNotFound(resourceID: resourceID)
        }
        return .allow
    }

    /// Batch variant: a listing query returns ONLY rows of the
    /// querying tenant - foreign rows are dropped, never surfaced.
    public static func filter<T: Sendable>(
        rows: [(tenantID: String, value: T)],
        queryTenantID: String) -> [T] {
        rows.filter { $0.tenantID == queryTenantID }
            .map(\.value)
    }
}
