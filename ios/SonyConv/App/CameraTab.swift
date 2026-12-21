import SwiftUI

/// Página 1: ligação à câmara; depois de ligar, as fotos (todas por selecionar).
struct CameraTab: View {
    @ObservedObject var model: CameraViewModel

    var body: some View {
        ZStack {
            ScreenBackground()
            if model.media.isEmpty {
                ConnectScreen(model: model)
            } else {
                PhotosScreen(model: model)
            }
        }
    }
}

// MARK: - Ligação

struct ConnectScreen: View {
    @ObservedObject var model: CameraViewModel
    @Environment(\.theme) private var theme
    @State private var showPassword = false

    private var connecting: Bool { model.phase == .connecting }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ScreenHeader(title: "Câmara", subtitle: "Sony A6000 · Enviar p/ Smartphone")
                    .padding(.top, 8)

                hero

                ThemedCard {
                    SectionLabel(text: "Wi-Fi da câmara")
                    ThemedField(title: "Nome da rede (DIRECT-…:ILCE-6000)", text: $model.wifiSSID)
                        .disabled(connecting)
                    HStack(spacing: 8) {
                        ThemedField(title: "Palavra-passe", text: $model.wifiPassword, secure: true, revealed: showPassword)
                            .disabled(connecting)
                        Button {
                            showPassword.toggle()
                        } label: {
                            Image(systemName: showPassword ? "eye.slash" : "eye")
                                .frame(width: 46, height: 46)
                        }
                        .foregroundStyle(theme.secondaryText)
                        .accessibilityLabel(showPassword ? "Esconder palavra-passe" : "Mostrar palavra-passe")
                    }
                    Text("Aparecem no ecrã da câmara. Só precisas de os escrever uma vez.")
                        .font(theme.font(.caption))
                        .foregroundStyle(theme.secondaryText)
                }

                if model.needsManualWiFi {
                    ManualWiFiCard(model: model)
                }

