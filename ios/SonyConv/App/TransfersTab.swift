import SwiftUI

/// Página 2: progresso e lista de tudo o que foi enviado para a Galeria nesta sessão.
struct TransfersTab: View {
    @ObservedObject var model: CameraViewModel
    @Environment(\.cover) private var cover

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ScreenHeader(title: "Transferências", subtitle: subtitle)
                    .padding(.horizontal, 4)
                    .padding(.top, 8)

                if model.phase == .importing {
                    progressCard
                } else if let summary = model.lastSummary {
                    GlassCard {
                        SectionLabel(text: "Concluído")
                        Text(summary)
                            .font(.subheadline)
                            .foregroundStyle(Palette.text)
                        if model.failedCount > 0 {
                            Button("Tentar de novo as \(model.failedCount) com erro") { model.retryFailed() }
                                .buttonStyle(GlassButtonStyle())
                        }
                    }
                }

                if model.transferItems.isEmpty {
                    emptyState
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(model.transferItems.enumerated()), id: \.element.id) { index, item in
                            TransferRow(item: item, state: model.states[item.id])
                            if index < model.transferItems.count - 1 {
                                Rectangle().fill(Palette.stroke).frame(height: 1).padding(.leading, 76)
                            }
                        }
                    }
                    .padding(.vertical, 6)
                    .glass(RoundedRectangle(cornerRadius: 26, style: .continuous))

                    if model.phase != .importing {
                        Button("Limpar lista") { model.clearFinishedTransfers() }
                            .buttonStyle(GlassButtonStyle())
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
    }

    private var subtitle: String {
        if model.phase == .importing { return "A copiar os originais para a Galeria" }
        let saved = model.transferItems.filter { model.states[$0.id] == .saved }.count
        return saved == 0 ? "Nada transferido nesta sessão" : "\(saved) na Galeria nesta sessão"
    }

    private var progressCard: some View {
        GlassCard(padding: 18) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(model.progressDone) de \(model.progressTotal)")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(Palette.text)
                    .monospacedDigit()
                Spacer()
                Button("Cancelar") { model.cancelImport() }
                    .buttonStyle(GlassButtonStyle(compact: true))
            }
            ProgressBar(value: Double(model.progressDone), total: Double(model.progressTotal))
            if let name = model.currentTransferName {
                Text("A copiar \(name)…")
                    .font(.footnote)
                    .foregroundStyle(Palette.secondary)
            }
            Text("Mantém a app aberta e o iPhone perto da câmara.")
                .font(.caption)
                .foregroundStyle(Palette.tertiary)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "photo.stack")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(Palette.secondary)
                .frame(width: 88, height: 88)
                .glass(Circle())
            Text("Ainda nada por aqui")
                .font(.headline)
                .foregroundStyle(Palette.text)
            Text("Escolhe fotos na Câmara e carrega em Importar.")
                .font(.subheadline)
                .foregroundStyle(Palette.secondary)
                .multilineTextAlignment(.center)
            Button("Ir para a câmara") { model.tab = .camera }
                .buttonStyle(GlassButtonStyle(compact: true))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 56)
    }
}

struct TransferRow: View {
    @Environment(\.cover) private var cover
    let item: CameraMedia
    let state: CameraViewModel.ItemState?

    var body: some View {
        HStack(spacing: 12) {
            Thumbnail(item: item)
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(item.filename)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.text)
                Text(statusText)
                    .font(.caption)
                    .foregroundStyle(statusColor)
                    .lineLimit(2)
            }
            Spacer()
            statusIcon
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .accessibilityElement(children: .combine)
    }

    private var statusText: String {
        switch state {
        case .queued?: return "Na fila"
        case .downloading?: return "A transferir o original…"
        case .saved?: return "Guardada na Galeria"
        case .failed(let message)?: return message
        case nil: return "Cancelado"
        }
    }

    private var statusColor: Color {
        switch state {
        case .saved?: return Palette.success
        case .failed?: return Palette.danger
        case .downloading?: return cover.accent
        default: return Palette.secondary
        }
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch state {
        case .downloading?:
            ProgressView().tint(cover.accent)
        case .saved?:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.success).font(.title3)
        case .failed?:
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Palette.danger).font(.title3)
        case .queued?:
            Image(systemName: "clock").foregroundStyle(Palette.secondary)
        case nil:
            Image(systemName: "minus.circle").foregroundStyle(Palette.secondary)
        }
    }
}
