import SwiftUI
import AVFoundation
import WebKit
import UIKit

/// Слой видео AVPlayer без системных кнопок.
struct PlayerSurface: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerLayerView {
        let v = PlayerLayerView()
        v.backgroundColor = .black
        v.playerLayer.player = player
        v.playerLayer.videoGravity = .resizeAspect
        return v
    }

    func updateUIView(_ v: PlayerLayerView, context: Context) {
        if v.playerLayer.player !== player { v.playerLayer.player = player }
    }
}

final class PlayerLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

/// Ползунок перемотки.
struct PlayerSlider: View {
    let value: Double
    let maxValue: Double
    var accent: Color
    var onDragging: (Double) -> Void
    var onEnd: (Double) -> Void
    @State private var dragX: CGFloat?

    var body: some View {
        GeometryReader { geo in
            let w = max(geo.size.width, 1)
            let ratio = max(0, min(1, (dragX.map { Double($0 / w) } ?? (maxValue > 0 ? value / maxValue : 0))))
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.28)).frame(height: 4)
                Capsule().fill(accent).frame(width: w * ratio, height: 4)
                Circle()
                    .fill(Color.white)
                    .frame(width: dragX == nil ? 14 : 18, height: dragX == nil ? 14 : 18)
                    .shadow(radius: 2)
                    .offset(x: min(max(0, w * ratio - 9), max(0, w - 18)))
            }
            .frame(height: 28)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        dragX = min(max(0, g.location.x), w)
                        onDragging(Double(dragX! / w) * maxValue)
                    }
                    .onEnded { _ in
                        if let dx = dragX {
                            onEnd(Double(dx / w) * maxValue)
                        }
                        dragX = nil
                    }
            )
        }
        .frame(height: 28)
    }
}

func timeText(_ s: Double) -> String {
    if !s.isFinite || s < 0 { return "0:00" }
    let total = Int(s)
    let h = total / 3600
    let m = (total % 3600) / 60
    let sec = total % 60
    if h > 0 { return String(format: "%d:%02d:%02d", h, m, sec) }
    return String(format: "%d:%02d", m, sec)
}

/// Запасной вариант: страница источника (Kodik или AniLibria) во встроенном окне.
/// Чужие переходы и всплывающие окна закрываются.
struct WebPlayerView: UIViewRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.isOpaque = false
        view.backgroundColor = .black
        view.scrollView.backgroundColor = .black
        view.scrollView.isScrollEnabled = false
        view.allowsBackForwardNavigationGestures = false
        view.navigationDelegate = context.coordinator
        view.uiDelegate = context.coordinator
        if let base = URL(string: "https://anixmirai.com/") {
            view.loadHTMLString(webIframeHtml(url.absoluteString), baseURL: base)
        } else {
            view.load(URLRequest(url: url))
        }
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        private let allowed = ["kodikplayer.com", "kodik.info", "libria.fun"]

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard navigationAction.targetFrame?.isMainFrame ?? true,
                  let host = navigationAction.request.url?.host else {
                decisionHandler(.allow)
                return
            }
            let ok = allowed.contains { host == $0 || host.hasSuffix("." + $0) }
            decisionHandler(ok ? .allow : .cancel)
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            nil
        }
    }
}

func webIframeHtml(_ url: String) -> String {
    let escaped = url.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;")
    let iframe = "<iframe src=\"\(escaped)\" style=\"position:absolute;top:0;left:0;width:100%;height:100%;border:0\" allow=\"autoplay *; fullscreen *; encrypted-media *\" allowfullscreen></iframe>"
    return "<!DOCTYPE html><html><head><meta name=\"viewport\" content=\"width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no\"></head><body style=\"margin:0;padding:0;background:#000;overflow:hidden\">" + iframe + "</body></html>"
}

/// Поворот экрана плеера (портрет / ландшафт) и возврат в портрет при закрытии.
enum OrientationLock {
    static func set(_ mask: UIInterfaceOrientationMask) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else { return }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
        scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
    }
}
