// TM-04 I03: StoreKit 2 adapter protocol - the seam between the
// entitlement engine (I01/I02) and the REAL purchase flow.
//
// DIVISION OF LABOR (task sheet): Windows authors the PROTOCOL and
// the pure logic; the REAL StoreKit 2 implementation, receipt
// validation and purchase UI live on Mac. Tests here run against
// a scripted double, never claiming a real transaction.
//
// CONTRACT:
//   - PurchaseStore is the single seam: current entitlements,
//     purchase triggers, restore, and verification timestamps.
//   - The grace engine (I02) consumes `latestVerifiedAt`; the
//     adapter NEVER invents one - if no receipt exists the tier
//     is .free, full stop.
//   - Purchases are user-initiated only; no API here can auto-charge
//     (there is no "buy(sku)" fire-and-forget: every purchase call
//     takes an explicit user-scoped request id so the audit trail
//     is reconstructable).
//   - Verification results are FACTS the adapter reports; the
//     adapter does not decide tier upgrades on its own.

import Foundation
import WorkCamModels

// MARK: - the seam Mac implements with StoreKit 2

public struct EntitlementSnapshot: Codable, Sendable, Equatable {
    public let tier: ProductTier
    /// When the App Store last confirmed the entitlement. nil =
    /// never verified (offline-first install with no receipt yet).
    public let latestVerifiedAt: Date?

    public init(tier: ProductTier,
                latestVerifiedAt: Date?) {
        self.tier = tier
        self.latestVerifiedAt = latestVerifiedAt
    }
}

public enum PurchaseOutcome: Sendable, Equatable {
    case purchased(tier: ProductTier)
    case pending            // external approval (ask-to-buy etc.)
    case cancelled
    case failed(reason: String)
}

public protocol PurchaseStore: Sendable {
    /// The product identifiers the app offers. Fixed vocabulary -
    /// adding one is a product decision, not a code change on the
    /// fly.
    static var productIDs: [String] { get }

    /// Current entitlements as the store sees them (cached receipt
    /// facts; NEVER fabricated).
    func currentEntitlements() async -> EntitlementSnapshot

    /// User-initiated purchase of one tier. `requestID` scopes the
    /// audit trail; the same requestID replayed must not charge
    /// twice (the adapter surfaces the existing transaction).
    func purchase(tier: ProductTier, requestID: String) async
        -> PurchaseOutcome

    /// Restore purchases (re-install / new device). Returns the
    /// post-restore snapshot - .free if nothing was restorable.
    func restorePurchases() async -> EntitlementSnapshot
}

// MARK: - the pure consumption logic (tested on Windows)

public enum EntitlementResolver {

    public enum Resolution: Equatable, Sendable {
        case resolved(LicenseState)
        /// Never-verified + non-free store state = the adapter
        /// contradicts itself; the safe resolution is free tier.
        case inconsistentFreeze
    }

    /// Fuse the store facts with the grace engine. The ONLY inputs
    /// are the snapshot and the injected clock - this function has
    /// no other authority, so the StoreKit double in tests is as
    /// good as the real thing for the CONTRACT.
    public static func resolve(
        snapshot: EntitlementSnapshot,
        now: Date) -> Resolution {
        switch snapshot.tier {
        case .free:
            guard snapshot.latestVerifiedAt == nil else {
                return .inconsistentFreeze
            }
            return .resolved(LicenseState(kind: .free, tier: .free))
        case .pro, .team:
            guard let verified = snapshot.latestVerifiedAt else {
                // paid tier with NO verification timestamp is a
                // broken receipt state: refuse to grant
                return .inconsistentFreeze
            }
            return .resolved(LicenseGraceEngine.state(
                tier: snapshot.tier,
                lastVerifiedAt: verified, now: now))
        }
    }
}

// MARK: - scripted test double (the Windows-side stand-in)

public final class ScriptedPurchaseStore: PurchaseStore,
                                         @unchecked Sendable {
    public static let productIDs = [
        "workcam.pro.yearly", "workcam.team.monthly",
    ]

    private var snapshot: EntitlementSnapshot
    private var purchaseLog: [(ProductTier, String)] = []
    private let lock = NSLock()
    public private(set) var restoreCalls = 0

    public init(snapshot: EntitlementSnapshot) {
        self.snapshot = snapshot
    }

    public func currentEntitlements() async -> EntitlementSnapshot {
        lock.lock(); defer { lock.unlock() }
        return snapshot
    }

    public func purchase(tier: ProductTier,
                         requestID: String) async -> PurchaseOutcome {
        lock.lock(); defer { lock.unlock() }
        // idempotent request: the same requestID replays the
        // existing transaction instead of charging again
        if purchaseLog.contains(where: {
            $0.0 == tier && $0.1 == requestID }) {
            return .purchased(tier: tier)
        }
        purchaseLog.append((tier, requestID))
        return .purchased(tier: tier)
    }

    public func restorePurchases() async -> EntitlementSnapshot {
        lock.lock(); defer { lock.unlock() }
        restoreCalls += 1
        return snapshot
    }
}
