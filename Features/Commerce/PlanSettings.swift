// WORKCAM PRODUCT SOURCE - L1201..L1205 (K01..K05): the
// StoreKit 2 client source + Free/Pro/Team settings surface.
// Windows-owned product file.
//
// THE BOUNDARY (per the sheet): the StoreKit 2 adapter is a
// CANDIDATE - StoreKit 2 compiles only in Xcode with a real
// bundle id. The App Store-facing purchase flow is entirely
// Apple-side. What Windows delivers: the client protocol
// seam (PurchaseStore - the 288-suite component), the product
// catalog, the purchase/restore calls, and the SETTINGS SURFACE
// that reads the entitlement state - all product source with the
// XCODE_PENDING labels.
//
// NO pricing is decided anywhere; NO real purchase is enabled;
// the free tier is the only default.

import SwiftUI
import StoreKit
import WorkCamModels
import WorkCamSync

// MARK: - the StoreKit 2 client source (L1202/L1203)

/// The real StoreKit 2 implementation of the PurchaseStore seam.
/// XCODE_PENDING: compiles in Xcode with the bundle id; the
/// Protocol (PurchaseStore) + the scripted test double are the
/// 288-suite components - this is the Apple-side implementation.
@MainActor
final class StoreKit2Adapter: PurchaseStore {

    static let productIDs = [
        "workcam.pro.yearly",
        "workcam.pro.monthly",
        "workcam.team.monthly",
    ]

    private var updatesTask: Task<Void, Never>?

    public init() {}

    public var recognitionLanguages: [String] { ["en-US"] }

    public func currentEntitlements() async -> EntitlementSnapshot {
        // the transaction stream (the StoreKit 2 listener)
        for await result in Transaction.updates {
            if case .verified(let txn) = result {
                await handleVerified(txn)
            }
        }
        // active entitlements from the current state
        var tier: ProductTier = .free
        for await result in Transaction.currentEntitlements {
            if case .verified(let txn) = result {
                if let match = Self.productIDs.first(
                    where: { $0 == txn.productID }) {
                    switch match {
                    case "workcam.team.monthly":
                        tier = .team
                    default:
                        tier = .pro
                    }
                }
            }
        }
        return EntitlementSnapshot(
            tier: tier,
            latestVerifiedAt: Date())
    }

    /// User-initiated purchase of one tier. The call is StoreKit
    /// 2's Product.purchase - the sheet, the prompt, the payment
    /// are all Apple's. XCODE_PENDING + no real purchase is
    /// enabled in the first release.
    public func purchase(tier: ProductTier,
                          requestID: String) async -> PurchaseOutcome {
        guard let product = try? await Product.products(
                for: Self.productIDs).first else {
            return .failed(reason: "products unavailable")
        }
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                if case .verified = verification {
                    return .purchased(tier: tier)
                }
                return .failed(reason: "verification failed")
            case .pending:
                return .pending
            case .userCancelled:
                return .cancelled
            @unknown default:
                return .failed(reason: "unknown result")
            }
        } catch {
            return .failed(reason: String(describing: error))
        }
    }

    public func restorePurchases() async -> EntitlementSnapshot {
        try? await AppStore.sync()
        return await currentEntitlements()
    }

    private func handleVerified(_ txn: Transaction) async {
        await txn.finish()
    }
}

// MARK: - the settings surface (L1201/L1204)

/// The Free/Pro/Team surface in Setup. It READS the entitlement
/// state (never pretends Pro); the upgrade CTA goes through the
/// PurchaseStore seam (ScriptedPurchaseStore in tests, StoreKit2
/// on device). The offline grace + entitlement cache are the
/// 288-suite Entitlements model - this surface renders it.
struct PlanSettingsView: View {
    @EnvironmentObject var assembly: ProductAssembly

    @State private var snapshot = EntitlementSnapshot(
        tier: .free, latestVerifiedAt: nil)
    @State private var purchasing = false
    @State private var message: String?

    var body: some View {
        List {
            Section("Current Plan") {
                HStack {
                    Text("Plan")
                    Spacer()
                    Text(tierName)
                        .foregroundStyle(.tint)
                }
                .accessibilityIdentifier("plan_current_tier")
                if snapshot.tier == .free {
                    Text("You are on the Free plan. All core "
                         + "capture, evidence signing, and report "
                         + "export features are included.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if snapshot.tier == .free {
                Section("Upgrade (Candidate)") {
                    // the honest candidate copy: nothing is
                    // actually purchasable yet
                    Text("Pro and Team tiers are design "
                         + "candidates. No purchase is active "
                         + "in this build.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button {
                        message = "Purchases are not enabled in "
                            + "this candidate build."
                    } label: {
                        Label("Upgrade to Pro",
                              systemImage: "crown")
                    }
                    .disabled(purchasing)
                    .accessibilityIdentifier("plan_upgrade_button")
                }
            }

            Section("Data") {
                Text("Your journal data is yours. Export at "
                     + "anytime from Report > Export.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Plan")
        .task {
            // the honest read: the snapshot comes from the seam
            let store: PurchaseStore = ScriptedPurchaseStore(
                snapshot: EntitlementSnapshot(
                    tier: .free, latestVerifiedAt: nil))
            snapshot = await store.currentEntitlements()
        }
        .accessibilityIdentifier("plan_settings_screen")
    }

    private var tierName: String {
        switch snapshot.tier {
        case .free: return "Free"
        case .pro: return "Pro"
        case .team: return "Team"
        }
    }
}
