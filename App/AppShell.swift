// WORKCAM PRODUCT SOURCE - B04 navigation + the app entry shell.
// Windows-owned product file. A tab-first information
// architecture built for field work:
//   SHOOT  - the camera, one tap away from the home screen
//   JOBS   - projects, photos, inspections
//   REPORT - generation + evidence export
//   SETUP  - sync, trust states, about
//
// The inherited Mac files (WorkCamApp/ContentView) are untouched;
// this shell is the NEW product surface. Swapping the entry is a
// one-line change for Mac (scene root), keeping the prototype
// reachable until acceptance.

import SwiftUI

enum AppTab: Hashable {
    case shoot
    case jobs
    case report
    case setup
}

struct AppShell: View {
    @EnvironmentObject var assembly: ProductAssembly
    @EnvironmentObject var appState: AppState
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView(selection: $appState.selectedTab) {
            ShootHomeView()
                .tabItem { Label("Shoot", systemImage: "camera") }
                .tag(AppTab.shoot)
            JobsHomeView()
                .tabItem { Label("Jobs", systemImage: "folder") }
                .tag(AppTab.jobs)
            ReportHomeView()
                .tabItem { Label("Report",
                                 systemImage: "doc.richtext") }
                .tag(AppTab.report)
            SetupHomeView()
                .tabItem { Label("Setup",
                                 systemImage: "gearshape") }
                .tag(AppTab.setup)
        }
        // F04: the foreground drain - walking back online is the
        // natural moment the queue empties (with a transport
        // configured; offline it is a harmless no-op)
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                Task { try? await assembly.syncNow() }
            }
        }
    }
}

// MARK: - placeholder host views (the C/D/I/K queues fill them
// with real product screens; the shell compiles + routes today)

struct ShootHomeView: View {
    @EnvironmentObject var appState: AppState
    var body: some View {
        NavigationStack {
            // The professional camera (C queue). The inherited
            // prototype CameraView stays reachable via the
            // prototype path until Mac acceptance.
            ProfessionalCameraView()
        }
    }
}

struct JobsHomeView: View {
    @EnvironmentObject var appState: AppState
    var body: some View {
        NavigationStack {
            ProjectsListView()
        }
    }
}

struct SetupHomeView: View {
    @EnvironmentObject var assembly: ProductAssembly

    var body: some View {
        NavigationStack {
            List {
                NavigationLink("Sync Status") {
                    SyncStatusView()
                }
                .accessibilityIdentifier("setup_sync_entry")
                NavigationLink("Trust Status") {
                    TrustStatusView()
                }
                .accessibilityIdentifier("setup_trust_entry")
                NavigationLink("Device Enrollment") {
                    DeviceEnrollmentSheet()
                }
                .accessibilityIdentifier("setup_enrollment_entry")
                // F13: the conflict decisions surface
                NavigationLink {
                    ConflictQueueView()
                        .environmentObject(assembly)
                } label: {
                    HStack {
                        Label("Conflicts", systemImage: "exclamationmark.arrow.triangle.2.circlepath")
                        Spacer()
                        let n = assembly.outbox.loadAll()
                            .filter { $0.state == .conflict }.count
                        if n > 0 {
                            Text("\(n)")
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Capsule()
                                    .fill(.orange.opacity(0.2)))
                                .foregroundStyle(.orange)
                        }
                    }
                }
                .accessibilityIdentifier("setup_conflicts_entry")
            }
            .navigationTitle("Setup")
        }
    }
}

// MARK: - I03/I07: the sync status surface (outbox visibility)

struct SyncStatusView: View {
    @EnvironmentObject var assembly: ProductAssembly
    @State private var pending = 0
    @State private var message = "Up to date"

    var body: some View {
        List {
            HStack {
                Text("Pending operations")
                Spacer()
                Text("\(pending)")
                    .font(.title3.monospacedDigit())
            }
            .accessibilityIdentifier("sync_pending_count")
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .navigationTitle("Sync")
        .task {
            // the REAL outbox engine (the J-queue contract: the
            // UI never fakes 'synced' - pending stays visible
            // until the server acknowledges)
            pending = assembly.outbox.pendingCount
            message = pending == 0
                ? "All operations confirmed by the server."
                : "Operations are queued locally. They will "
                  + "upload when the network is available. "
                  + "Nothing is lost while offline."
        }
        .refreshable {
            try? await assembly.syncNow()
            pending = assembly.outbox.pendingCount
        }
    }
}
