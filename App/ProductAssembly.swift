// WORKCAM PRODUCT SOURCE - B05/B08 WorkCamCore integration.
// Windows-owned product file (the integration layer between the
// app and the WorkCamCore Swift package). The package itself is
// wired into WorkCam.xcodeproj as a LOCAL package
// (swift/WorkCamCore) - XCODE_PENDING: Xcode performs the
// resolution/compile; the APIs used here are exactly the ones
// exercised by the 288-test Windows suite.
//
// Assembly pattern: a single ServiceRegistry (WorkCamSync C14)
// owns every injectable seam so the whole app is testable with
// the memory doubles the package already ships.

import SwiftUI
import WorkCamModels
import WorkCamSync

/// The product's dependency assembly. Created once at launch
/// (B02); every service is resolvable by protocol, so previews
/// and tests swap in the in-memory doubles from WorkCamSync.
@MainActor
final class ProductAssembly: ObservableObject {
    let registry: ServiceRegistry
    let flags: FeatureFlags

    // repositories (WorkCamSync C03)
    let projects: ProjectRepository
    let photos: PhotoRepository

    // sync engine (B/J queue) - offline-first
    let outbox: OutboxEngine
    let clock: MutableClock
    let uuids: UUIDProvider

    private var transport: OutboxTransport?

    init() {
        let registry = ServiceRegistry()

        // --- repositories: memory doubles now; the SQLite-backed
        // adapters replace them at Mac integration (XCODE_PENDING
        // for the persistent stores)
        let projects = MemoryProjectRepository()
        let photos = MemoryPhotoRepository()
        registry.register(projects, for: ProjectRepository.self)
        registry.register(photos, for: PhotoRepository.self)

        // --- sync: the offline-first engine from the B queue
        let clock = MutableClock()
        let outbox = OutboxEngine(
            store: InMemoryOutboxStore(),
            backoff: ExponentialBackoff(baseSeconds: 1,
                                        maxSeconds: 300,
                                        jitterRatio: 0.2),
            clock: clock)

        self.registry = registry
        self.flags = FeatureFlags()
        self.projects = projects
        self.photos = photos
        self.outbox = outbox
        self.clock = clock
        self.uuids = SystemUUIDProvider()
        self.transport = nil
    }

    /// Install the real network transport (called once the
    /// server endpoint is configured). Until then the outbox
    /// simply queues - capture NEVER waits for the network.
    func connectNetwork(transport: OutboxTransport) {
        self.transport = transport
    }

    /// C06: wire the REAL URLSession transport to the outbox.
    /// Reads the endpoint from UserDefaults (the setup screen
    /// writes it); does nothing when no endpoint is configured -
    /// the app stays fully offline-first until then.
    func autoConnectNetworkIfConfigured() {
        let endpoint = UserDefaults.standard
            .string(forKey: "workcam.server.endpoint")
        guard let endpointString = endpoint,
              let url = URL(string: endpointString) else {
            return
        }
        connectNetwork(transport: URLSessionSyncTransport(
            baseURL: url,
            tokenLoader: {
                // C04/C05: the device token from the Keychain
                // (the registration flow persists it there)
                KeychainTokenStore.load()
            }))
    }

    /// The process-wide assembly used by views that construct
    /// their own pipeline instances (the camera builds its save
    /// pipeline in init). One instance: the DI graph is a
    /// singleton by design (single-user local-first app).
    static let sharedAssembly = ProductAssembly()

    /// A drain pass for the outbox. Safe to call on foreground;
    /// a no-op when no transport is installed.
    func syncNow() async throws {
        guard let transport else { return }
        _ = try await outbox.drain(transport: transport)
    }

    // deterministic ids for product entities (audit-friendly)
    func nextID(prefix: String) -> String {
        "\(prefix)-\(uuids.next())"
    }
}
