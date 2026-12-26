import SwiftUI
import UIKit

// Design único da app: vidro fosco por cima das capas do AlbumBG.
// A cor de destaque acompanha a capa que está a aparecer: vermelho na sala, azul no rosto.

/// As capas do fundo, na mesma ordem de COVERS em tools/capas_src.html.
enum Cover: Int, CaseIterable {
    case sala = 0       // AlbumBG: a sala vermelha
    case boca = 1       // AlbumBG: o rosto azul
    case flowerBoy = 2  // Tyler, the Creator: Flower Boy
    case newAbnormal = 3 // The Strokes: The New Abnormal (Selfless)
    case alfredo2 = 4   // Freddie Gibbs & The Alchemist: Alfredo 2 (1995)

    var accent: Color {
        switch self {
        case .sala: return Color(hex: 0xFF6A45)
        case .boca: return Color(hex: 0x7FD6FF)
        case .flowerBoy: return Color(hex: 0xFF9F2E)
        case .newAbnormal: return Color(hex: 0xF6C744)
        case .alfredo2: return Color(hex: 0xE57AE0)
        }
    }

    var onAccent: Color {
        switch self {
        case .sala: return .white
        case .boca: return Color(hex: 0x04121C)
        case .flowerBoy: return Color(hex: 0x1F0D00)
        case .newAbnormal: return Color(hex: 0x1A1400)
        case .alfredo2: return Color(hex: 0x240620)
        }
    }

    var glow: Color {
        switch self {
        case .sala: return Color(hex: 0xFF5028)
        case .boca: return Color(hex: 0x3CB4FF)
        case .flowerBoy: return Color(hex: 0xFF7A1A)
        case .newAbnormal: return Color(hex: 0x2FA8E0)
        case .alfredo2: return Color(hex: 0xB040C8)
        }
    }

    var imageName: String {
        switch self {
        case .sala: return "demo_sala"
        case .boca: return "demo_boca"
        case .flowerBoy: return "cover_flowerboy"
        case .newAbnormal: return "cover_strokes"
        case .alfredo2: return "cover_alfredo2"
        }
    }

    /// A imagem da capa (fica em memória).
    @MainActor var image: UIImage? {
        if let cached = CoverImages.cache[rawValue] { return cached }
        guard let url = Bundle.main.url(forResource: imageName, withExtension: "jpg"),
              let image = UIImage(contentsOfFile: url.path) else { return nil }
        CoverImages.cache[rawValue] = image
        return image
    }
}

@MainActor
private enum CoverImages {
    static var cache: [Int: UIImage] = [:]
}

enum Palette {
    static let text = Color.white
    static let secondary = Color.white.opacity(0.68)
    static let tertiary = Color.white.opacity(0.42)
    static let stroke = Color.white.opacity(0.18)
    static let cream = Color(hex: 0xF6DCC8)
    static let success = Color(hex: 0x5BE49B)
    static let danger = Color(hex: 0xFF5A5F)
    static let warning = Color(hex: 0xFFC145)
}

private struct CoverKey: EnvironmentKey {
    static let defaultValue: Cover = .sala
}

extension EnvironmentValues {
    /// Capa atual (define a cor de destaque).
    var cover: Cover {
        get { self[CoverKey.self] }
        set { self[CoverKey.self] = newValue }
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

// MARK: - Fundo

/// A capa atual parada, desfocada e escurecida: só se vê enquanto o fundo animado arranca.
struct CoverBackdrop: View {
    @Environment(\.cover) private var cover

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color(hex: 0x0B0302)
                if let image = cover.image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .blur(radius: 46)
                        .saturation(1.35)
                        .opacity(0.9)
                        .id(cover)
                        .transition(.opacity)
                }
                LinearGradient(colors: [Color.black.opacity(0.35), Color.black.opacity(0.62)],
                               startPoint: .top, endPoint: .bottom)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.8), value: cover)
        .accessibilityHidden(true)
    }
}

// MARK: - Vidro

extension View {
    /// Vidro fosco com contorno fino.
    func glass<S: InsettableShape>(_ shape: S) -> some View {
        background(shape.fill(.ultraThinMaterial))
            .overlay(shape.strokeBorder(Palette.stroke, lineWidth: 1))
    }
}

struct GlassCard<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            content
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}

struct ScreenHeader<Trailing: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .bottom, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 34, weight: .bold))
                    .tracking(-0.6)
                    .foregroundStyle(Palette.text)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Palette.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            trailing
        }
    }
}

extension ScreenHeader where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = EmptyView()
    }
}

struct SectionLabel: View {
    let text: String

    var body: some View {
        Text(text.uppercased())
            .font(.caption.weight(.semibold))
            .tracking(1.6)
            .foregroundStyle(Palette.secondary)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Botões

/// Botão principal: cápsula cheia com a cor da capa.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.cover) private var cover
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(cover.onAccent)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(Capsule().fill(cover.accent))
            .shadow(color: cover.glow.opacity(isEnabled ? 0.45 : 0), radius: 18, y: 8)
            .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.45)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
            .animation(.easeInOut(duration: 0.6), value: cover)
    }
}

/// Botão de vidro (secundário).
struct GlassButtonStyle: ButtonStyle {
    var destructive = false
    var compact = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(compact ? .subheadline.weight(.semibold) : .system(size: 16, weight: .semibold))
            .foregroundStyle(destructive ? Palette.danger : Palette.text)
            .padding(.horizontal, compact ? 14 : 18)
            .frame(maxWidth: compact ? nil : .infinity, minHeight: compact ? 34 : 48)
            .glass(Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.45)
    }
}

/// Botão redondo de vidro só com ícone (fechar, opções…).
struct GlassIcon: View {
    let systemName: String

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Palette.text)
            .frame(width: 40, height: 40)
            .glass(Circle())
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }
}

struct GlassField: View {
    let title: String
    @Binding var text: String

    var body: some View {
        TextField(title, text: $text, prompt: Text(title).foregroundColor(Palette.tertiary))
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .font(.system(size: 15))
            .foregroundStyle(Palette.text)
            .padding(.horizontal, 14)
            .frame(minHeight: 46)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.stroke, lineWidth: 1))
    }
}

struct InfoRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack {
            Text(label).foregroundStyle(Palette.text)
            Spacer()
            Text(value).foregroundStyle(Palette.secondary).multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
    }
}

/// Barra de progresso fina com a cor da capa.
struct ProgressBar: View {
    @Environment(\.cover) private var cover
    let value: Double
    let total: Double

    var body: some View {
        let fraction = min(1, max(0, value / max(total, 1)))
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.14))
                Capsule().fill(cover.accent).frame(width: max(6, geo.size.width * fraction))
            }
        }
        .frame(height: 6)
        .animation(.easeOut(duration: 0.3), value: fraction)
        .accessibilityElement()
        .accessibilityLabel("Progresso")
        .accessibilityValue("\(Int(fraction * 100)) por cento")
    }
}

/// Miniatura de um ficheiro da câmara (ou do modo demonstração).
struct Thumbnail: View {
    let item: CameraMedia

    var body: some View {
        Color.white.opacity(0.06)
            .overlay {
                if let url = item.thumbnailURL {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill()
                        } else if phase.error != nil {
                            placeholder
                        } else {
                            ProgressView().tint(Palette.secondary)
                        }
                    }
                } else {
                    placeholder
                }
            }
            .clipped()
    }

    private var placeholder: some View {
        Image(systemName: item.kind == .video ? "video" : "photo")
            .font(.title2)
            .foregroundStyle(Palette.tertiary)
    }
}
