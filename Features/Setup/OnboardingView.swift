// WORKCAM PRODUCT SOURCE - UO-01 M15 (the F07 residue): the
// first-launch onboarding - a one-time, three-panel walk that
// states what the app does and what the two permissions are FOR,
// before the system prompts ever appear (the user enters the
// camera/location dialogs informed, never ambushed).
//
// THE HONEST CONTRACT:
//   - @AppStorage("onboarding_completed") gates it: once
//     completed it never re-appears (a reinstall resets it - the
//     honest fresh-start state).
//   - the panels claim NOTHING the app does not do: offline-first,
//     the original-never-mutates red line, and the permission
//     scopes exactly match the F08 privacy policy (camera +
//     location ONLY - no other permission is named).
//   - the permission prompts themselves are NOT triggered here -
//     the system surfaces them at first real use; this view only
//     explains them.
//
// XCODE_PENDING: the visual pass is Apple's; the source is the
// product surface.

import SwiftUI

/// The onboarding host: shown by AppShell when the gate is off.
struct OnboardingView: View {
    @AppStorage("onboarding_completed") private var completed = false
    @State private var page = 0

    private let pageCount = 3

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                panel(
                    icon: "camera.viewfinder",
                    title: "Evidence-grade field camera",
                    body: "WorkCam captures project photos with "
                        + "tamper-evident records: every shot is "
                        + "hashed, signed where the device "
                        + "supports it, and anchored to its "
                        + "project, area and floor.")
                    .tag(0)
                panel(
                    icon: "location",
                    title: "Location stamps each photo",
                    body: "The camera permission enables capture; "
                        + "the location permission anchors each "
                        + "photo to where it was taken. Both are "
                        + "optional to GRANT - the app runs "
                        + "offline regardless, and each photo "
                        + "honestly records a missing location "
                        + "as missing.")
                    .tag(1)
                panel(
                    icon: "lock.shield",
                    title: "Originals are never modified",
                    body: "Annotations and watermarks render "
                        + "derivative copies - the original "
                        + "bytes and their evidence chain stay "
                        + "immutable forever. Everything works "
                        + "offline; syncing happens when a server "
                        + "is configured and the network exists.")
                    .tag(2)
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .accessibilityIdentifier("onboarding_panels")

            HStack {
                Button("Skip") {
                    completed = true
                }
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("onboarding_skip")
                Spacer()
                Button(page == pageCount - 1 ? "Get Started"
                                              : "Continue") {
                    if page == pageCount - 1 {
                        completed = true
                    } else {
                        withAnimation { page += 1 }
                    }
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("onboarding_continue")
            }
            .padding()
        }
    }

    private func panel(icon: String, title: String,
                       body text: String) -> some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: icon)
                .font(.system(size: 52))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text(title)
                .font(.title2.bold())
                .multilineTextAlignment(.center)
            Text(text)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
            Spacer()
        }
    }
}
