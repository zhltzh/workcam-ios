// WORKCAM PRODUCT SOURCE - A04: THE app entry.
// Windows-owned product file. This is the REAL launch path:
//   WorkCamApp (entry) -> product boot (assembly + state +
//   AppShell tabs) with the inherited prototype one flag away
//   (the safe fallback path the task sheet requires).
//
// XCODE_PENDING: the actual @main resolution is Xcode's; the
// boot sequence, DI wiring and the prototype-fallback switch
// are product source.

import SwiftUI

@main
struct WorkCamApp: App {
    // Boot order (A03): the assembly owns every service; the
    // app state consumes it. StateObject initializer order is
    // explicit so the DI graph is complete before any view runs.
    @StateObject private var assembly: ProductAssembly
    @StateObject private var appState: AppState

    init() {
        let assembly = ProductAssembly()
        _assembly = StateObject(wrappedValue: assembly)
        _appState = StateObject(wrappedValue:
            AppState(assembly: assembly))
        // C06: wire the real transport when an endpoint is
        // configured; offline-first until then
        assembly.autoConnectNetworkIfConfigured()
    }

    /// The inherited prototype stays reachable while the product
    /// screens go through Mac acceptance (A06: safe fallback).
    /// Flip to .prototype to boot the KEY-03 UI verbatim.
    static let bootMode: BootMode = .product

    enum BootMode {
        case product      // AppShell (the product tabs)
        case prototype    // ContentView (Mac's KEY-03 screen)
    }

    var body: some Scene {
        WindowGroup {
            switch Self.bootMode {
            case .product:
                AppShell()
                    .environmentObject(assembly)
                    .environmentObject(appState)
            case .prototype:
                ContentView()
            }
        }
    }
}

    var body: some Scene {
        WindowGroup {
            switch Self.bootMode {
            case .product:
                AppShell()
                    .environmentObject(assembly)
                    .environmentObject(appState)
            case .prototype:
                ContentView()
            }
        }
    }
}
