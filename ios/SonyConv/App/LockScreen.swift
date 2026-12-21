import SwiftUI
import WebKit

/// Fundo animado AlbumBG (capa vermelha → capa azul), a correr numa WKWebView.
struct AlbumBGView: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.suppressesIncrementalRendering = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = UIColor(red: 0.043, green: 0.012, blue: 0.008, alpha: 1)
        webView.scrollView.backgroundColor = webView.backgroundColor
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.isUserInteractionEnabled = false
        if let url = Bundle.main.url(forResource: "albumbg", withExtension: "html"),
           let html = try? String(contentsOf: url, encoding: .utf8) {
            webView.loadHTMLString(html, baseURL: nil)
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: ()) {
        uiView.stopLoading()
        uiView.loadHTMLString("", baseURL: nil)
    }
}

/// Ecrã de entrada: o AlbumBG como fundo, hora e data, e "desliza para cima" para entrar.
struct LockScreen: View {
    @Environment(\.theme) private var theme
    let onUnlock: () -> Void

    @State private var drag: CGFloat = 0
    @State private var hintUp = false
    @State private var leaving = false

    var body: some View {
        GeometryReader { geo in
            let height = max(geo.size.height, 1)
            let progress = min(1, max(0, -drag / height))
            ZStack {
                AlbumBGView()
                    .ignoresSafeArea()

                LinearGradient(colors: [.black.opacity(0.35), .clear, .clear, .black.opacity(0.65)],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)

                VStack(spacing: 6) {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        VStack(spacing: 4) {
                            Text(context.date, format: .dateTime.weekday(.wide).day().month(.wide))
                                .font(dateFont)
                                .textCase(theme.design == .ascii ? .lowercase : nil)
                            Text(context.date, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
                                .font(timeFont)
                                .monospacedDigit()
                        }
                    }
                    .environment(\.locale, Locale(identifier: "pt_PT"))
                    .padding(.top, geo.safeAreaInsets.top + 40)

                    Text(theme.design == .ascii ? "sonyconv://a6000" : "SonyConv")
                        .font(theme.font(.subheadline, weight: .semibold))
                        .tracking(theme.design == .pelicula ? 3 : 1)
                        .opacity(0.8)

                    Spacer()

                    VStack(spacing: 8) {
                        Image(systemName: "chevron.compact.up")
                            .font(.system(size: 34, weight: .semibold))
                            .offset(y: hintUp ? -8 : 0)
                        Text(hintText)
                            .font(theme.font(.footnote, weight: .medium))
                            .tracking(theme.tracking * 0.6)
                    }
                    .opacity(1 - Double(progress) * 2)
                    .padding(.bottom, geo.safeAreaInsets.bottom + 28)
                }
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.5), radius: 10)
                .frame(maxWidth: .infinity)
            }
            .offset(y: min(0, drag))
            .opacity(1 - Double(progress) * 0.5)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { value in
                        guard !leaving else { return }
                        drag = min(0, value.translation.height)
                    }
                    .onEnded { value in
                        guard !leaving else { return }
                        let shouldOpen = value.translation.height < -height * 0.18
                            || value.predictedEndTranslation.height < -height * 0.45
                        if shouldOpen {
                            unlock(height: height)
                        } else {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { drag = 0 }
                        }
                    }
            )
            .onTapGesture {
                // um toque dá um "salto" a indicar o gesto
                withAnimation(.spring(response: 0.25, dampingFraction: 0.5)) { drag = -40 }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { drag = 0 }
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("SonyConv. Desliza para cima para entrar.")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { unlock(height: height) }
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) { hintUp = true }
        }
    }

    private var hintText: String {
        switch theme.design {
        case .estudio: return "Desliza para cima para entrar"
        case .pelicula: return "DESLIZA PARA CIMA"
        case .ascii: return "[ desliza ↑ para entrar ]"
        }
    }

    private var timeFont: Font {
        switch theme.design {
        case .estudio: return .system(size: 88, weight: .semibold, design: .rounded)
        case .pelicula: return .system(size: 92, weight: .regular, design: .serif)
        case .ascii: return .system(size: 76, weight: .bold, design: .monospaced)
        }
    }

    private var dateFont: Font {
        switch theme.design {
        case .estudio: return .system(size: 20, weight: .semibold)
        case .pelicula: return .system(size: 20, weight: .regular, design: .serif).italic()
        case .ascii: return .system(size: 16, weight: .regular, design: .monospaced)
        }
    }

    private func unlock(height: CGFloat) {
        leaving = true
        withAnimation(.easeOut(duration: 0.32)) { drag = -height }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) { onUnlock() }
    }
}
