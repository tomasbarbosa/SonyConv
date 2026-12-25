import SwiftUI

/// Disparador: o que a câmara vê e o botão para fotografar.
struct RemoteScreen: View {
    @ObservedObject var session: RemoteSession
    let onClose: () -> Void
    @Environment(\.cover) private var cover

    var body: some View {
        ZStack {
            CoverBackdrop()
            VStack(spacing: 16) {
                topBar
                Spacer(minLength: 0)
                viewfinder
                statusLine
                Spacer(minLength: 0)
                controls
            }
            .padding(.horizontal, 12)
            .padding(.top, 4)
            .padding(.bottom, 14)
        }
    }

    private var topBar: some View {
        HStack {
            Button(action: onClose) { GlassIcon(systemName: "xmark") }
                .buttonStyle(.plain)
                .accessibilityLabel("Desligar da câmara")
            Spacer()
            Text(session.cameraName)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Palette.text)
                .lineLimit(1)
            Spacer()
            Color.clear.frame(width: 44, height: 44)
        }
    }

    private var viewfinder: some View {
        ZStack {
            Color.black.opacity(0.45)
            if let frame = session.frame {
                Image(uiImage: frame)
                    .resizable()
                    .scaledToFit()
            } else {
                ProgressView().tint(.white)
            }
            if session.shotState == .capturing { Color.black.opacity(0.55) }
        }
        .aspectRatio(3.0 / 2.0, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Palette.stroke, lineWidth: 1))
        .shadow(color: .black.opacity(0.45), radius: 30, y: 12)
        .animation(.easeOut(duration: 0.12), value: session.shotState)
        .accessibilityElement()
        .accessibilityLabel("Imagem ao vivo da câmara")
        .accessibilityAddTraits(.isImage)
    }

    private var statusLine: some View {
        VStack(spacing: 4) {
            Text(status.text)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(status.color)
            Text(session.lastInfo?.exposureText ?? " ")
                .font(.footnote)
                .foregroundStyle(Palette.secondary)
                .monospacedDigit()
        }
        .multilineTextAlignment(.center)
        .frame(minHeight: 56, alignment: .top)
        .padding(.horizontal, 12)
    }

    private var status: (text: String, color: Color) {
        switch session.shotState {
        case nil: return (" ", Palette.text)
        case .capturing: return ("A fotografar…", Palette.text)
        case .saving: return ("A guardar…", Palette.text)
        case .saved(true): return ("Guardada no álbum \(PhotoLibrarySaver.albumName)", Palette.success)
        case .saved(false): return ("Guardada na Galeria. Para usar o álbum, dá acesso total às Fotografias.", Palette.success)
        case .onCamera:
            return ("A foto ficou na câmara, porque só chegou uma versão reduzida. Importa a original em \"Enviar p/ Smartphone\".", Palette.warning)
        case .failed(let message): return (message, Palette.danger)
        }
    }

    private var controls: some View {
        HStack {
            Group {
                if let shot = session.lastShot {
                    Image(uiImage: shot)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 60, height: 60)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.stroke, lineWidth: 1))
                        .accessibilityLabel("Última foto")
                } else {
                    Color.clear.frame(width: 60, height: 60)
                }
            }
            Spacer()
            shutter
            Spacer()
            Color.clear.frame(width: 60, height: 60)
        }
        .padding(.horizontal, 12)
    }

    private var shutter: some View {
        Button { session.shoot() } label: {
            ZStack {
                Circle().strokeBorder(Color.white, lineWidth: 4)
                Circle().fill(cover.accent).padding(9)
                if session.isShooting { ProgressView().tint(cover.onAccent) }
            }
            .frame(width: 82, height: 82)
            .contentShape(Circle())
        }
        .buttonStyle(ShutterStyle())
        .disabled(session.isShooting || session.frame == nil)
        .accessibilityLabel("Fotografar")
    }
}

private struct ShutterStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .opacity(isEnabled ? 1 : 0.6)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
