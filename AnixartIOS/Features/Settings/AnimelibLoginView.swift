import SwiftUI
import WebKit

/// Вход в аккаунт Animelib: официальная страница auth.hentaicdn.org в окне.
/// Пароль вводится только на сайте, приложение забирает готовый токен из хранилища страницы.
struct AnimelibLoginView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var errorText: String?

    var body: some View {
        ZStack {
            Color(.systemBackground).ignoresSafeArea()
            VStack(spacing: 12) {
                if let errorText {
                    Text(errorText)
                        .font(.system(size: 13))
                        .foregroundStyle(.primary.opacity(0.7))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                }
                AnimelibWebView(onToken: { token in
                    AnimelibTokenStore.save(token)
                    dismiss()
                }, onError: { text in
                    errorText = text
                })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea(edges: .bottom)
            }
        }
        .navigationTitle("Вход в Animelib")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct AnimelibWebView: UIViewRepresentable {
    let onToken: (String) -> Void
    let onError: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.defaultWebpagePreferences.allowsContentJavaScript = true
        let web = WKWebView(frame: .zero, configuration: cfg)
        web.navigationDelegate = context.coordinator
        web.isOpaque = true
        web.backgroundColor = .white
        web.scrollView.backgroundColor = .white
        if let url = URL(string: "https://auth.hentaicdn.org/") {
            web.load(URLRequest(url: url))
        }
        context.coordinator.web = web
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let parent: AnimelibWebView
        weak var web: WKWebView?
        private var attempts = 0

        init(_ parent: AnimelibWebView) {
            self.parent = parent
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            attempts += 1
            checkToken()
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            parent.onError(error.localizedDescription)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            parent.onError(error.localizedDescription)
        }

        private func checkToken() {
            let js = "(()=>{try{const r=localStorage.getItem('auth');if(!r)return '';const j=JSON.parse(r);const t=j&&j.token&&j.token.access_token;return t||'';}catch(e){return '';}})()"
            web?.evaluateJavaScript(js) { [weak self] result, _ in
                guard let self else { return }
                if let token = result as? String, !token.isEmpty {
                    self.parent.onToken(token)
                    return
                }
                guard self.attempts < 40 else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                    self?.attempts += 1
                    self?.checkToken()
                }
            }
        }
    }
}
