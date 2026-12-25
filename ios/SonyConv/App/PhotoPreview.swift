import ImageIO
import SwiftUI
import UIKit

/// Pré-visualização em ecrã inteiro: desliza para ver as outras fotos, toca em Selecionar.
struct PhotoPreview: View {
    @ObservedObject var model: CameraViewModel
    @Environment(\.cover) private var cover
    @Environment(\.dismiss) private var dismiss
    @StateObject private var infoLoader = PhotoInfoLoader()

    private var currentID: Binding<String> {
        Binding(get: { model.previewID ?? model.media.first?.id ?? "" },
                set: { model.previewID = $0 })
    }

    private var current: CameraMedia? {
        model.media.first { $0.id == model.previewID }
    }

    private var position: Int {
        (model.media.firstIndex { $0.id == model.previewID } ?? 0) + 1
    }

    var body: some View {
        ZStack {
            CoverBackdrop()

            TabView(selection: currentID) {
                ForEach(model.media) { item in
                    PreviewPage(item: item)
                        .tag(item.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea(edges: .horizontal)

            VStack(spacing: 0) {
                topBar
                Spacer()
                if let current { infoCard(current) }
            }
        }
        .task(id: model.previewID) { await infoLoader.load(current, demo: model.isDemo) }
    }

    private var topBar: some View {
        HStack {
            Button { dismiss() } label: { GlassIcon(systemName: "xmark") }
                .buttonStyle(.plain)
                .accessibilityLabel("Fechar")
            Spacer()
            Text("\(position) de \(model.media.count)")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Palette.text)
                .monospacedDigit()
            Spacer()
            Color.clear.frame(width: 44, height: 44)
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
    }

    private func infoCard(_ item: CameraMedia) -> some View {
        let selected = model.selection.contains(item.id)
        return GlassCard(padding: 18) {
            HStack(alignment: .firstTextBaseline) {
                Text(item.filename)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Palette.text)
                Spacer()
                if model.isImported(item) {
                    Label("Já importada", systemImage: "checkmark.icloud.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Palette.success)
                }
            }
            Text(details(item))
                .font(.footnote)
                .foregroundStyle(Palette.secondary)
            if item.kind == .photo { PhotoInfoRow(info: infoLoader.info, isLoading: infoLoader.isLoading) }
            Button {
                model.toggle(item)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    Text(selected ? "Selecionada" : "Selecionar")
                }
            }
            .buttonStyle(SelectButtonStyle(selected: selected))
            .disabled(model.phase == .importing)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .animation(.easeOut(duration: 0.15), value: selected)
    }

    private func details(_ item: CameraMedia) -> String {
        var parts: [String] = [item.kind == .video ? "Vídeo MP4" : "JPEG"]
        if let w = item.original.width, let h = item.original.height { parts.append("\(w) × \(h)") }
        if let size = item.original.size, size > 0 {
            parts.append(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
        }
        parts.append("original")
        return parts.joined(separator: " · ")
    }
}

/// Abertura, velocidade, ISO e distância focal, lidos do EXIF do original.
private struct PhotoInfoRow: View {
    let info: PhotoInfo?
    let isLoading: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 6) {
                value("Abertura", info?.apertureText)
                value("Velocidade", info?.shutterText)
                value("ISO", info?.iso.map(String.init))
                value("Focal", info?.focalText)
                value("Exposição", info?.biasText)
            }
            Text(footer)
                .font(.caption)
                .foregroundStyle(Palette.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .animation(.easeOut(duration: 0.2), value: info)
    }

    private var footer: String {
        guard let info else { return isLoading ? "A ler os dados da foto…" : "Sem dados EXIF" }
        let parts = [info.lens, info.dateText].compactMap { $0 }
        return parts.isEmpty ? " " : parts.joined(separator: " · ")
    }

    private func value(_ title: String, _ text: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Palette.secondary)
            Text(text ?? "–")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Palette.text)
                .monospacedDigit()
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Selecionar = vidro; Selecionada = cheio com a cor da capa.
private struct SelectButtonStyle: ButtonStyle {
    let selected: Bool
    @Environment(\.cover) private var cover

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(selected ? cover.onAccent : Palette.text)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Capsule().fill(selected ? AnyShapeStyle(cover.accent) : AnyShapeStyle(Color.white.opacity(0.12))))
            .overlay(Capsule().strokeBorder(selected ? Color.clear : Palette.stroke, lineWidth: 1))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

/// Uma página: a miniatura aparece logo e é trocada pela versão maior quando chega.
private struct PreviewPage: View {
    let item: CameraMedia
    @StateObject private var loader = PreviewLoader()

    var body: some View {
        ZStack {
            if let image = loader.image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .transition(.opacity)
            } else {
                Color.clear
                    .aspectRatio(3.0 / 2.0, contentMode: .fit)
                    .overlay { Thumbnail(item: item) }
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .overlay { if loader.isLoading { ProgressView().tint(.white) } }
            }
            if item.kind == .video {
                Image(systemName: "video.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(.white)
                    .padding(18)
                    .glass(Circle())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.top, 56)
        .padding(.bottom, 260)
        .shadow(color: .black.opacity(0.45), radius: 30, y: 12)
        .animation(.easeOut(duration: 0.25), value: loader.image != nil)
        .task(id: item.id) { await loader.load(item.previewURL) }
        .accessibilityElement()
        .accessibilityLabel("Pré-visualização de \(item.filename)")
        .accessibilityAddTraits(.isImage)
    }
}

@MainActor
private final class PreviewLoader: ObservableObject {
    @Published private(set) var image: UIImage?
    @Published private(set) var isLoading = false

    private static let cache: NSCache<NSURL, UIImage> = {
        let cache = NSCache<NSURL, UIImage>()
        cache.countLimit = 24
        return cache
    }()

    func load(_ url: URL?) async {
        guard let url, image == nil else { return }
        if let cached = Self.cache.object(forKey: url as NSURL) {
            image = cached
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 30
            let (data, _) = try await URLSession.shared.data(for: request)
            // Reduz já aqui: se a câmara só tiver a original (24 MP) não enche a memória.
            let decoded = await Task.detached(priority: .userInitiated) { Self.downsample(data, maxPixels: 2400) }.value
            guard !Task.isCancelled, let decoded else { return }
            Self.cache.setObject(decoded, forKey: url as NSURL)
            image = decoded
        } catch {
            // fica a miniatura
        }
    }

    nonisolated private static func downsample(_ data: Data, maxPixels: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}
