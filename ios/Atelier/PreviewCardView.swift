import AtelierCore
import SwiftUI
import WebKit

/// Carte d'aperçu adaptée au type de projet (Web live/HTML, SVG, captures, App iOS, Backend).
struct PreviewCardView: View {
    let preview: PreviewContent
    @State private var pleinEcran = false
    @State private var modeWeb = ModeWeb.page
    @State private var captureOuverte: PreviewCapture?

    enum ModeWeb: String, CaseIterable, Identifiable {
        case page, svg
        var id: String { rawValue }
        var nom: String { self == .page ? "Page Web" : "SVG" }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Label("Aperçu · \(preview.projectType.nom)", systemImage: preview.projectType.icone)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.texte)

                Spacer()

                if preview.inlineHTML != nil && preview.svgMarkup != nil {
                    Picker("Mode", selection: $modeWeb) {
                        ForEach(ModeWeb.allCases) { Text($0.nom).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 145)
                }

                if preview.liveURL != nil || preview.inlineHTML != nil || preview.svgMarkup != nil {
                    Button {
                        pleinEcran = true
                    } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.action)
                            .frame(width: 30, height: 30)
                            .background(Theme.action.opacity(0.11), in: Circle())
                    }
                    .accessibilityLabel("Afficher l'aperçu en plein écran")
                }
            }

            // 1. Rendu Web live ou HTML/SVG embarqué
            if let liveURL = preview.liveURL {
                VStack(alignment: .leading, spacing: 8) {
                    WebPreviewView(source: .url(liveURL))
                        .frame(height: 280)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.Rayon.champ, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Rayon.champ, style: .continuous).strokeBorder(Theme.trait, lineWidth: 1))

                    Link(destination: liveURL) {
                        Label(liveURL.host ?? "Ouvrir l'aperçu", systemImage: "safari")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.action)
                    }
                }
            } else if modeWeb == .page, let html = preview.inlineHTML {
                WebPreviewView(source: .html(html))
                    .frame(height: 280)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Rayon.champ, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Rayon.champ, style: .continuous).strokeBorder(Theme.trait, lineWidth: 1))
            } else if let svg = preview.svgMarkup {
                VStack(spacing: 6) {
                    WebPreviewView(source: .html(wrapSVG(svg)))
                        .frame(height: 180)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.Rayon.champ, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Rayon.champ, style: .continuous).strokeBorder(Theme.trait, lineWidth: 1))
                    if let name = preview.svgFilename {
                        Text(name)
                            .font(.caption.monospaced())
                            .foregroundStyle(Theme.texteDiscret)
                    }
                }
            }

            if !preview.captures.isEmpty { galerieCaptures }

            // 2. Images / captures jointes dans la PR ou les commentaires
            if !preview.imageURLs.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(preview.imageURLs, id: \.absoluteString) { url in
                            AsyncImage(url: url) { phase in
                                switch phase {
                                case .success(let img):
                                    img.resizable().scaledToFill()
                                        .frame(width: 220, height: 150)
                                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                case .failure:
                                    RoundedRectangle(cornerRadius: 12)
                                        .fill(Theme.surfaceHaute)
                                        .frame(width: 220, height: 150)
                                        .overlay(Image(systemName: "photo").foregroundStyle(Theme.texteDiscret))
                                default:
                                    ProgressView().frame(width: 220, height: 150)
                                }
                            }
                        }
                    }
                }
            }

            // 3. Points clés adaptés au type de projet (iOS, Web, Backend…)
            if !preview.highlights.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(preview.highlights, id: \.self) { ligne in
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(Theme.action)
                                .padding(.top, 2)
                            Text(ligne)
                                .font(.footnote)
                                .foregroundStyle(Theme.texteDiscret)
                        }
                    }
                }
            }

            // Indice contextuel pour les projets iOS / natifs sans capture
            if preview.projectType == .ios && !preview.hasVisualPreview {
                HStack(spacing: 8) {
                    Image(systemName: "iphone.gen3")
                        .foregroundStyle(Theme.action)
                    Text("Projet Swift / iOS : active ses captures dans Réglages › Tri, relais et captures pour voir l'écran ici.")
                        .font(.caption)
                        .foregroundStyle(Theme.texteDiscret)
                }
                .padding(10)
                .background(Theme.fond, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .carte()
        .sheet(item: $captureOuverte) { CapturePleinEcran(capture: $0) }
        .sheet(isPresented: $pleinEcran) {
            NavigationStack {
                Group {
                    if let url = preview.liveURL {
                        WebPreviewView(source: .url(url))
                    } else if modeWeb == .page, let html = preview.inlineHTML {
                        WebPreviewView(source: .html(html))
                    } else if let svg = preview.svgMarkup {
                        WebPreviewView(source: .html(wrapSVG(svg)))
                    }
                }
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle("Aperçu \(preview.projectType.nom)")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Fermer") { pleinEcran = false }
                    }
                }
            }
        }
    }

    private var galerieCaptures: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(preview.captures) { capture in
                    if let image = UIImage(data: capture.data) {
                        Button { captureOuverte = capture } label: {
                            VStack(spacing: 5) {
                                Image(uiImage: image)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(height: 260)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.trait, lineWidth: 1))
                                Text(capture.name.capitalized)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Theme.texteDiscret)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Capture \(capture.name), agrandir")
                    }
                }
            }
        }
    }

    private func wrapSVG(_ svg: String) -> String {
        """
        <!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">
        <style>html,body{margin:0;height:100%;display:flex;align-items:center;justify-content:center;
        background:repeating-conic-gradient(#ECEFF5 0% 25%, #FFFFFF 0% 50%) 50% / 20px 20px;}
        svg{max-width:75%;max-height:75%;filter:drop-shadow(0 6px 16px rgba(0,0,0,0.12));}</style></head>
        <body>\(svg)</body></html>
        """
    }
}

