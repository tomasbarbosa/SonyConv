import SwiftUI
import UIKit

/// Os três designs da app (escolhe-se em Definições → Design).
enum AppDesign: String, CaseIterable, Identifiable {
    case estudio
    case pelicula
    case ascii

    var id: String { rawValue }

    var name: String {
        switch self {
        case .estudio: return "Estúdio"
        case .pelicula: return "Película"
        case .ascii: return "ASCII"
        }
    }

    var summary: String {
        switch self {
        case .estudio: return "Limpo e luminoso, ao estilo do iOS. Segue o modo claro/escuro."
        case .pelicula: return "Câmara escura: folha de contacto, molduras e luz vermelha de laboratório."
        case .ascii: return "Terminal monoespaçado, preto e laranja-avermelhado."
        }
    }

    var theme: Theme {
        switch self {
        case .estudio: return .estudio
        case .pelicula: return .pelicula
        case .ascii: return .ascii
        }
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double(hex >> 16 & 0xFF) / 255,
                  green: Double(hex >> 8 & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

struct Theme {
    var design: AppDesign
    var colorScheme: ColorScheme?
    var background: Color
    var surface: Color
    var text: Color
    var secondaryText: Color
    var accent: Color
    var onAccent: Color
    var separator: Color
    var success: Color
    var warning: Color
    var radius: CGFloat
    var bodyDesign: Font.Design
    var titleDesign: Font.Design
    var gridMinimum: CGFloat
    var gridSpacing: CGFloat

    func font(_ style: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        Font.system(style, design: bodyDesign).weight(weight)
    }

    func titleFont(_ style: Font.TextStyle = .largeTitle) -> Font {
        switch design {
        case .estudio: return Font.system(style, design: .default).weight(.bold)
        case .pelicula: return Font.system(style, design: .serif).weight(.semibold)
        case .ascii: return Font.system(style, design: .monospaced).weight(.bold)
        }
    }

    /// Texto de botões com o "sotaque" de cada design.
    func buttonTitle(_ text: String) -> String {
        switch design {
        case .estudio: return text
        case .pelicula: return text.uppercased()
        case .ascii: return "[ \(text.uppercased()) ]"
        }
    }

    /// Título de secção com o "sotaque" de cada design.
    func sectionTitle(_ text: String) -> String {
        switch design {
        case .estudio: return text
        case .pelicula: return text.uppercased()
        case .ascii: return "// \(text.lowercased())"
        }
    }

    var tracking: CGFloat { design == .pelicula ? 1.6 : 0 }

    static let estudio = Theme(
        design: .estudio,
        colorScheme: nil,
        background: Color(.systemGroupedBackground),
        surface: Color(.secondarySystemGroupedBackground),
        text: Color(.label),
        secondaryText: Color(.secondaryLabel),
        accent: Color(hex: 0xF47A2E),
        onAccent: .white,
        separator: Color(.separator),
        success: Color(.systemGreen),
        warning: Color(.systemYellow),
        radius: 16,
        bodyDesign: .default,
        titleDesign: .default,
        gridMinimum: 104,
        gridSpacing: 3)

    static let pelicula = Theme(
        design: .pelicula,
        colorScheme: .dark,
        background: Color(hex: 0x14110F),
        surface: Color(hex: 0x211B17),
        text: Color(hex: 0xF2E8DC),
        secondaryText: Color(hex: 0xA8998A),
        accent: Color(hex: 0xE2463A),
        onAccent: Color(hex: 0xFFF4EA),
        separator: Color(hex: 0x3A302A),
        success: Color(hex: 0xC9B37E),
        warning: Color(hex: 0xF0A24A),
        radius: 4,
        bodyDesign: .default,
        titleDesign: .serif,
        gridMinimum: 100,
        gridSpacing: 12)

    static let ascii = Theme(
        design: .ascii,
        colorScheme: .dark,
        background: Color(hex: 0x050505),
        surface: Color(hex: 0x0F0D0C),
        text: Color(hex: 0xF6DCC8),
        secondaryText: Color(hex: 0x9A8574),
        accent: Color(hex: 0xFF8C5A),
        onAccent: Color(hex: 0x0B0302),
        separator: Color(hex: 0x3B2A22),
        success: Color(hex: 0x5ABEFF),
        warning: Color(hex: 0xFFD36E),
        radius: 0,
        bodyDesign: .monospaced,
        titleDesign: .monospaced,
        gridMinimum: 104,
        gridSpacing: 6)
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = Theme.estudio
}

extension EnvironmentValues {
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

// MARK: - Componentes

/// Cartão de conteúdo com o fundo, cantos e contorno do design atual.
struct ThemedCard<Content: View>: View {
    @Environment(\.theme) private var theme
    var tint: Color?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: theme.radius, style: .continuous)
                .fill(tint ?? theme.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: theme.radius, style: .continuous)
                .strokeBorder(theme.design == .estudio ? Color.clear : theme.separator, lineWidth: 1)
        )
    }
}

/// Título grande de cada separador.
struct ScreenHeader: View {
    @Environment(\.theme) private var theme
    let title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if theme.design == .ascii {
                Text("> \(title.lowercased())_")
                    .font(theme.titleFont(.title))
                    .foregroundStyle(theme.accent)
            } else {
                Text(title)
                    .font(theme.titleFont(.largeTitle))
                    .foregroundStyle(theme.text)
            }
            if let subtitle {
                Text(subtitle)
                    .font(theme.font(.subheadline))
                    .foregroundStyle(theme.secondaryText)
            }
            if theme.design == .pelicula {
                Rectangle()
                    .fill(theme.accent)
                    .frame(width: 44, height: 2)
                    .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SectionLabel: View {
    @Environment(\.theme) private var theme
    let text: String

    var body: some View {
        Text(theme.sectionTitle(text))
            .font(theme.design == .estudio ? theme.font(.headline) : theme.font(.caption, weight: .semibold))
            .tracking(theme.tracking)
            .foregroundStyle(theme.design == .estudio ? theme.text : theme.secondaryText)
    }
}

/// Botão principal (laranja / vermelho de laboratório / bloco ASCII).
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PrimaryButtonBody(configuration: configuration)
    }