                Button {
                    model.startConnect()
                } label: {
                    HStack(spacing: 10) {
                        if connecting {
                            ProgressView().tint(theme.onAccent)
                        } else if theme.design != .ascii {
                            Image(systemName: "wifi")
                        }
                        Text(theme.buttonTitle(connecting ? "A ligar…" : "Ligar à câmara"))
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(connecting)

                if connecting {
                    StatusPanel(model: model)
                }

                ThemedCard {
                    SectionLabel(text: "Antes de ligar")
                    StepLine(number: 1, text: "Na câmara: MENU → Sem fios → Enviar p/ Smartphone → Selec. no Smartphone.")
                    StepLine(number: 2, text: "Carrega em Ligar à câmara. Se o iOS pedir acesso à rede local, escolhe Permitir.")
                }

                Button {
                    model.startDemo()
                } label: {
                    Text(theme.buttonTitle("Ver demonstração sem câmara"))
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(connecting)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    @ViewBuilder
    private var hero: some View {
        switch theme.design {
        case .estudio:
            HStack(spacing: 14) {
                Image(systemName: "camera.on.rectangle.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(theme.onAccent)
                    .frame(width: 60, height: 60)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.accent))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Originais, sem perdas")
                        .font(theme.font(.headline))
                        .foregroundStyle(theme.text)
                    Text("JPEG em resolução total, com EXIF, diretamente para a Galeria.")
                        .font(theme.font(.subheadline))
                        .foregroundStyle(theme.secondaryText)
                }
            }
        case .pelicula:
            VStack(alignment: .leading, spacing: 6) {
                Text("Revelar sem perder um grão.")
                    .font(.system(.title2, design: .serif).italic())
                    .foregroundStyle(theme.text)
                Text("Cada foto chega ao iPhone tal como saiu do sensor: resolução total, EXIF e nome original.")
                    .font(theme.font(.subheadline))
                    .foregroundStyle(theme.secondaryText)
            }
        case .ascii:
            VStack(alignment: .leading, spacing: 2) {
                Text("$ sonyconv --original --no-resize")
                    .foregroundStyle(theme.accent)
                Text("  modo: cópia byte a byte")
                Text("  destino: galeria do iphone")
                Text("  estado: \(connecting ? "a ligar…" : "à espera")")
                    .foregroundStyle(connecting ? theme.warning : theme.success)
            }
            .font(theme.font(.footnote))
            .foregroundStyle(theme.secondaryText)
        }
    }
}

struct StepLine: View {
    @Environment(\.theme) private var theme
    let number: Int
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Group {
                switch theme.design {
                case .estudio:
                    Text("\(number)")
                        .font(theme.font(.footnote, weight: .bold))
                        .foregroundStyle(theme.onAccent)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(theme.accent))
                case .pelicula:
                    Text(String(format: "%02d", number))
                        .font(.system(.footnote, design: .serif).weight(.semibold))
                        .foregroundStyle(theme.accent)
                        .frame(width: 24, alignment: .leading)
                case .ascii:
                    Text("\(number).")
                        .font(theme.font(.footnote, weight: .bold))
                        .foregroundStyle(theme.accent)
                        .frame(width: 24, alignment: .leading)
                }
            }
            Text(text)
                .font(theme.font(.subheadline))
                .foregroundStyle(theme.text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct StatusPanel: View {
    @ObservedObject var model: CameraViewModel
    @Environment(\.theme) private var theme

    var body: some View {
        ThemedCard {
            HStack(alignment: .firstTextBaseline) {
                Text(model.connectStatus ?? "A ligar…")
                    .font(theme.font(.subheadline, weight: .medium))
                    .foregroundStyle(theme.text)
                Spacer()
                Button(theme.buttonTitle("Cancelar")) { model.cancelConnect() }
                    .font(theme.font(.subheadline, weight: .semibold))
                    .foregroundStyle(theme.accent)
            }
            if let hint = model.waitingHint {
                Text(hint)
                    .font(theme.font(.caption))
                    .foregroundStyle(theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Aparece quando o iOS não deixa a app ligar-se sozinha ao Wi-Fi.
struct ManualWiFiCard: View {
    @ObservedObject var model: CameraViewModel
    @Environment(\.theme) private var theme

    var body: some View {
        ThemedCard(tint: theme.warning.opacity(theme.design == .estudio ? 0.15 : 0.08)) {
            SectionLabel(text: "Liga-te à rede da câmara")
            Text("O iOS não deixou a app ligar-se sozinha (acontece com apps instaladas com uma conta Apple gratuita).")
                .font(theme.font(.subheadline))
                .foregroundStyle(theme.text)
            Text("1. Abre as Definições → Wi-Fi.\n2. Escolhe \(model.trimmedSSID.isEmpty ? "a rede DIRECT-…" : model.trimmedSSID).\n3. Cola a palavra-passe\(model.wifiPassword.isEmpty ? "" : " (já está copiada)").\n4. Volta à app: ela continua sozinha.")
                .font(theme.font(.subheadline))
                .foregroundStyle(theme.text)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button(theme.buttonTitle("Abrir Definições")) { model.openWiFiSettings() }
                    .buttonStyle(SecondaryButtonStyle())
                Button(theme.buttonTitle("Já estou ligado")) { model.diagnoseNow() }
                    .buttonStyle(SecondaryButtonStyle())
            }
        }
    }
}

// MARK: - Fotos

struct PhotosScreen: View {
    @ObservedObject var model: CameraViewModel
    @Environment(\.theme) private var theme

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: theme.gridMinimum), spacing: theme.gridSpacing)]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    ScreenHeader(title: "Fotos", subtitle: model.cameraName ?? "Câmara")
                    Menu {
                        Button("Selecionar as que ainda não importei") { model.selectNew() }
                        Button("Atualizar lista") { Task { await model.connect() } }
                        Button("Desligar da câmara", role: .destructive) { model.disconnect() }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.title2)
                            .foregroundStyle(theme.accent)
                            .frame(width: 44, height: 44)
                    }
                    .disabled(model.phase == .importing)
                    .accessibilityLabel("Opções")
                }
                .padding(.top, 8)

                SelectionBar(model: model)

                LazyVGrid(columns: columns, spacing: theme.gridSpacing) {
                    ForEach(Array(model.media.enumerated()), id: \.element.id) { index, item in
                        MediaCell(item: item,
                                  index: index,
                                  isSelected: model.selection.contains(item.id),
                                  isImported: model.isImported(item),
                                  state: model.states[item.id])
                            .contentShape(Rectangle())
                            .onTapGesture { model.toggle(item) }
                    }
                }
            }
            .padding(.horizontal, theme.design == .estudio ? 12 : 16)
            .padding(.bottom, 16)
        }
        .refreshable { await model.connect() }
        .safeAreaInset(edge: .bottom) {
            ImportBar(model: model)
        }
    }
}

