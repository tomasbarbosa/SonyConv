import SwiftUI

struct ContentView: View {
    @StateObject private var model = CameraViewModel()
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            Group {
                if model.media.isEmpty {
                    ConnectView(model: model)
                } else {
                    MediaGridView(model: model)
                }
            }
            .navigationTitle(model.cameraName ?? "SonyConv")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Definições")
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    if !model.media.isEmpty && model.phase != .importing {
                        Menu {
                            Button("Selecionar novas") { model.selectNew() }
                            Button("Selecionar todas") { model.selectAll() }
                            Button("Limpar seleção") { model.clearSelection() }
                            Divider()
                            Button("Atualizar lista") { Task { await model.connect() } }
                            Button("Desligar", role: .destructive) { model.disconnect() }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                        .accessibilityLabel("Opções")
                    }
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView(model: model)
            }
            .alert("Atenção", isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(model.errorMessage ?? "")
            }
        }
    }
}

// MARK: - Ecrã de ligação

struct ConnectView: View {
    @ObservedObject var model: CameraViewModel
    @State private var showPassword = false

    private var connecting: Bool { model.phase == .connecting }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Spacer()
                    Image(systemName: "camera.on.rectangle")
                        .font(.system(size: 60, weight: .light))
                        .foregroundStyle(Color.accentColor)
                    Spacer()
                }
                .padding(.top, 16)

                Text("Importar fotos da Sony A6000")
                    .font(.title2.bold())
                    .frame(maxWidth: .infinity, alignment: .center)

                VStack(alignment: .leading, spacing: 12) {
                    Text("Wi-Fi da câmara")
                        .font(.headline)
                    TextField("Nome da rede (ex.: DIRECT-AbCd:ILCE-6000)", text: $model.wifiSSID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textFieldStyle(.roundedBorder)
                        .disabled(connecting)
                    HStack {
                        Group {
                            if showPassword {
                                TextField("Palavra-passe", text: $model.wifiPassword)
                            } else {
                                SecureField("Palavra-passe", text: $model.wifiPassword)
                            }
                        }
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textFieldStyle(.roundedBorder)
                        .disabled(connecting)
                        Button {
                            showPassword.toggle()
                        } label: {
                            Image(systemName: showPassword ? "eye.slash" : "eye")
                        }
                        .accessibilityLabel(showPassword ? "Esconder palavra-passe" : "Mostrar palavra-passe")
                    }
                    Text("Só precisas de escrever isto uma vez. O nome e a palavra-passe aparecem no ecrã da câmara.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding()
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))

                VStack(alignment: .leading, spacing: 12) {
                    StepRow(number: 1, text: "Na câmara: MENU → Sem fios → \"Enviar p/ Smartphone\" → \"Selec. no Smartphone\".")
                    StepRow(number: 2, text: "Carrega em \"Ligar à câmara\". A app liga-se ao Wi-Fi e mostra as fotos. Se o iOS perguntar, carrega em \"Ligar\" e \"Permitir\".")
                }
                .padding()
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))

                if model.needsManualWiFi {
                    ManualWiFiCard(model: model)
                }

                Button {
                    model.startConnect()
                } label: {
                    HStack {
                        if connecting {
                            ProgressView()
                                .tint(.white)
                            Text("A ligar…")
                        } else {
                            Image(systemName: "wifi")
                            Text("Ligar à câmara")
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(connecting)

                if connecting {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(model.connectStatus ?? "A ligar…")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Cancelar", role: .cancel) { model.cancelConnect() }
                        }
                        if let hint = model.waitingHint {
                            Text(hint)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                Label("As fotos são copiadas em qualidade original, byte a byte: sem redimensionar, sem recomprimir, com todos os dados EXIF.", systemImage: "checkmark.seal")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding()
        }
        .scrollDismissesKeyboard(.interactively)
    }
}

/// Aparece quando o iOS não deixa a app ligar-se sozinha ao Wi-Fi.
struct ManualWiFiCard: View {
    @ObservedObject var model: CameraViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Liga-te à rede da câmara", systemImage: "wifi.exclamationmark")
                .font(.headline)
            Text("O iOS não deixou a app ligar-se sozinha (acontece com apps instaladas com uma conta Apple gratuita).")
                .font(.subheadline)
            Text("1. Carrega em \"Abrir Definições\" → Wi-Fi.\n2. Escolhe \(model.trimmedSSID.isEmpty ? "a rede DIRECT-…" : model.trimmedSSID).\n3. Cola a palavra-passe\(model.wifiPassword.isEmpty ? "" : " (já está copiada)").\n4. Volta à app: ela continua sozinha.")
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                model.openWiFiSettings()
            } label: {
                Label("Abrir Definições", systemImage: "gear")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            Button {
                model.diagnoseNow()
            } label: {
                Label("Já estou ligado — verificar agora", systemImage: "checkmark.circle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .padding()
        .background(Color.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 14))
    }
}

struct StepRow: View {
    let number: Int
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.subheadline.bold())
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color.accentColor))
            Text(text)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Grelha de fotos

struct MediaGridView: View {
    @ObservedObject var model: CameraViewModel
    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 2)]

    var body: some View {
        ScrollView {
            SelectionHeader(model: model)
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(model.media) { item in
                    MediaCell(item: item,
                              isSelected: model.selection.contains(item.id),
                              isImported: model.isImported(item),
                              state: model.states[item.id])
                        .contentShape(Rectangle())
                        .onTapGesture { model.toggle(item) }
                }
            }
            .padding(.bottom, 8)
        }
        .refreshable {
            await model.connect()
        }
        .safeAreaInset(edge: .bottom) {
            ImportBar(model: model)
        }
    }
}