    private struct PrimaryButtonBody: View {
        @Environment(\.theme) private var theme
        @Environment(\.isEnabled) private var isEnabled
        let configuration: ButtonStyleConfiguration

        var body: some View {
            configuration.label
                .font(theme.font(.headline, weight: .semibold))
                .tracking(theme.tracking)
                .foregroundStyle(theme.onAccent)
                .frame(maxWidth: .infinity, minHeight: 52)
                .padding(.horizontal, 16)
                .background(
                    RoundedRectangle(cornerRadius: theme.design == .estudio ? 14 : theme.radius, style: .continuous)
                        .fill(theme.accent)
                )
                .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.4)
                .scaleEffect(configuration.isPressed ? 0.98 : 1)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
        }
    }
}

/// Botão secundário (contorno).
struct SecondaryButtonStyle: ButtonStyle {
    var destructive = false

    func makeBody(configuration: Configuration) -> some View {
        SecondaryButtonBody(configuration: configuration, destructive: destructive)
    }

    private struct SecondaryButtonBody: View {
        @Environment(\.theme) private var theme
        @Environment(\.isEnabled) private var isEnabled
        let configuration: ButtonStyleConfiguration
        let destructive: Bool

        var body: some View {
            let color = destructive ? Color(hex: 0xE5484D) : theme.accent
            configuration.label
                .font(theme.font(.subheadline, weight: .semibold))
                .tracking(theme.tracking * 0.6)
                .foregroundStyle(color)
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.horizontal, 12)
                .background(
                    RoundedRectangle(cornerRadius: theme.design == .estudio ? 12 : theme.radius, style: .continuous)
                        .fill(color.opacity(theme.design == .estudio ? 0.12 : 0.0))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: theme.design == .estudio ? 12 : theme.radius, style: .continuous)
                        .strokeBorder(theme.design == .estudio ? Color.clear : color.opacity(0.7), lineWidth: 1)
                )
                .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.4)
        }
    }
}

/// Campo de texto com o aspeto do design atual.
struct ThemedField: View {
    @Environment(\.theme) private var theme
    let title: String
    @Binding var text: String
    var secure = false
    var revealed = false

    var body: some View {
        Group {
            if secure && !revealed {
                SecureField(title, text: $text)
            } else {
                TextField(title, text: $text)
            }
        }
        .font(theme.font(.body))
        .foregroundStyle(theme.text)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .padding(.horizontal, 12)
        .frame(minHeight: 46)
        .background(
            RoundedRectangle(cornerRadius: theme.design == .estudio ? 10 : theme.radius, style: .continuous)
                .fill(theme.design == .estudio ? Color(.tertiarySystemFill) : theme.background)
        )
        .overlay(
            RoundedRectangle(cornerRadius: theme.design == .estudio ? 10 : theme.radius, style: .continuous)
                .strokeBorder(theme.design == .estudio ? Color.clear : theme.separator, lineWidth: 1)
        )
    }
}
