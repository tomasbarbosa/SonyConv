import SwiftUI
import WebKit

/// Fundo da app inteira: as capas desenhadas com caracteres (WebGL, em capas.html),
/// sempre a fluir; de 5 em 5 segundos os caracteres baralham-se e formam a outra capa.
/// Na página Câmara aparece nítido; nas outras (`blurred`) continua a correr, desfocado.
/// Também desenha as letras grandes "A / 6000", para poderem inverter as cores da capa.
struct CoverBackground: UIViewRepresentable {
    /// Distância (pt) do fundo do ecrã até às letras grandes.
    var textBottom: CGFloat
    var blurred: Bool
    /// Capa por onde começar (só conta ao abrir).
    var initialCover: Cover
    var onCoverChange: (Cover) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onCoverChange: onCoverChange) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.userContentController.add(WeakMessageHandler(context.coordinator), name: "capa")
        config.userContentController.addUserScript(WKUserScript(
            source: "window.SC = { bottom: \(Int(textBottom)), soft: \(blurred), start: \(initialCover.rawValue) };",
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true))
        config.suppressesIncrementalRendering = true
        config.allowsInlineMediaPlayback = true

        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.backgroundColor = .clear
        web.scrollView.isScrollEnabled = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.scrollView.bounces = false
        web.isUserInteractionEnabled = false
        web.accessibilityElementsHidden = true
        web.navigationDelegate = context.coordinator
        context.coordinator.lastBottom = textBottom
        context.coordinator.blurred = blurred
        if let url = Bundle.main.url(forResource: "capas", withExtension: "html") {
            web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {
        context.coordinator.onCoverChange = onCoverChange
        if context.coordinator.blurred != blurred {
            context.coordinator.blurred = blurred
            context.coordinator.applyBlur(to: web)
        }
        guard abs(context.coordinator.lastBottom - textBottom) > 0.5 else { return }
        context.coordinator.lastBottom = textBottom
        web.evaluateJavaScript("document.documentElement.style.setProperty('--bottom', '\(Int(textBottom))px')")
    }

    static func dismantleUIView(_ web: WKWebView, coordinator: Coordinator) {
        web.configuration.userContentController.removeScriptMessageHandler(forName: "capa")
        web.stopLoading()
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var onCoverChange: (Cover) -> Void
        var lastBottom: CGFloat = 0
        var blurred = false

        func applyBlur(to web: WKWebView) {
            web.evaluateJavaScript("window.setSoft && window.setSoft(\(blurred))")
        }

        /// O estado pode ter mudado enquanto a página carregava.
        func webView(_ web: WKWebView, didFinish navigation: WKNavigation!) {
            applyBlur(to: web)
            web.evaluateJavaScript("document.documentElement.style.setProperty('--bottom', '\(Int(lastBottom))px')")
        }

        /// O iOS pode fechar o processo da página em segundo plano; sem isto o fundo ficava parado.
        func webViewWebContentProcessDidTerminate(_ web: WKWebView) {
            web.reload()
        }

        init(onCoverChange: @escaping (Cover) -> Void) {
            self.onCoverChange = onCoverChange
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let index = message.body as? Int, let cover = Cover(rawValue: index) else { return }
            onCoverChange(cover)
        }
    }
}

/// Evita o ciclo de retenção entre o WKUserContentController e o coordenador.
private final class WeakMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?

    init(_ target: WKScriptMessageHandler) {
        self.target = target
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(controller, didReceive: message)
    }
}
