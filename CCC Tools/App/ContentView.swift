import SwiftUI

struct ContentView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        @Bindable var app = app
        TabView(selection: $app.tab) {
            Tab("Home", systemImage: "house", value: AppTab.home) {
                HomeView()
            }
            Tab("Practice", systemImage: "chevron.left.forwardslash.chevron.right", value: AppTab.practice) {
                ProblemsView()
            }
            Tab("Learn", systemImage: "book.closed", value: AppTab.learn) {
                AlgorithmsView()
            }
            Tab("Tutor", systemImage: "graduationcap", value: AppTab.tutor) {
                TutorView()
            }
            Tab("Tools", systemImage: "timer", value: AppTab.tools) {
                ToolsView()
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .sheet(isPresented: $app.showSettings) {
            SettingsView()
        }
        .task {
            await app.problems.refreshIfNeeded()
            await app.problems.refreshUser(app.settings.dmojUsername)
            // Re-check the saved DMOJ sign-in and fill in the username from it.
            if app.settings.hasDMOJToken, app.settings.dmojAccount == nil,
               let name = try? await DMOJWebBridge.shared.account(forToken: app.settings.dmojToken) {
                app.settings.dmojAccount = name
                if app.settings.dmojUsername.isEmpty {
                    app.settings.dmojUsername = name
                    await app.problems.refreshUser(name)
                }
            }
        }
    }
}

/// Toolbar button that opens Settings, shared by every tab.
struct SettingsToolbarButton: ToolbarContent {
    @Environment(AppState.self) private var app
    var body: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button { app.showSettings = true } label: {
                Image(systemName: "gearshape")
            }
            .help("Settings")
        }
    }
}

#Preview {
    ContentView().environment(AppState())
}