struct SelectionBar: View {
    @ObservedObject var model: CameraViewModel
    @Environment(\.theme) private var theme

    private var allSelected: Bool { !model.media.isEmpty && model.selection.count == model.media.count }
    private var toggleTitle: String { allSelected ? "Nenhuma" : "Todas" }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(countText)
                    .font(theme.font(.subheadline, weight: .semibold))
                    .foregroundStyle(theme.text)
                Text("Toca nas fotos para escolher quantas quiseres.")
                    .font(theme.font(.caption))
                    .foregroundStyle(theme.secondaryText)
            }
            Spacer()
            Button(theme.buttonTitle(toggleTitle)) {
                if allSelected { model.clearSelection() } else { model.selectAll() }
            }
            .buttonStyle(SecondaryButtonStyle())
            .frame(width: theme.design == .ascii ? 130 : 104)
            .disabled(model.phase == .importing)
        }
    }

    private var countText: String {
        switch theme.design {
        case .ascii: return "\(model.selection.count)/\(model.media.count) selecionadas"
        default: return "\(model.selection.count) de \(model.media.count) selecionadas"
        }
    }
}

struct MediaCell: View {
    @Environment(\.theme) private var theme
    let item: CameraMedia
    let index: Int
    let isSelected: Bool
    let isImported: Bool
    let state: CameraViewModel.ItemState?

    var body: some View {
        switch theme.design {
        case .estudio: estudio
        case .pelicula: pelicula
        case .ascii: ascii
        }
    }

