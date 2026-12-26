import SwiftUI

@main
struct SonyConvApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

/// As três páginas (Câmara, Transferências e Definições) com a barra de separadores em vidro.
struct RootView: View {
    @StateObject private var model = CameraViewModel()

    var body: some View {
        ZStack {
            background
            page
                .opacity(previewing ? 0 : 1)
                .accessibilityHidden(previewing)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            GlassTabBar(model: model)
                .opacity(previewing ? 0 : 1)
                .accessibilityHidden(previewing)
        }
        .overlay {
            // por cima da página (e não noutro ecrã) para o fundo continuar a correr
            if previewing {
                PhotoPreview(model: model).transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: previewing)
        .environment(\.cover, model.cover)
        .preferredColorScheme(.dark)
        .tint(model.cover.accent)
        .animation(.easeInOut(duration: 0.6), value: model.cover)
        .alert("Atenção", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            if model.errorOffersWiFiSettings {
                Button("Abrir Wi-Fi") { model.openWiFiSettings() }
            }
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
        .onAppear { applyLaunchArguments() }
    }

    private var previewing: Bool { model.previewID != nil }

    /// Só a página de ligação mostra a capa nítida.
    private var showsCover: Bool {
        model.tab == .camera && model.media.isEmpty && model.remote == nil && !previewing
    }

    /// Um único fundo para a app toda: as capas a correr, nítidas ou desfocadas e escurecidas.
    private var background: some View {
        GeometryReader { geo in
            ZStack {
                CoverBackdrop() // enquanto o desenho das capas arranca
                CoverBackground(textBottom: geo.safeAreaInsets.bottom + ConnectScreen.reservedHeight,
                                blurred: !showsCover, initialCover: model.cover) { cover in
                    if model.cover != cover { model.cover = cover }
                }
                .ignoresSafeArea()
                LinearGradient(colors: [Color.black.opacity(0.3), Color.black.opacity(0.6)],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
                    .opacity(showsCover ? 0 : 1)
                    .animation(.easeInOut(duration: 0.6), value: showsCover)
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var page: some View {
        switch model.tab {
        case .camera: CameraTab(model: model)
        case .transfers: TransfersTab(model: model)
        case .settings: SettingsTab(model: model)
        }
    }

    /// Percurso completo contra o simulador da câmara (CI): ligar e depois disparar, importar ou abrir uma foto.
    private func runAutomation(shoot: Bool, importNew: Bool, preview: Int?) async {
        await model.connect()
        if shoot, let remote = model.remote {
            while remote.frame == nil, remote.lostConnection == nil { try? await Task.sleep(nanoseconds: 200_000_000) }
            remote.shoot()
        }
        if importNew { model.importNew() }
        if let preview, model.media.indices.contains(preview) { model.previewID = model.media[preview].id }
    }

    /// Argumentos usados pelo CI para as capturas de ecrã
    /// (ex.: -tab transfers -demo YES -demoSelect 3 -demoTransfers YES -preview 1 -cover 1).
    private func applyLaunchArguments() {
        let defaults = UserDefaults.standard
        if let raw = defaults.object(forKey: "cover") as? Int ?? Int(defaults.string(forKey: "cover") ?? ""),
           let cover = Cover(rawValue: raw) {
            model.cover = cover
        }
        if defaults.bool(forKey: "demo") {
            model.applyDemoScenario(select: defaults.integer(forKey: "demoSelect"),
                                    transfers: defaults.bool(forKey: "demoTransfers"))
            if let raw = defaults.string(forKey: "preview"), let index = Int(raw), model.media.indices.contains(index) {
                model.previewID = model.media[index].id
            }
        }
        if defaults.bool(forKey: "autoConnect") {
            Task { await runAutomation(shoot: defaults.bool(forKey: "autoShoot"), importNew: defaults.bool(forKey: "autoImport"),
                                       preview: defaults.string(forKey: "preview").flatMap(Int.init)) }
        }
        if let raw = defaults.string(forKey: "tab"), let tab = AppTab(rawValue: raw) {
            model.tab = tab
        }
    }
}

/// Barra de separadores flutuante, em vidro.
struct GlassTabBar: View {
    @ObservedObject var model: CameraViewModel
    @Environment(\.cover) private var cover

    private var pending: Int {
        model.phase == .importing ? max(0, model.progressTotal - model.progressDone) : 0
    }

    var body: some View {
        HStack(spacing: 0) {
            item(.camera, title: "Câmara", icon: "camera")
            item(.transfers, title: "Transferências", icon: "arrow.down.circle", badge: pending)
            item(.settings, title: "Definições", icon: "gearshape")
        }
        .padding(.horizontal, 6)
        .frame(height: 64)
        .glass(Capsule())
        .shadow(color: .black.opacity(0.25), radius: 20, y: 8)
        .padding(.horizontal, 14)
        .padding(.bottom, 4)
    }

    private func item(_ tab: AppTab, title: String, icon: String, badge: Int = 0) -> some View {
        let selected = model.tab == tab
        return Button {
            withAnimation(.easeInOut(duration: 0.2)) { model.tab = tab }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: selected ? icon + ".fill" : icon)
                    .font(.system(size: 20, weight: .semibold))
                    .frame(height: 24)
                    .overlay(alignment: .topTrailing) {
                        if badge > 0 {
                            Text("\(badge)")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(cover.onAccent)
                                .padding(.horizontal, 5)
                                .frame(minWidth: 18, minHeight: 18)
                                .background(Capsule().fill(cover.accent))
                                .offset(x: 12, y: -6)
                        }
                    }
                Text(title)
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(selected ? cover.accent : Palette.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(badge > 0 ? "\(title), \(badge) por transferir" : title)
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
    }
}
