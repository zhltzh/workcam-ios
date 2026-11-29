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
            VStack(spacing: 16) {
                if let project = appState.activeProject {
                    Text(project.name).font(.headline)
                } else {
                    Text("Choose a project to start shooting")
                        .foregroundStyle(.secondary)
                }
                // the C queue replaces this with the real camera
                // surface (AVFoundation preview + capture)
                Image(systemName: "camera.viewfinder")
                    .font(.system(size: 64))
                    .foregroundStyle(.tertiary)
            }
            .navigationTitle("Shoot")
            .accessibilityIdentifier("shoot_home")
        }
    }
}

struct JobsHomeView: View {
    var body: some View {
        NavigationStack {
            List {
                Text("Projects")
                    .accessibilityIdentifier("jobs_projects_entry")
            }
            .navigationTitle("Jobs")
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
