import SwiftUI

@main
struct SonyConvApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

/// Ecrã de entrada (AlbumBG) por cima das três páginas: Câmara, Transferências e Definições.
struct RootView: View {
    @StateObject private var model = CameraViewModel()
    @State private var locked: Bool

    init() {
        let defaults = UserDefaults.standard
        let showLock = defaults.object(forKey: "sonyconv.showLockOnLaunch") as? Bool ?? true
        _locked = State(initialValue: showLock && !defaults.bool(forKey: "skipLock"))
    }

    var body: some View {
        let theme = model.design.theme
        ZStack {
            MainTabs(model: model)
            if locked {
                LockScreen {
                    locked = false
                }
                .transition(.identity)
                .zIndex(1)
            }
        }
        .environment(\.theme, theme)
        .preferredColorScheme(locked ? .dark : theme.colorScheme)
        .tint(theme.accent)
        .alert("Atenção", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
        .onAppear { applyLaunchArguments() }
    }

    /// Argumentos usados pelo CI para tirar capturas de ecrã de cada design
    /// (ex.: -design pelicula -tab transfers -demo YES -demoSelect 3 -demoTransfers YES -skipLock YES).
    private func applyLaunchArguments() {
        let defaults = UserDefaults.standard
        if let raw = defaults.string(forKey: "design"), let design = AppDesign(rawValue: raw) {
            model.design = design
        }
        if defaults.bool(forKey: "demo") {
            model.applyDemoScenario(select: defaults.integer(forKey: "demoSelect"),
                                    transfers: defaults.bool(forKey: "demoTransfers"))
        }
        if let raw = defaults.string(forKey: "tab"), let tab = AppTab(rawValue: raw) {
            model.tab = tab
        }
    }
}

struct MainTabs: View {
    @ObservedObject var model: CameraViewModel
    @Environment(\.theme) private var theme

    var body: some View {
        TabView(selection: $model.tab) {
            CameraTab(model: model)
                .tabItem { Label("Câmara", systemImage: "camera") }
                .tag(AppTab.camera)
            TransfersTab(model: model)
                .tabItem { Label("Transferências", systemImage: "arrow.down.circle") }
                .badge(model.phase == .importing ? max(0, model.progressTotal - model.progressDone) : 0)
                .tag(AppTab.transfers)
            SettingsTab(model: model)
                .tabItem { Label("Definições", systemImage: "gearshape") }
                .tag(AppTab.settings)
        }
        .toolbarBackground(theme.design == .estudio ? Color(.systemBackground) : theme.surface, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
    }
}

/// Fundo comum de cada página.
struct ScreenBackground: View {
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack {
            theme.background
            if theme.design == .pelicula {
                // luz vermelha de laboratório, muito suave, vinda de cima
                RadialGradient(colors: [theme.accent.opacity(0.16), .clear], center: .top, startRadius: 0, endRadius: 420)
            }
        }
        .ignoresSafeArea()
    }
}
