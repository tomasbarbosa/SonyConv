import SwiftUI

/// Página 3: como ligar, endereço da câmara, importação e informação.
struct SettingsTab: View {
    @ObservedObject var model: CameraViewModel
    @State private var confirmReset = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ScreenHeader(title: "Definições")
                    .padding(.horizontal, 4)
                    .padding(.top, 8)

                GlassCard {
                    SectionLabel(text: "Como ligar")
                    Step(number: 1, text: "Na câmara: MENU → Sem fios → Enviar p/ Smartphone → Selec. no Smartphone.")
                    Step(number: 2, text: "No iPhone: Definições → Wi-Fi → rede DIRECT-…:ILCE-6000 (a palavra-passe aparece na câmara).")
                    Step(number: 3, text: "Volta à app e carrega em Ligar à câmara. Se o iOS pedir acesso à rede local, escolhe Permitir.")
                    Text("Para usar o iPhone como disparador, no passo 1 escolhe antes MENU → Aplicação → Lista de aplicações → Smart Remote. A app reconhece o modo sozinha.")
                        .font(.caption)
                        .foregroundStyle(Palette.secondary)
                    Button("Abrir Wi-Fi") { model.openWiFiSettings() }
                        .buttonStyle(GlassButtonStyle())
                }

                GlassCard {
                    SectionLabel(text: "Endereço da câmara")
                    GlassField(title: "Endereço", text: $model.address)
                        .keyboardType(.URL)
                    Button("Repor endereço da A6000") {
                        model.address = CameraClient.defaultDescriptionURL
                    }
                    .buttonStyle(GlassButtonStyle())
                    Text("Normalmente não precisas de mexer: a app encontra a câmara sozinha.")
                        .font(.caption)
                        .foregroundStyle(Palette.tertiary)
                }

                GlassCard {
                    SectionLabel(text: "Importação")
                    InfoRow(label: "Ficheiros já importados", value: "\(model.importedCount)")
                    InfoRow(label: "Álbum na Galeria", value: PhotoLibrarySaver.albumName)
                    Button("Esquecer histórico") { confirmReset = true }
                        .buttonStyle(GlassButtonStyle(destructive: true))
                    Text("O histórico marca as fotos que já passaste para o iPhone. Se o esqueceres, \"Importar novas\" volta a trazer tudo.")
                        .font(.caption)
                        .foregroundStyle(Palette.tertiary)
                }

                GlassCard {
                    SectionLabel(text: "Qualidade")
                    InfoRow(label: "Ficheiro", value: "original, byte a byte")
                    InfoRow(label: "Resolução", value: "total (6000×4000)")
                    InfoRow(label: "EXIF e nome", value: "preservados")
                    Text("Por Wi-Fi a A6000 só envia JPEG e vídeos MP4 (não envia RAW/ARW nem AVCHD/XAVC S).")
                        .font(.caption)
                        .foregroundStyle(Palette.tertiary)
                }

                GlassCard {
                    SectionLabel(text: "Demonstração")
                    Text("Experimenta a app com fotos de exemplo, sem a câmara.")
                        .font(.subheadline)
                        .foregroundStyle(Palette.secondary)
                    Button("Ver demonstração") { model.startDemo() }
                        .buttonStyle(GlassButtonStyle())
                        .disabled(model.phase == .importing || model.phase == .connecting)
                }

                Text(versionText)
                    .font(.caption)
                    .foregroundStyle(Palette.tertiary)
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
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

private struct Step: View {
    @Environment(\.cover) private var cover
    let number: Int
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.footnote.weight(.bold))
                .foregroundStyle(cover.onAccent)
                .frame(width: 24, height: 24)
                .background(Circle().fill(cover.accent))
            Text(text)
                .font(.subheadline)
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
