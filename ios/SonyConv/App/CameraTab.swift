import SwiftUI

/// Página 1: ligação à câmara; depois de ligar, as fotos (todas por selecionar).
struct CameraTab: View {
    @ObservedObject var model: CameraViewModel

    var body: some View {
        Group {
            if let remote = model.remote {
                RemoteScreen(session: remote) { model.closeRemote() }
            } else if model.media.isEmpty {
                ConnectScreen(model: model)
            } else {
                PhotosScreen(model: model)
            }
        }
        .fullScreenCover(isPresented: Binding(
            get: { model.previewID != nil },
            set: { if !$0 { model.previewID = nil } }
        )) {
            PhotoPreview(model: model)
                .environment(\.cover, model.cover)
                .preferredColorScheme(.dark)
        }
    }
}

// MARK: - Ligação

/// Só a capa a fluir, o nome da câmara e o botão Ligar.
struct ConnectScreen: View {
    @ObservedObject var model: CameraViewModel

    private var connecting: Bool { model.phase == .connecting }
    private let buttonHeight: CGFloat = 56

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                // enquanto o desenho das capas arranca, aparece a capa desfocada
                CoverBackdrop()
                CoverBackground(textBottom: geo.safeAreaInsets.bottom + 16 + buttonHeight + 74) { cover in
                    if model.cover != cover { model.cover = cover }
                }
                .ignoresSafeArea()

                VStack(spacing: 12) {
                    statusLine
                    Button {
                        if connecting { model.cancelConnect() } else { model.startConnect() }
                    } label: {
                        HStack(spacing: 10) {
                            if connecting {
                                ProgressView().tint(Palette.text)
                            } else {
                                Image(systemName: "wifi")
                            }
                            Text(connecting ? "Cancelar" : "Ligar à câmara")
                        }
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Palette.text)
                        .frame(maxWidth: .infinity, minHeight: buttonHeight)
                        .background(Capsule().fill(.ultraThinMaterial))
                        .background(Capsule().fill(model.cover.accent.opacity(0.35)))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.35), lineWidth: 1))
                        .shadow(color: model.cover.glow.opacity(0.35), radius: 24, y: 10)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(connecting ? "Parar a ligação" : "Procura a Sony A6000 na rede Wi-Fi a que o iPhone está ligado")
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sony A6000")
    }

    /// Uma linha curta por cima do botão, só enquanto liga.
    @ViewBuilder
    private var statusLine: some View {
        if connecting {
            Text(model.connectStatus ?? "A ligar…")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Palette.text)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .glass(Capsule())
                .transition(.opacity.combined(with: .move(edge: .bottom)))
        }
    }
}

// MARK: - Fotos

struct PhotosScreen: View {
    @ObservedObject var model: CameraViewModel

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 3)
    private var newCount: Int { model.newItems.count }
    private var allSelected: Bool { !model.media.isEmpty && model.selection.count == model.media.count }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ScreenHeader(title: "Fotos", subtitle: subtitle) {
                    HStack(spacing: 6) {
                        Button(allSelected ? "Nenhuma" : "Todas") {
                            if allSelected { model.clearSelection() } else { model.selectAll() }
                        }
                        .buttonStyle(GlassButtonStyle(compact: true))
                        .disabled(model.phase == .importing)
                        Menu {
                            Button("Atualizar lista") { Task { await model.connect() } }
                            Button("Desligar da câmara", role: .destructive) { model.disconnect() }
                        } label: {
                            GlassIcon(systemName: "ellipsis")
                        }
                        .disabled(model.phase == .importing)
                        .accessibilityLabel("Opções")
                    }
                }
                .padding(.horizontal, 8)
                .padding(.top, 8)

                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach(model.media) { item in
                        MediaCell(item: item,
                                  isSelected: model.selection.contains(item.id),
                                  isImported: model.isImported(item),
                                  state: model.states[item.id],
                                  onOpen: { model.previewID = item.id },
                                  onToggle: { model.toggle(item) })
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 16)
        }
        .refreshable { await model.connect() }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            ImportBar(model: model)
        }
    }

    private var subtitle: String {
        if !model.selection.isEmpty { return "\(model.selection.count) de \(model.media.count) selecionadas" }
        return newCount == 0 ? "Tudo importado" : "\(newCount) por importar"
    }
}

/// Toque na foto = pré-visualizar; toque no círculo = selecionar.
struct MediaCell: View {
    @Environment(\.cover) private var cover
    let item: CameraMedia
    let isSelected: Bool
    let isImported: Bool
    let state: CameraViewModel.ItemState?
    let onOpen: () -> Void
    let onToggle: () -> Void

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay { Thumbnail(item: item) }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(cover.accent, lineWidth: isSelected ? 3 : 0)
            )
            .overlay { stateOverlay }
            .overlay(alignment: .bottomLeading) { badges.padding(7) }
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .onTapGesture(perform: onOpen)
            .overlay(alignment: .topTrailing) {
                Button(action: onToggle) {
                    ZStack {
                        Circle()
                            .fill(isSelected ? AnyShapeStyle(cover.accent) : AnyShapeStyle(.ultraThinMaterial))
                        Circle()
                            .strokeBorder(Color.white, lineWidth: isSelected ? 0 : 2)
                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(cover.onAccent)
                        }
                    }
                    .frame(width: 26, height: 26)
                    .shadow(color: .black.opacity(0.3), radius: 2)
                    .padding(6)
                    .frame(width: 48, height: 48, alignment: .topTrailing)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isSelected ? "Desmarcar \(item.filename)" : "Selecionar \(item.filename)")
            }
            .animation(.easeOut(duration: 0.15), value: isSelected)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(item.filename)
            .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
            .accessibilityHint("Toca para pré-visualizar")
            .accessibilityAction(named: isSelected ? "Desmarcar" : "Selecionar", onToggle)
    }

    @ViewBuilder
    private var badges: some View {
        HStack(spacing: 4) {
            if item.kind == .video { Image(systemName: "video.fill") }
            if isImported { Image(systemName: "checkmark.icloud.fill") }
            if case .failed? = state {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Palette.warning)
            }
        }
        .font(.caption)
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.6), radius: 2)
    }

    @ViewBuilder
    private var stateOverlay: some View {
        if state == .downloading {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.black.opacity(0.45))
                ProgressView().tint(.white)
            }
        } else if state == .queued {
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.black.opacity(0.25))
        }
    }
}

struct ImportBar: View {
    @ObservedObject var model: CameraViewModel

    var body: some View {
        Group {
            if model.phase == .importing {
                Button {
                    model.tab = .transfers
                } label: {
                    Text("A transferir \(model.progressDone) de \(model.progressTotal) · ver")
                }
                .buttonStyle(GlassButtonStyle())
            } else {
                Button {
                    if model.selection.isEmpty { model.importNew() } else { model.startImport() }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "square.and.arrow.down")
                        Text(importTitle)
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled((model.selection.isEmpty && model.newItems.isEmpty) || model.phase != .ready)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, 10)
    }

    private var importTitle: String {
        let n = model.selection.count
        if n > 0 { return "Importar \(n) \(n == 1 ? "selecionada" : "selecionadas")" }
        let new = model.newItems.count
        return new == 0 ? "Sem fotos novas" : "Importar \(new) \(new == 1 ? "nova" : "novas")"
    }
}
