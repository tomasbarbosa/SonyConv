import SwiftUI
import WebKit

/// Fundo da página Câmara: as capas do AlbumBG desenhadas com caracteres (WebGL, em capas.html),
/// sempre a fluir; de 5 em 5 segundos os caracteres baralham-se e formam a outra capa.
/// Também desenha as letras grandes "A / 6000", para poderem inverter as cores da capa.
struct CoverBackground: UIViewRepresentable {
    /// Distância (pt) do fundo do ecrã até às letras grandes.
    var textBottom: CGFloat
    var onCoverChange: (Cover) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onCoverChange: onCoverChange) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.userContentController.add(WeakMessageHandler(context.coordinator), name: "capa")
        config.userContentController.addUserScript(WKUserScript(
            source: "window.SC = { bottom: \(Int(textBottom)) };",
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true))
        config.suppressesIncrementalRendering = true
        config.allowsInlineMediaPlayback = true

        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = false
        web.backgroundColor = UIColor(red: 0.043, green: 0.012, blue: 0.008, alpha: 1)
        web.scrollView.backgroundColor = web.backgroundColor
        web.scrollView.isScrollEnabled = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.scrollView.bounces = false
        web.isUserInteractionEnabled = false
        web.accessibilityElementsHidden = true
        context.coordinator.lastBottom = textBottom
        if let url = Bundle.main.url(forResource: "capas", withExtension: "html") {
            web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {
        context.coordinator.onCoverChange = onCoverChange
        guard abs(context.coordinator.lastBottom - textBottom) > 0.5 else { return }
        context.coordinator.lastBottom = textBottom
        web.evaluateJavaScript("document.documentElement.style.setProperty('--bottom', '\(Int(textBottom))px')")
    }

    static func dismantleUIView(_ web: WKWebView, coordinator: Coordinator) {
        web.configuration.userContentController.removeScriptMessageHandler(forName: "capa")
        web.stopLoading()
    }

    final class Coordinator: NSObject, WKScriptMessageHandler {
        var onCoverChange: (Cover) -> Void
        var lastBottom: CGFloat = 0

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
