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
    @State private var tab: AppTab = .shoot

    @EnvironmentObject var assembly: ProductAssembly
    @EnvironmentObject var appState: AppState

    var body: some View {
        TabView(selection: $tab) {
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

struct ReportHomeView: View {
    var body: some View {
        NavigationStack {
            List {
                Text("Reports")
                    .accessibilityIdentifier("report_home_entry")
            }
            .navigationTitle("Report")
        }
    }
}

struct SetupHomeView: View {
    var body: some View {
        NavigationStack {
            List {
                Text("Sync")
                    .accessibilityIdentifier("setup_sync_entry")
                Text("Trust")
                    .accessibilityIdentifier("setup_trust_entry")
            }
            .navigationTitle("Setup")
        }
    }
}
