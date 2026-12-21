import SwiftUI

/// Página 3: design, Wi-Fi da câmara, importação e informação.
struct SettingsTab: View {
    @ObservedObject var model: CameraViewModel
    @Environment(\.theme) private var theme
    @State private var confirmReset = false

    var body: some View {
        ZStack {
            ScreenBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ScreenHeader(title: "Definições")
                        .padding(.top, 8)

                    ThemedCard {
                        SectionLabel(text: "Design")
                        ForEach(AppDesign.allCases) { design in
                            DesignOption(design: design, isSelected: model.design == design) {
                                withAnimation(.easeInOut(duration: 0.25)) { model.design = design }
                            }
                        }
                        Toggle(isOn: $model.showLockOnLaunch) {
                            Text("Ecrã AlbumBG ao abrir")
                                .font(theme.font(.subheadline))
                                .foregroundStyle(theme.text)
                        }
                        .tint(theme.accent)
                    }

                    ThemedCard {
                        SectionLabel(text: "Wi-Fi da câmara")
                        ThemedField(title: "Nome da rede (DIRECT-…)", text: $model.wifiSSID)
                        ThemedField(title: "Palavra-passe", text: $model.wifiPassword, secure: true)
                        Text("A palavra-passe fica guardada no Keychain do iPhone.")
                            .font(theme.font(.caption))
                            .foregroundStyle(theme.secondaryText)
                    }

                    ThemedCard {
                        SectionLabel(text: "Endereço da câmara")
                        ThemedField(title: "Endereço", text: $model.address)
                            .keyboardType(.URL)
                        Button(theme.buttonTitle("Repor endereço da A6000")) {
                            model.address = CameraClient.defaultDescriptionURL
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        Text("Normalmente não precisas de mexer: a app encontra a câmara sozinha.")
                            .font(theme.font(.caption))
                            .foregroundStyle(theme.secondaryText)
                    }

                    ThemedCard {
                        SectionLabel(text: "Importação")
                        InfoRow(label: "Ficheiros já importados", value: "\(model.importedCount)")
                        Button(theme.buttonTitle("Esquecer histórico")) { confirmReset = true }
                            .buttonStyle(SecondaryButtonStyle(destructive: true))
                        Text("O histórico só serve para marcar as fotos que já passaste para o iPhone.")
                            .font(theme.font(.caption))
                            .foregroundStyle(theme.secondaryText)
                    }

                    ThemedCard {
                        SectionLabel(text: "Qualidade")
                        InfoRow(label: "Ficheiro", value: "original, byte a byte")
                        InfoRow(label: "Resolução", value: "total (6000×4000)")
                        InfoRow(label: "EXIF e nome", value: "preservados")
                        Text("Por Wi-Fi a A6000 só envia JPEG e vídeos MP4 (não envia RAW/ARW nem AVCHD/XAVC S).")
                            .font(theme.font(.caption))
                            .foregroundStyle(theme.secondaryText)
                    }

                    Text(versionText)
                        .font(theme.font(.caption))
                        .foregroundStyle(theme.secondaryText)
                        .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .confirmationDialog("Esquecer o histórico?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Esquecer", role: .destructive) { model.resetHistory() }
        } message: {
            Text("As fotos não são apagadas. Apenas deixam de aparecer como já importadas.")
        }
    }

    private var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "SonyConv \(version) (\(build))"
    }
}

struct InfoRow: View {
    @Environment(\.theme) private var theme
    let label: String
    let value: String

    var body: some View {
        HStack {
            Text(label).foregroundStyle(theme.text)
            Spacer()
            Text(value).foregroundStyle(theme.secondaryText)
        }
        .font(theme.font(.subheadline))
    }
}

/// Um dos três designs, com uma pequena amostra das cores e da letra.
struct DesignOption: View {
    @Environment(\.theme) private var current
    let design: AppDesign
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        let t = design.theme
        Button(action: action) {
            HStack(spacing: 12) {
                swatch(t)
                VStack(alignment: .leading, spacing: 2) {
                    Text(design.name)
                        .font(t.titleFont(.headline))
                        .foregroundStyle(current.text)
                    Text(design.summary)
                        .font(current.font(.caption))
                        .foregroundStyle(current.secondaryText)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? current.accent : current.secondaryText)
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: max(current.radius, 4), style: .continuous)
                    .strokeBorder(isSelected ? current.accent : current.separator.opacity(0.6), lineWidth: isSelected ? 2 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func swatch(_ t: Theme) -> some View {
        ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: max(t.radius, 2), style: .continuous)
                .fill(design == .estudio ? Color(hex: 0xF2F2F7) : t.background)
            Text("Aa")
                .font(.system(size: 18, weight: .bold, design: t.titleDesign))
                .foregroundStyle(design == .estudio ? Color.black : t.text)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Rectangle()
                .fill(t.accent)
                .frame(width: 18, height: 6)
                .padding(5)
        }
        .frame(width: 54, height: 54)
        .overlay(
            RoundedRectangle(cornerRadius: max(t.radius, 2), style: .continuous)
                .strokeBorder(current.separator, lineWidth: 1)
        )
    }
}
