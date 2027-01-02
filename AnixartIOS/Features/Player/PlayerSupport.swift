import SwiftUI
import AVFoundation
import AVKit
import WebKit
import UIKit

/// Как видео заполняет экран.
enum VideoFillMode: Int, CaseIterable {
    case fit
    case width
    case stretch

    var gravity: AVLayerVideoGravity {
        switch self {
        case .fit: return .resizeAspect
        case .width: return .resizeAspectFill
        case .stretch: return .resize
        }
    }

    var icon: String {
        switch self {
        case .fit: return "arrow.down.right.and.arrow.up.left"
        case .width: return "arrow.up.left.and.arrow.down.right"
        case .stretch: return "arrow.left.and.right"
        }
    }

    var next: VideoFillMode {
        let all = VideoFillMode.allCases
        return all[(rawValue + 1) % all.count]
    }
}

/// Слой видео AVPlayer без системных кнопок.
struct PlayerSurface: UIViewRepresentable {
    let player: AVPlayer
    var mode: VideoFillMode = .fit
    var onLayer: ((AVPlayerLayer) -> Void)? = nil

    func makeUIView(context: Context) -> PlayerLayerView {
        let v = PlayerLayerView()
        v.backgroundColor = .black
        v.playerLayer.player = player
        v.playerLayer.videoGravity = mode.gravity
        onLayer?(v.playerLayer)
        return v
    }

    func updateUIView(_ v: PlayerLayerView, context: Context) {
        if v.playerLayer.player !== player { v.playerLayer.player = player }
        if v.playerLayer.videoGravity != mode.gravity { v.playerLayer.videoGravity = mode.gravity }
    }
}

final class PlayerLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

/// Картинка в картинке: маленькое окно поверх других приложений.
final class PiPController: NSObject, ObservableObject, AVPictureInPictureControllerDelegate {
    @Published private(set) var isSupported = AVPictureInPictureController.isPictureInPictureSupported()
    @Published private(set) var isActive = false
    private var controller: AVPictureInPictureController?

    func attach(layer: AVPlayerLayer) {
        guard isSupported, controller == nil else { return }
        if let c = AVPictureInPictureController(playerLayer: layer) {
            c.delegate = self
            controller = c
        }
    }

    func toggle() {
        guard let c = controller else { return }
        if c.isPictureInPictureActive {
            c.stopPictureInPicture()
        } else {
            c.startPictureInPicture()
        }
    }

    func pictureInPictureControllerDidStartPictureInPicture(_ c: AVPictureInPictureController) {
        isActive = true
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ c: AVPictureInPictureController) {
        isActive = false
    }

    func pictureInPictureController(_ c: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error) {
        isActive = false
    }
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
                Capsule().fill(Color.white.opacity(0.3)).frame(height: 5)
                Capsule().fill(accent).frame(width: w * ratio, height: 5)
                Circle()
                    .fill(Color.white)
                    .frame(width: dragX == nil ? 16 : 22, height: dragX == nil ? 16 : 22)
                    .shadow(radius: 2)
                    .offset(x: min(max(0, w * ratio - 10), max(0, w - 20)))
                if let dx = dragX {
                    Text(timeText(Double(dx / w) * maxValue))
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Color(red: 0.894, green: 0.894, blue: 0.906))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .glassCapsule(tint: nil, interactive: false)
                        .offset(x: min(max(0, dx - 24), max(0, w - 48)), y: -32)
                }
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

/// Поворот экрана плеера и возврат в портрет при закрытии.
/// requestGeometryUpdate может не сработать во время анимации открытия, поэтому повторяем.
enum OrientationLock {
    private static var generation = 0

    static func set(_ mask: UIInterfaceOrientationMask) {
        AppDelegate.orientationMask = mask
        generation += 1
        let gen = generation
        attempt(mask, gen: gen, n: 0)
    }

    private static func attempt(_ mask: UIInterfaceOrientationMask, gen: Int, n: Int) {
        DispatchQueue.main.async {
            guard gen == generation else { return }
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first,
                  let window = scene.windows.first(where: \.isKeyWindow) ?? scene.windows.first
            else {
                retry(mask, gen: gen, n: n)
                return
            }
            window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
            retry(mask, gen: gen, n: n)
        }
    }

    private static func retry(_ mask: UIInterfaceOrientationMask, gen: Int, n: Int) {
        guard n < 6, gen == generation else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            attempt(mask, gen: gen, n: n + 1)
        }
    }
}

/// Список серий поверх плеера: выбрать серию и вернуться к видео.
struct PlayerEpisodesSheet: View {
    let episodes: [ReleaseEpisode]
    let current: Int
    let onPick: (Int) -> Void
    let onClose: () -> Void

    private let softWhite = Color(red: 0.894, green: 0.894, blue: 0.906)

    var body: some View {
        NavigationStack {
            List {
                ForEach(episodes.sorted { $0.position < $1.position }, id: \.position) { ep in
                    Button {
                        onPick(ep.position)
                    } label: {
                        HStack(spacing: 12) {
                            Text(offlineEpisodeTitle(position: ep.position, name: ep.title))
                                .font(.system(size: 15, weight: ep.position == current ? .semibold : .regular))
                                .foregroundStyle(softWhite)
                                .lineLimit(2)
                            Spacer(minLength: 8)
                            if ep.position == current {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(softWhite)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.white.opacity(0.06))
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Серии")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { onClose() }
                        .foregroundStyle(softWhite)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.dark)
    }
}
