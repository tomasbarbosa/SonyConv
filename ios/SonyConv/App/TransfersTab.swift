import SwiftUI

/// Página 2: progresso e lista de tudo o que foi enviado para a Galeria nesta sessão.
struct TransfersTab: View {
    @ObservedObject var model: CameraViewModel
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack {
            ScreenBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ScreenHeader(title: "Transferências", subtitle: subtitle)
                        .padding(.top, 8)

                    if model.phase == .importing {
                        progressCard
                    } else if let summary = model.lastSummary {
                        ThemedCard {
                            SectionLabel(text: "Concluído")
                            Text(summary)
                                .font(theme.font(.subheadline))
                                .foregroundStyle(theme.text)
                            if model.failedCount > 0 {
                                Button(theme.buttonTitle("Tentar de novo as \(model.failedCount) com erro")) {
                                    model.retryFailed()
                                }
                                .buttonStyle(SecondaryButtonStyle())
                            }
                        }
                    }

                    if model.transferItems.isEmpty {
                        emptyState
                    } else {
                        VStack(spacing: theme.design == .estudio ? 0 : 8) {
                            ForEach(Array(model.transferItems.enumerated()), id: \.element.id) { index, item in
                                TransferRow(item: item, state: model.states[item.id])
                                if theme.design == .estudio && index < model.transferItems.count - 1 {
                                    Divider().padding(.leading, 72)
                                }
                            }
                        }
                        .padding(theme.design == .estudio ? 8 : 0)
                        .background(
                            RoundedRectangle(cornerRadius: theme.radius, style: .continuous)
                                .fill(theme.design == .estudio ? theme.surface : Color.clear)
                        )

                        if model.phase != .importing {
                            Button(theme.buttonTitle("Limpar lista")) { model.clearFinishedTransfers() }
                                .buttonStyle(SecondaryButtonStyle())
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
            }
        }
    }

    private var subtitle: String {
        if model.phase == .importing { return "A copiar os originais para a Galeria" }
        let saved = model.transferItems.filter { model.states[$0.id] == .saved }.count
        return saved == 0 ? "Nada transferido nesta sessão" : "\(saved) na Galeria nesta sessão"
    }

    private var progressCard: some View {
        ThemedCard {
            HStack(alignment: .firstTextBaseline) {
                Text(theme.design == .ascii
                     ? "\(model.progressDone)/\(model.progressTotal) ficheiros"
                     : "\(model.progressDone) de \(model.progressTotal)")
                    .font(theme.design == .pelicula ? .system(.title, design: .serif).weight(.semibold) : theme.font(.title2, weight: .bold))
                    .foregroundStyle(theme.text)
                    .monospacedDigit()
                Spacer()
                Button(theme.buttonTitle("Cancelar")) { model.cancelImport() }
                    .font(theme.font(.subheadline, weight: .semibold))
                    .foregroundStyle(theme.accent)
            }
            ProgressBar(value: Double(model.progressDone), total: Double(max(model.progressTotal, 1)))
            if let name = model.currentTransferName {
                Text(theme.design == .ascii ? "> \(name.lowercased())" : "A copiar \(name)…")
                    .font(theme.font(.footnote))
                    .foregroundStyle(theme.secondaryText)
            }
            Text("Mantém a app aberta e o iPhone perto da câmara.")
                .font(theme.font(.caption))
                .foregroundStyle(theme.secondaryText)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            if theme.design == .ascii {
                Text("[ vazio ]")
                    .font(theme.font(.title3, weight: .bold))
                    .foregroundStyle(theme.secondaryText)
            } else {
                Image(systemName: "photo.stack")
                    .font(.system(size: 44, weight: .light))
                    .foregroundStyle(theme.secondaryText)
            }
            Text("Escolhe fotos no separador Câmara e carrega em Importar. O progresso aparece aqui.")
                .font(theme.font(.subheadline))
                .foregroundStyle(theme.secondaryText)
                .multilineTextAlignment(.center)
            Button(theme.buttonTitle("Ir para a câmara")) { model.tab = .camera }
                .buttonStyle(SecondaryButtonStyle())
                .frame(maxWidth: 240)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }
}

/// Barra de progresso com o aspeto de cada design (no ASCII: ██████░░░░).
struct ProgressBar: View {
    @Environment(\.theme) private var theme
    let value: Double
    let total: Double

