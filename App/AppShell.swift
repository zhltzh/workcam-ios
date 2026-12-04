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
    /// M15 (the F07 residue): the one-time first-launch gate -
    /// @AppStorage so a completed onboarding survives restarts.
    @AppStorage("onboarding_completed") private var
        onboardingCompleted = false

    var body: some View {
        Group {
            if !onboardingCompleted {
                OnboardingView()
            } else {
                mainTabs
            }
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

    /// M15: the tabs live behind the onboarding gate - the first
    /// launch explains the app, then the product appears.
    private var mainTabs: some View {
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
                // I06: the offline confirmed-text search
                NavigationLink {
                    TextSearchView()
                        .environmentObject(assembly)
                } label: {
                    Label("Text Search",
                          systemImage: "text.magnifyingglass")
                }
                .accessibilityIdentifier(
                    "setup_text_search_entry")
                // UO-01 L13: the branding settings (the company
                // name / report prefix / logo reference ride the
                // v11 KV; the composer reads them at report time)
                NavigationLink {
                    BrandingSettingsView()
                        .environmentObject(assembly)
                } label: {
                    Label("Report Branding",
                          systemImage: "paintbrush")
                }
                .accessibilityIdentifier(
                    "setup_branding_entry")
                // UO-01 E06: the storage audit - the orphan-file
                // report + the MANUAL quarantine (the red line:
                // quarantine moves, never deletes)
                NavigationLink {
                    StorageAuditView()
                        .environmentObject(assembly)
                } label: {
                    Label("Storage Audit",
                          systemImage: "internaldrive")
                }
                .accessibilityIdentifier(
                    "setup_storage_audit_entry")
            }
            .navigationTitle("Setup")
        }
    }
}

// MARK: - UO-01 L13 (the D12 residue): the branding editor

/// The branding KV editor - the company name, the report-number
/// prefix, and the logo's digest reference. Saves are REAL v11
/// writes (the composer consumes them at the next report); a nil
/// repository is the honest refusal.
struct BrandingSettingsView: View {
    @EnvironmentObject var assembly: ProductAssembly
    @State private var companyName = ""
    @State private var reportPrefix = ""
    @State private var saveMessage: String?

    var body: some View {
        Form {
            Section("Report Header") {
                TextField("Company name (optional)",
                          text: $companyName)
                    .accessibilityIdentifier("brand_company_name")
                TextField("Report number prefix (optional)",
                          text: $reportPrefix)
                    .accessibilityIdentifier("brand_report_prefix")
            }
            Section {
                Button("Save") { save() }
                    .disabled(assembly.brandSettings == nil)
                    .accessibilityIdentifier("brand_save_button")
                if let saveMessage {
                    Text(saveMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("brand_save_message")
                }
            } footer: {
                Text("The company name heads every report; the "
                     + "prefix joins the report number (e.g. "
                     + "ACME- \(reportNumberExample)). The "
                     + "original photos and their evidence are "
                     + "never touched.")
            }
        }
        .navigationTitle("Report Branding")
        .onAppear {
            companyName = assembly.brandSettings?
                .get(.companyName) ?? ""
            reportPrefix = assembly.brandSettings?
                .get(.reportPrefix) ?? ""
        }
    }

    private var reportNumberExample: String {
        "rpt-0001"
    }

    private func save() {
        guard let repo = assembly.brandSettings else {
            saveMessage = "The local database is unavailable - " +
                "the branding was NOT saved."
            return
        }
        do {
            try repo.set(.companyName, companyName)
            try repo.set(.reportPrefix, reportPrefix)
            saveMessage = "Saved. The next report carries the " +
                "branding."
        } catch {
            saveMessage = "Save failed: \(error). Nothing was " +
                "written."
        }
    }
}

// MARK: - I03/I07 + F07/F08: the sync status surface (outbox
// visibility + the byte-upload path)

struct SyncStatusView: View {
    @EnvironmentObject var assembly: ProductAssembly
    @EnvironmentObject var appState: AppState
    @State private var pending = 0
    @State private var message = "Up to date"

    // F07: the byte-upload state (the metadata queue and the
    // byte queue are two different truths - shown separately)
    @State private var unboundPhotos: [PhotoRecord] = []
    @State private var uploading = false
    @State private var uploadLog: [String] = []

    var body: some View {
        List {
            Section("Metadata Queue") {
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
            Section("Original Bytes") {
                if uploading {
                    HStack {
                        ProgressView()
                        Text("Uploading originals…")
                            .padding(.leading, 8)
                    }
                } else if unbundledIsEmpty {
                    Label("All originals are on the server.",
                          systemImage: "checkmark.icloud")
                        .foregroundStyle(.green)
                        .font(.callout)
                } else {
                    Text("\(unboundPhotos.count) photo"
                         + "\(unboundPhotos.count == 1 ? "" : "s") "
                         + "have metadata synced but the bytes are "
                         + "still only on this device.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button {
                        uploadAll()
                    } label: {
                        Text("Upload Originals")
                            .frame(maxWidth: .infinity,
                                   minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(endpoint == nil)
                    .accessibilityIdentifier("sync_upload_originals")
                }
                ForEach(uploadLog.suffix(6), id: \.self) { line in
                    Text(line)
                        .font(.system(size: 11,
                                      design: .monospaced))
                        .foregroundStyle(
                            line.contains("confirmed")
                                ? .green : .orange)
                }
            }
        }
        .navigationTitle("Sync")
        .task {
            reload()
        }
        .refreshable {
            try? await assembly.syncNow()
            reload()
        }
    }

    private var unbundledIsEmpty: Bool {
        unboundPhotos.isEmpty
    }

    private var endpoint: URL? {
        UserDefaults.standard
            .string(forKey: "workcam.server.endpoint")
            .flatMap(URL.init(string:))
    }

    private func reload() {
        pending = assembly.outbox.pendingCount
        message = pending == 0
            ? "All operations confirmed by the server."
            : "Operations are queued locally. They will "
              + "upload when the network is available. "
              + "Nothing is lost while offline."
        // the byte truth: on disk, not yet bound server-side
        var unbound: [PhotoRecord] = []
        for project in assembly.projects
                .list(includeDeleted: true) {
            unbound.append(contentsOf:
                assembly.photos.list(
                    projectID: project.projectID,
                    includeDeleted: true)
                .filter { $0.hasOriginalOnDisk && !$0.isBound })
        }
        unboundPhotos = unbound
    }

    /// F07/F08: upload each unbound original - resume-aware, one
    /// photo at a time (bounded; the per-photo result is appended
    /// to the log verbatim - no blanket Done).
    private func uploadAll() {
        guard let endpoint else { return }
        uploading = true
        uploadLog = []
        let photos = unboundPhotos
        Task {
            for photo in photos {
                let outcome = await PhotoByteUploader.upload(
                    photo: photo, endpoint: endpoint)
                uploadLog.append(
                    "\(outcome.photoID): "
                    + (outcome.uploaded ? "confirmed" : "FAILED - ")
                    + outcome.detail)
                if outcome.uploaded {
                    // the server bound it - the local row follows
                    // (the honest F3 fact, never a guess)
                    var bound = photo
                    bound.isBound = true
                    try? assembly.photos.save(bound)
                }
            }
            uploading = false
            reload()
        }
    }
}