    // Estúdio: grelha limpa, cantos suaves, círculo de seleção.
    private var estudio: some View {
        thumbnailSquare
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(theme.accent, lineWidth: isSelected ? 3 : 0)
            )
            .overlay(alignment: .topTrailing) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, isSelected ? theme.accent : Color.black.opacity(0.25))
                    .shadow(color: .black.opacity(0.3), radius: 2)
                    .padding(6)
            }
            .overlay(alignment: .bottomLeading) { badges.padding(6) }
            .overlay { downloadingOverlay }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.filename)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // Película: folha de contacto, moldura de papel e número de fotograma.
    private var pelicula: some View {
        VStack(spacing: 5) {
            thumbnailSquare
                .padding(4)
                .background(Color(hex: 0xEFE6D8))
                .overlay(
                    Rectangle().strokeBorder(theme.accent, lineWidth: isSelected ? 3 : 0)
                )
                .overlay(alignment: .topTrailing) {
                    if isSelected {
                        Circle()
                            .fill(theme.accent)
                            .frame(width: 14, height: 14)
                            .overlay(Circle().strokeBorder(Color(hex: 0xEFE6D8), lineWidth: 2))
                            .padding(9)
                    }
                }
                .overlay(alignment: .bottomLeading) { badges.padding(9) }
                .overlay { downloadingOverlay.padding(4) }
                .rotationEffect(.degrees(isSelected ? 0 : (index % 3 == 0 ? -0.6 : (index % 3 == 1 ? 0.5 : 0))))
            HStack(spacing: 4) {
                Text("\(index + 1)A")
                    .foregroundStyle(theme.accent)
                Text(item.filename)
                    .foregroundStyle(theme.secondaryText)
                    .lineLimit(1)
            }
            .font(.system(size: 9, weight: .medium, design: .monospaced))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.filename)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // ASCII: sem cantos, contorno fino, marcador [x].
    private var ascii: some View {
        thumbnailSquare
            .overlay(
                Rectangle().strokeBorder(isSelected ? theme.accent : theme.separator, lineWidth: isSelected ? 2 : 1)
            )
            .overlay(alignment: .topLeading) {
                Text(isSelected ? "[x]" : "[ ]")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(isSelected ? theme.onAccent : theme.text)
                    .padding(.horizontal, 3)
                    .background(isSelected ? theme.accent : Color.black.opacity(0.6))
                    .padding(4)
            }
            .overlay(alignment: .bottom) {
                HStack(spacing: 4) {
                    Text(item.filename.lowercased())
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if item.kind == .video { Text("mp4") .foregroundStyle(theme.warning) }
                    if isImported { Text("ok").foregroundStyle(theme.success) }
                    if case .failed? = state { Text("err").foregroundStyle(Color(hex: 0xFF5A5A)) }
                }
                .font(.system(size: 9, weight: .medium, design: .monospaced))
                .foregroundStyle(theme.text)
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
                .background(Color.black.opacity(0.7))
            }
            .overlay { downloadingOverlay }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.filename)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var thumbnailSquare: some View {
        Color(theme.design == .estudio ? UIColor.tertiarySystemFill : UIColor(white: 0.12, alpha: 1))
            .aspectRatio(1, contentMode: .fit)
            .overlay { thumbnail }
            .clipped()
    }

    @ViewBuilder
    private var thumbnail: some View {
        if let url = item.thumbnailURL {
            AsyncImage(url: url) { phase in
                Group {
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else if phase.error != nil {
                        placeholder
                    } else {
                        ProgressView().tint(theme.secondaryText)
                    }
                }
            }
        } else {
            placeholder
        }
    }

    private var placeholder: some View {
        Image(systemName: item.kind == .video ? "video" : "photo")
            .font(.title2)
            .foregroundStyle(theme.secondaryText)
    }

    @ViewBuilder
    private var badges: some View {
        if theme.design != .ascii {
            HStack(spacing: 4) {
                if item.kind == .video { Image(systemName: "video.fill") }
                if isImported { Image(systemName: "checkmark.icloud.fill") }
                if case .failed? = state {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
                }
            }
            .font(.caption)
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.6), radius: 2)
        }
    }

    @ViewBuilder
    private var downloadingOverlay: some View {
        if state == .downloading {
            ZStack {
                Color.black.opacity(0.45)
                ProgressView().tint(.white)
            }
        } else if state == .queued {
            Color.black.opacity(0.25)
        }
    }
}

struct ImportBar: View {
    @ObservedObject var model: CameraViewModel
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 8) {
            if model.phase == .importing {
                Button {
                    model.tab = .transfers
                } label: {
                    Text(theme.buttonTitle("A transferir \(model.progressDone) de \(model.progressTotal) — ver"))
                }
                .buttonStyle(SecondaryButtonStyle())
            } else {
                Button {
                    model.startImport()
                } label: {
                    HStack(spacing: 8) {
                        if theme.design != .ascii { Image(systemName: "square.and.arrow.down") }
                        Text(theme.buttonTitle(importTitle))
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(model.selection.isEmpty || model.phase != .ready)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(barBackground)
    }

    @ViewBuilder
    private var barBackground: some View {
        if theme.design == .estudio {
            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea(edges: .bottom)
        } else {
            theme.background.opacity(0.94)
                .overlay(alignment: .top) { Rectangle().fill(theme.separator).frame(height: 1) }
                .ignoresSafeArea(edges: .bottom)
        }
    }

    private var importTitle: String {
        let n = model.selection.count
        return n == 0 ? "Seleciona fotos" : "Importar \(n) para a Galeria"
    }
}
