// TM-04 I03 tests: StoreKit 2 seam contract. The real purchases stay
// Mac; the CONTRACT is what Windows verifies here.

import XCTest
import WorkCamModels

final class StoreAdapterTests: XCTestCase {

    // MARK: resolver contract

    func test_free_snapshot_resolves_to_free() {
        let snap = EntitlementSnapshot(tier: .free,
                                      latestVerifiedAt: nil)
        let r = EntitlementResolver.resolve(
            snapshot: snap, now: Date(timeIntervalSince1970: 0))
        XCTAssertEqual(r, .resolved(LicenseState(
            kind: .free, tier: .free)))
    }

    func test_paid_without_verification_is_refused_not_granted() {
        // a .pro snapshot with NO receipt timestamp must NEVER
        // resolve to paid features - that is a broken state and the
        // safe answer is the freeze
        let snap = EntitlementSnapshot(tier: .pro,
                                       latestVerifiedAt: nil)
        XCTAssertEqual(
            EntitlementResolver.resolve(
                snapshot: snap, now: Date()),
            .inconsistentFreeze)
    }

    func test_free_with_a_timestamp_is_also_inconsistent() {
        let snap = EntitlementSnapshot(
            tier: .free,
            latestVerifiedAt: Date(timeIntervalSince1970: 5))
        XCTAssertEqual(
            EntitlementResolver.resolve(
                snapshot: snap, now: Date()),
            .inconsistentFreeze)
    }

    func test_recently_verified_pro_resolves_active() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let snap = EntitlementSnapshot(
            tier: .pro, latestVerifiedAt: now)
        if case .resolved(let state) = EntitlementResolver.resolve(
            snapshot: snap, now: now) {
            XCTAssertEqual(state.kind, .active)
            XCTAssertEqual(state.effectiveTier, .pro)
        } else {
            XCTFail("expected resolved")
        }
    }

    func test_stale_receipt_enters_grace_not_dark() {
        let verified = Date(timeIntervalSince1970: 1_000_000)
        let now = verified.addingTimeInterval(5 * 86400)
        let snap = EntitlementSnapshot(tier: .pro,
                                       latestVerifiedAt: verified)
        if case .resolved(let state) = EntitlementResolver.resolve(
            snapshot: snap, now: now) {
            XCTAssertEqual(state.kind, .grace)
            XCTAssertEqual(state.effectiveTier, .pro)
        } else {
            XCTFail("expected resolved")
        }
    }

    // MARK: the scripted double pins the SEAM semantics

    func test_purchase_is_idempotent_per_request() async {
        let store = ScriptedPurchaseStore(snapshot: EntitlementSnapshot(
            tier: .free, latestVerifiedAt: nil))
        let first = await store.purchase(tier: .pro,
                                         requestID: "req-1")
        let replay = await store.purchase(tier: .pro,
                                          requestID: "req-1")
        XCTAssertEqual(first, .purchased(tier: .pro))
        XCTAssertEqual(replay, .purchased(tier: .pro))  // not a second charge
        // a DIFFERENT request id is a DIFFERENT purchase
        let second = await store.purchase(tier: .team,
                                          requestID: "req-2")
        XCTAssertEqual(second, .purchased(tier: .team))
    }

    func test_restore_returns_store_facts_never_fabricates() async {
        let store = ScriptedPurchaseStore(snapshot: EntitlementSnapshot(
            tier: .pro, latestVerifiedAt: nil))
        // the snapshot itself is broken (paid, never verified);
        // restore must surface it, and the RESOLVER is what refuses
        let restored = await store.restorePurchases()
        XCTAssertEqual(restored.tier, .pro)
        XCTAssertEqual(
            EntitlementResolver.resolve(
                snapshot: restored, now: Date()),
            .inconsistentFreeze)
        XCTAssertEqual(store.restoreCalls, 1)
    }

    func test_product_vocabulary_is_fixed() {
        XCTAssertEqual(ScriptedPurchaseStore.productIDs,
                       ["workcam.pro.yearly", "workcam.team.monthly"])
    }

    func test_current_entitlements_matches_constructor_facts() async {
        let now = Date(timeIntervalSince1970: 42)
        let store = ScriptedPurchaseStore(snapshot: EntitlementSnapshot(
            tier: .team, latestVerifiedAt: now))
        let snap = await store.currentEntitlements()
        XCTAssertEqual(snap, EntitlementSnapshot(
            tier: .team, latestVerifiedAt: now))
    }
}