struct SelectionHeader: View {
    @ObservedObject var model: CameraViewModel

    private var allSelected: Bool {
        !model.media.isEmpty && model.selection.count == model.media.count
    }

    private var toggleTitle: String { allSelected ? "Nenhuma" : "Todas" }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(model.selection.count) de \(model.media.count) selecionadas")
                    .font(.subheadline.bold())
                Text("Toca nas fotos para escolher quantas quiseres.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(toggleTitle) {
                if allSelected { model.clearSelection() } else { model.selectAll() }
            }
            .buttonStyle(.bordered)
            .disabled(model.phase == .importing)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }
}

struct MediaCell: View {
    let item: CameraMedia
    let isSelected: Bool
    let isImported: Bool
    let state: CameraViewModel.ItemState?

    var body: some View {
        Color(.secondarySystemBackground)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                thumbnail
            }
            .clipped()
            .overlay(alignment: .topTrailing) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, isSelected ? Color.accentColor : Color.black.opacity(0.25))
                    .padding(6)
            }
            .overlay(alignment: .bottomLeading) {
                HStack(spacing: 4) {
                    if item.kind == .video {
                        Image(systemName: "video.fill")
                    }
                    if isImported {
                        Image(systemName: "checkmark.icloud.fill")
                    }
                    if case .failed? = state {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.yellow)
                    }
                }
                .font(.caption)
                .foregroundStyle(.white)
                .shadow(radius: 2)
                .padding(6)
            }
            .overlay {
                if state == .downloading {
                    ZStack {
                        Color.black.opacity(0.45)
                        ProgressView()
                            .tint(.white)
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.filename)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var thumbnail: some View {
        if let url = item.thumbnailURL {
            AsyncImage(url: url) { phase in
                Group {
                    if let image = phase.image {
                        image
                            .resizable()
                            .scaledToFill()
                    } else if phase.error != nil {
                        placeholder
                    } else {
                        ProgressView()
                    }
                }
            }
        } else {
            placeholder
        }
    }

    private var placeholder: some View {
        VStack(spacing: 4) {
            Image(systemName: item.kind == .video ? "video" : "photo")
                .font(.title2)
            Text(item.filename)
                .font(.caption2)
                .lineLimit(1)
        }
        .foregroundStyle(.secondary)
        .padding(4)
    }
}

struct ImportBar: View {
    @ObservedObject var model: CameraViewModel

    var body: some View {
        VStack(spacing: 10) {
            if model.phase == .importing {
                ProgressView(value: Double(model.progressDone), total: Double(max(model.progressTotal, 1)))
                HStack {
                    Text("A importar \(model.progressDone) de \(model.progressTotal)…")
                        .font(.subheadline)
                    Spacer()
                    Button("Cancelar", role: .cancel) { model.cancelImport() }
                }
                Text("Mantém a app aberta e o iPhone perto da câmara.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                if let summary = model.lastSummary {
                    Text(summary)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                Button {
                    model.startImport()
                } label: {
                    Label(importTitle, systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(model.selection.isEmpty || model.phase != .ready)
            }
        }
        .padding()
        .background(.ultraThinMaterial)
    }

    private var importTitle: String {
        let n = model.selection.count
        return n == 0 ? "Seleciona fotos para importar" : "Importar \(n) para a Galeria"
    }
}

// MARK: - Definições

struct SettingsView: View {
    @ObservedObject var model: CameraViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var confirmReset = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nome da rede (DIRECT-…)", text: $model.wifiSSID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Palavra-passe", text: $model.wifiPassword)
                } header: {
                    Text("Wi-Fi da câmara")
                } footer: {
                    Text("A palavra-passe fica guardada no Keychain do iPhone.")
                }

                Section {
                    TextField("Endereço", text: $model.address)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.footnote.monospaced())
                    Button("Repor endereço da A6000") {
                        model.address = CameraClient.defaultDescriptionURL
                    }
                } header: {
                    Text("Câmara")
                } footer: {
                    Text("Endereço do servidor de fotos da câmara no modo \"Enviar p/ Smartphone\". O valor padrão funciona com a A6000 e com a maioria das câmaras Sony.")
                }

                Section {
                    Toggle("Selecionar automaticamente as novas", isOn: $model.autoSelectNew)
                    HStack {
                        Text("Ficheiros já importados")
                        Spacer()
                        Text("\(model.importedCount)")
                            .foregroundStyle(.secondary)
                    }
                    Button("Esquecer histórico de importação", role: .destructive) {
                        confirmReset = true
                    }
                } header: {
                    Text("Importação")
                } footer: {
                    Text("O histórico serve apenas para marcar as fotos que já passaste para o iPhone e evitar duplicados.")
                }

                Section {
                    Label("Ficheiro original, byte a byte", systemImage: "checkmark.seal")
                    Label("Sem redimensionar nem recomprimir", systemImage: "arrow.up.left.and.arrow.down.right")
                    Label("EXIF, data e nome de ficheiro preservados", systemImage: "info.circle")
                } header: {
                    Text("Qualidade")
                } footer: {
                    Text("Por Wi-Fi a A6000 só disponibiliza JPEG e vídeos MP4. Ficheiros RAW (ARW) e AVCHD/XAVC S não são enviados pela câmara por Wi-Fi.")
                }
            }
            .navigationTitle("Definições")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") { dismiss() }
                }
            }
            .confirmationDialog("Esquecer o histórico?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Esquecer", role: .destructive) { model.resetHistory() }
            } message: {
                Text("As fotos não são apagadas. Apenas deixam de aparecer como já importadas.")
            }
        }
    }
}
