import SwiftUI
import WebKit
import CryptoKit

/// Вход в аккаунт Animelib через официальный OAuth (auth.lib.social -> Animelib).
/// Открывается листом снизу как вкладка браузера: шапка с «Готово» и адресом.
/// Пароль вводится только на сайте, приложение получает токен по PKCE.
struct AnimelibLoginView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var errorText: String?
    @State private var status = "Загрузка страницы входа…"
    @State private var loaded = false
    @State private var address = "auth.lib.social"

    var body: some View {
        VStack(spacing: 0) {
            browserBar
            if let errorText {
                Text(errorText)
                    .font(.system(size: 13))
                    .foregroundStyle(.primary.opacity(0.7))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
            }
            if !loaded {
                HStack(spacing: 8) {
                    ProgressView()
                    Text(status)
                        .font(.system(size: 13))
                        .foregroundStyle(.primary.opacity(0.7))
                }
                .padding(.vertical, 10)
            }
            AnimelibWebView(
                onToken: { token in
                    AnimelibTokenStore.save(token)
                    dismiss()
                },
                onLoaded: { loaded = true },
                onStatus: { status = $0 },
                onError: { text in
                    errorText = text
                    loaded = true
                },
                onAddress: { host in
                    if let host, !host.isEmpty { address = host }
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(.systemBackground).ignoresSafeArea())
    }

    private var browserBar: some View {
        HStack(spacing: 8) {
            Button("Готово") { dismiss() }
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color.accentColor)
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 11, weight: .semibold))
                Text(address)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(.primary)
            Spacer(minLength: 0)
            Text("Готово")
                .font(.system(size: 17, weight: .semibold))
                .opacity(0)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color(.systemBackground))
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.primary.opacity(0.12)).frame(height: 0.5)
        }
    }
}

private struct AnimelibWebView: UIViewRepresentable {
    let onToken: (String) -> Void
    let onLoaded: () -> Void
    let onStatus: (String) -> Void
    let onError: (String) -> Void
    let onAddress: (String?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.defaultWebpagePreferences.allowsContentJavaScript = true
        let web = WKWebView(frame: .zero, configuration: cfg)
        web.navigationDelegate = context.coordinator
        web.isOpaque = true
        web.backgroundColor = .white
        web.scrollView.backgroundColor = .white
        context.coordinator.web = web
        context.coordinator.start()
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let parent: AnimelibWebView
        weak var web: WKWebView?
        private let redirectURI = "https://animelib.org/ru/front/auth/oauth/callback"
        private var verifier = ""
        private var state = ""
        private var exchanging = false

        init(_ parent: AnimelibWebView) {
            self.parent = parent
        }

        func start() {
            verifier = Coordinator.randomString(64)
            state = Coordinator.randomString(32)
            let challenge = Coordinator.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
            var comps = URLComponents(string: "https://auth.lib.social/auth/oauth/authorize")!
            comps.queryItems = [
                URLQueryItem(name: "scope", value: ""),
                URLQueryItem(name: "client_id", value: "1"),
                URLQueryItem(name: "response_type", value: "code"),
                URLQueryItem(name: "redirect_uri", value: redirectURI),
                URLQueryItem(name: "state", value: state),
                URLQueryItem(name: "code_challenge", value: challenge),
                URLQueryItem(name: "code_challenge_method", value: "S256"),
                URLQueryItem(name: "prompt", value: "consent"),
                URLQueryItem(name: "iframe", value: "false")
            ]
            guard let url = comps.url else {
                parent.onError("Не удалось открыть страницу входа.")
                return
            }
            parent.onAddress(url.host)
            web?.load(URLRequest(url: url))
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            parent.onAddress(webView.url?.host)
            parent.onLoaded()
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            parent.onError(error.localizedDescription)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            parent.onError(error.localizedDescription)
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if let url = navigationAction.request.url,
               url.absoluteString.hasPrefix(redirectURI) {
                decisionHandler(.cancel)
                handleCallback(url)
                return
            }
            decisionHandler(.allow)
        }

        private func handleCallback(_ url: URL) {
            guard !exchanging else { return }
            exchanging = true
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let code = items.first(where: { $0.name == "code" })?.value
            guard let code, !code.isEmpty else {
                parent.onError("Вход отменён или не удался.")
                return
            }
            parent.onStatus("Вход выполнен, получаем доступ…")
            let body: [String: Any] = [
                "grant_type": "authorization_code",
                "client_id": "1",
                "redirect_uri": redirectURI,
                "code": code,
                "code_verifier": verifier
            ]
            guard let data = try? JSONSerialization.data(withJSONObject: body),
                  let endpoint = URL(string: "https://hapi.hentaicdn.org/api/auth/oauth/token") else {
                parent.onError("Ошибка входа.")
                return
            }
            var req = URLRequest(url: endpoint)
            req.httpMethod = "POST"
            req.httpBody = data
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue("5", forHTTPHeaderField: "Site-Id")
            req.setValue("https://animelib.org/", forHTTPHeaderField: "Referer")
            req.setValue("https://animelib.org", forHTTPHeaderField: "Origin")
            req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
            req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
            req.timeoutInterval = 20
            URLSession.shared.dataTask(with: req) { [weak self] data, _, error in
                guard let self else { return }
                DispatchQueue.main.async {
                    if let error {
                        self.parent.onError(error.localizedDescription)
                        return
                    }
                    guard let data,
                          let obj = try? JSONSerialization.jsonObject(with: data),
                          let token = Coordinator.findToken(obj) else {
                        self.parent.onError("Сервер не вернул токен входа.")
                        return
                    }
                    self.parent.onToken(token)
                }
            }.resume()
        }

        private static func findToken(_ obj: Any) -> String? {
            if let dict = obj as? [String: Any] {
                if let t = dict["access_token"] as? String, !t.isEmpty { return t }
                for value in dict.values {
                    if let t = findToken(value) { return t }
                }
            }
            return nil
        }

        private static func randomString(_ length: Int) -> String {
            let chars = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
            var out = ""
            for _ in 0..<length { out.append(chars[Int.random(in: 0..<chars.count)]) }
            return out
        }

        private static func base64URL(_ data: Data) -> String {
            data.base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
        }
    }
}