    var body: some View {
        let fraction = min(1, max(0, value / total))
        if theme.design == .ascii {
            let cells = 24
            let filled = Int((fraction * Double(cells)).rounded())
            Text(String(repeating: "█", count: filled) + String(repeating: "░", count: cells - filled) + String(format: " %3d%%", Int(fraction * 100)))
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(theme.accent)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        } else {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(theme.separator.opacity(theme.design == .estudio ? 0.5 : 1))
                    Capsule().fill(theme.accent).frame(width: max(6, geo.size.width * fraction))
                }
            }
            .frame(height: theme.design == .pelicula ? 4 : 8)
            .animation(.easeOut(duration: 0.3), value: fraction)
        }
    }
}

struct TransferRow: View {
    @Environment(\.theme) private var theme
    let item: CameraMedia
    let state: CameraViewModel.ItemState?

    var body: some View {
        HStack(spacing: 12) {
            Color(UIColor(white: 0.15, alpha: 1))
                .frame(width: 52, height: 52)
                .overlay {
                    if let url = item.thumbnailURL {
                        AsyncImage(url: url) { phase in
                            Group {
                                if let image = phase.image { image.resizable().scaledToFill() } else { Color.clear }
                            }
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: theme.design == .estudio ? 8 : theme.radius, style: .continuous))
                .padding(theme.design == .pelicula ? 3 : 0)
                .background(theme.design == .pelicula ? Color(hex: 0xEFE6D8) : Color.clear)

            VStack(alignment: .leading, spacing: 3) {
                Text(theme.design == .ascii ? item.filename.lowercased() : item.filename)
                    .font(theme.font(.subheadline, weight: .semibold))
                    .foregroundStyle(theme.text)
                Text(statusText)
                    .font(theme.font(.caption))
                    .foregroundStyle(statusColor)
                    .lineLimit(2)
            }
            Spacer()
            statusIcon
        }
        .padding(.vertical, 8)
        .padding(.horizontal, theme.design == .estudio ? 4 : 12)
        .background(
            RoundedRectangle(cornerRadius: theme.radius, style: .continuous)
                .fill(theme.design == .estudio ? Color.clear : theme.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: theme.radius, style: .continuous)
                .strokeBorder(theme.design == .estudio ? Color.clear : theme.separator, lineWidth: 1)
        )
    }

    private var statusText: String {
        switch state {
        case .queued?: return theme.design == .ascii ? "na fila" : "Na fila"
        case .downloading?: return theme.design == .ascii ? "a transferir…" : "A transferir o original…"
        case .saved?: return theme.design == .ascii ? "ok · na galeria" : "Guardada na Galeria"
        case .failed(let message)?: return message
        case nil: return theme.design == .ascii ? "cancelado" : "Cancelado"
        }
    }

    private var statusColor: Color {
        switch state {
        case .saved?: return theme.success
        case .failed?: return Color(hex: 0xE5484D)
        case .downloading?: return theme.accent
        default: return theme.secondaryText
        }
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch state {
        case .downloading?:
            ProgressView().tint(theme.accent)
        case .saved?:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(theme.success).font(.title3)
        case .failed?:
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color(hex: 0xE5484D)).font(.title3)
        case .queued?:
            Image(systemName: "clock").foregroundStyle(theme.secondaryText)
        case nil:
            Image(systemName: "minus.circle").foregroundStyle(theme.secondaryText)
        }
    }
}