/// Une capture en grand, défilable.
private struct CapturePleinEcran: View {
    @Environment(\.dismiss) private var dismiss
    let capture: PreviewCapture

    var body: some View {
        NavigationStack {
            ScrollView {
                if let image = UIImage(data: capture.data) {
                    Image(uiImage: image).resizable().scaledToFit()
                        .accessibilityLabel("Capture \(capture.name)")
                }
            }
            .background(Theme.fond)
            .navigationTitle(capture.name.capitalized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Fermer") { dismiss() } }
            }
        }
    }
}

/// Wrapper SwiftUI léger autour de `WKWebView` pour afficher un aperçu Web ou HTML/SVG.
struct WebPreviewView: UIViewRepresentable {
    enum Source: Equatable {
        case url(URL)
        case html(String)
    }

    let source: Source

    /// Domaine réservé qui ne mène nulle part : sans origine, WebKit interdit `localStorage` et les pages qui s'en servent plantent.
    private static let origineLocale = URL(string: "https://apercu.invalid/")

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        // Un vrai site garde sa session, pour ne pas s'y reconnecter à chaque fois. Les pages des dépôts partagent
        // la même origine : rien ne doit passer d'un aperçu à l'autre.
        if case .html = source { config.websiteDataStore = .nonPersistent() }
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.bounces = true
        webView.navigationDelegate = context.coordinator
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        if context.coordinator.lastSource == source { return }
        context.coordinator.lastSource = source
        switch source {
        case .url(let url):
            webView.load(URLRequest(url: url))
        case .html(let html):
            webView.loadHTMLString(html, baseURL: Self.origineLocale)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var lastSource: Source?

        /// Sans ceci, un site arrêté ou une adresse fausse laisse un cadre vide.
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            guard (error as NSError).code != NSURLErrorCancelled else { return }
            let message = error.localizedDescription.replacingOccurrences(of: "<", with: "&lt;")
            webView.loadHTMLString("""
            <meta name="viewport" content="width=device-width"><style>:root{color-scheme:light dark}
            body{font:15px/1.5 -apple-system;padding:28px;text-align:center;color:GrayText}</style><b>Site injoignable</b><p>\(message)</p>
            """, baseURL: nil)
        }
    }
}
