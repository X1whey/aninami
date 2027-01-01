import UIKit
import SwiftUI
import OpenGLES
import QuartzCore
import Darwin
import Mpv

/// Улучшение картинки шейдерами Anime4K.
/// Выкл: обычный AVPlayer. Мягкий и Сильный: mpv с шейдерами.
enum PlayerEnhance: Int, CaseIterable {
    case off = 0
    case soft = 1
    case strong = 2

    var title: String {
        switch self {
        case .off: return "Выкл"
        case .soft: return "Мягкий"
        case .strong: return "Сильный"
        }
    }

    /// Наборы шейдеров Anime4K v4: официальные пресеты B (Fast) и A (Fast).
    func shaderPaths() -> [String] {
        let names: [String]
        switch self {
        case .off:
            return []
        case .soft:
            names = [
                "Anime4K_Clamp_Highlights",
                "Anime4K_Restore_CNN_Soft_M",
                "Anime4K_Upscale_CNN_x2_M",
                "Anime4K_AutoDownscalePre_x2",
                "Anime4K_AutoDownscalePre_x4",
                "Anime4K_Upscale_CNN_x2_S"
            ]
        case .strong:
            names = [
                "Anime4K_Clamp_Highlights",
                "Anime4K_Restore_CNN_M",
                "Anime4K_Upscale_CNN_x2_M",
                "Anime4K_AutoDownscalePre_x2",
                "Anime4K_AutoDownscalePre_x4",
                "Anime4K_Upscale_CNN_x2_S"
            ]
        }
        return names.compactMap { Bundle.main.path(forResource: $0, ofType: "glsl") }
    }
}

/// Видео на libmpv с выводом через OpenGL ES. Сюда включаются шейдеры Anime4K.
/// Один экземпляр на плеер: вид переиспользуется, меняется только поток.
final class MPVVideoView: UIView {
    override class var layerClass: AnyClass { CAEAGLLayer.self }
    private var glLayer: CAEAGLLayer { layer as! CAEAGLLayer }

    private var mpv: OpaquePointer?
    private var renderCtx: OpaquePointer?
    private var gl: EAGLContext?
    private var glReady = false
    private var frameBuffer: GLuint = 0
    private var renderBuffer: GLuint = 0
    private var pixelSize = CGSize.zero
    private(set) var broken = false
    private var logs: [String] = []
    private(set) var framesDrawn = 0

    var fillMode: VideoFillMode = .fit {
        didSet { applyFill() }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        isOpaque = true
        glLayer.isOpaque = true
        glLayer.contentsScale = UIScreen.main.scale
        glLayer.drawableProperties = [
            kEAGLDrawablePropertyRetainedBacking: false,
            kEAGLDrawablePropertyColorFormat: kEAGLColorFormatRGBA8
        ]
        createMpv()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let rc = renderCtx { mpv_render_context_free(rc) }
        if let h = mpv { mpv_terminate_destroy(h) }
    }

    // MARK: - mpv

    private func createMpv() {
        guard let h = mpv_create() else {
            broken = true
            return
        }
        mpv = h
        mpv_set_option_string(h, "config", "no")
        mpv_set_option_string(h, "terminal", "no")
        mpv_set_option_string(h, "input-default-bindings", "no")
        mpv_set_option_string(h, "input-vo-keyboard", "no")
        mpv_set_option_string(h, "osc", "no")
        mpv_set_option_string(h, "load-scripts", "no")
        mpv_set_option_string(h, "vo", "libmpv")
        mpv_set_option_string(h, "hwdec", "videotoolbox")
        mpv_set_option_string(h, "gpu-api", "opengl")
        mpv_set_option_string(h, "ao", "audiounit")
        mpv_set_option_string(h, "audio-pitch-correction", "yes")
        mpv_set_option_string(h, "cache", "yes")
        mpv_set_option_string(h, "demuxer-max-bytes", "64MiB")
        mpv_set_option_string(h, "demuxer-max-back-bytes", "16MiB")
        mpv_set_option_string(h, "keep-open", "no")
        mpv_set_option_string(h, "ytdl", "no")
        if mpv_initialize(h) < 0 {
            broken = true
            return
        }
        mpv_request_log_messages(h, "info")
        mpv_set_property_string(h, "sid", "no")
        mpv_set_property_string(h, "aid", "auto")
    }

    // MARK: - OpenGL

    private func setupGLIfNeeded() {
        guard !glReady, !broken else { return }
        guard bounds.width > 0, bounds.height > 0 else { return }
        guard let h = mpv else { broken = true; return }
        guard let ctx = EAGLContext(api: .openGLES3) ?? EAGLContext(api: .openGLES2) else {
            broken = true
            return
        }
        EAGLContext.setCurrent(ctx)
        gl = ctx

        glGenRenderbuffers(1, &renderBuffer)
        glBindRenderbuffer(GLenum(GL_RENDERBUFFER), renderBuffer)
        if !ctx.renderbufferStorage(Int(GL_RENDERBUFFER), from: glLayer) {
            broken = true
            return
        }
        glGenFramebuffers(1, &frameBuffer)
        glBindFramebuffer(GLenum(GL_FRAMEBUFFER), frameBuffer)
        glFramebufferRenderbuffer(
            GLenum(GL_FRAMEBUFFER),
            GLenum(GL_COLOR_ATTACHMENT0),
            GLenum(GL_RENDERBUFFER),
            renderBuffer
        )

        var initParams = mpv_opengl_init_params(
            get_proc_address: { (_, name) -> UnsafeMutableRawPointer? in
                guard let name else { return nil }
                return dlsym(dlopen(nil, RTLD_NOW), name)
            },
            get_proc_address_ctx: nil
        )
        let api = strdup("opengl")!
        var params: [mpv_render_param] = [
            mpv_render_param(type: MPV_RENDER_PARAM_API_TYPE, data: UnsafeMutableRawPointer(api)),
            mpv_render_param(type: MPV_RENDER_PARAM_OPENGL_INIT_PARAMS, data: &initParams),
            mpv_render_param(type: MPV_RENDER_PARAM_INVALID, data: nil)
        ]
        var rc: OpaquePointer?
        let err = mpv_render_context_create(&rc, h, &params)
        free(api)
        guard err >= 0, let rc else {
            broken = true
            return
        }
        renderCtx = rc
        mpv_render_context_set_update_callback(rc, { ctx in
            guard let ctx else { return }
            let view = Unmanaged<MPVVideoView>.fromOpaque(ctx).takeUnretainedValue()
            DispatchQueue.main.async {
                view.renderNow()
            }
        }, Unmanaged.passUnretained(self).toOpaque())
        glReady = true
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0 else { return }
        if !glReady { setupGLIfNeeded() }
        let scale = glLayer.contentsScale > 0 ? glLayer.contentsScale : UIScreen.main.scale
        let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        if pixelSize != size {
            pixelSize = size
            if glReady, let ctx = gl {
                EAGLContext.setCurrent(ctx)
                glBindRenderbuffer(GLenum(GL_RENDERBUFFER), renderBuffer)
                _ = ctx.renderbufferStorage(Int(GL_RENDERBUFFER), from: glLayer)
            }
            applyFill()
            renderNow()
        }
    }

    override func draw(_ rect: CGRect) {
        drawFrame()
    }

    /// Рисует кадр сразу: CAEAGLLayer не вызывает draw(_:) по setNeedsDisplay.
    func renderNow() {
        drawFrame()
    }

    private func drawFrame() {
        guard glReady, let rc = renderCtx, let ctx = gl, frameBuffer != 0 else { return }
        let w = Int32(pixelSize.width), h = Int32(pixelSize.height)
        guard w > 0, h > 0 else { return }
        EAGLContext.setCurrent(ctx)
        _ = mpv_render_context_update(rc)
        var fbo = mpv_opengl_fbo(fbo: Int32(frameBuffer), w: w, h: h, internal_format: 0)
        var flip: Int32 = 1
        var params: [mpv_render_param] = [
            mpv_render_param(type: MPV_RENDER_PARAM_OPENGL_FBO, data: &fbo),
            mpv_render_param(type: MPV_RENDER_PARAM_FLIP_Y, data: &flip),
            mpv_render_param(type: MPV_RENDER_PARAM_INVALID, data: nil)
        ]
        glBindFramebuffer(GLenum(GL_FRAMEBUFFER), frameBuffer)
        _ = mpv_render_context_render(rc, &params)
        ctx.presentRenderbuffer(Int(GL_RENDERBUFFER))
        framesDrawn += 1
    }

    private func applyFill() {
        guard let h = mpv else { return }
        switch fillMode {
        case .fit:
            mpv_set_property_string(h, "panscan", "0")
            mpv_set_property_string(h, "video-aspect-override", "no")
        case .width:
            mpv_set_property_string(h, "panscan", "1")
            mpv_set_property_string(h, "video-aspect-override", "no")
        case .stretch:
            mpv_set_property_string(h, "panscan", "0")
            let w = max(Int(bounds.width.rounded()), 1)
            let hh = max(Int(bounds.height.rounded()), 1)
            mpv_set_property_string(h, "video-aspect-override", "\(w):\(hh)")
        }
        renderNow()
    }

    // MARK: - Управление

    private func command(_ args: [String]) {
        guard let h = mpv else { return }
        var allocated: [UnsafeMutablePointer<CChar>] = []
        var ptrs: [UnsafePointer<CChar>?] = []
        for a in args {
            guard let p = strdup(a) else { continue }
            allocated.append(p)
            ptrs.append(UnsafePointer(p))
        }
        ptrs.append(nil)
        ptrs.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return }
            _ = mpv_command(h, UnsafeMutablePointer(mutating: base))
        }
        for p in allocated { free(p) }
    }

    func open(_ url: URL, headers: [String: String], shaders: [String], startAt: Double, speed: Float) {
        guard let h = mpv, !broken else { return }
        let ua = headers["User-Agent"] ?? StreamExtractor.safariUA
        mpv_set_property_string(h, "user-agent", ua)
        let fields = headers.filter { $0.key != "User-Agent" }
            .map { "\($0.key): \($0.value)" }
            .joined(separator: ",")
        mpv_set_property_string(h, "http-header-fields", fields)
        mpv_set_property_string(h, "glsl-shaders", shaders.joined(separator: ","))
        mpv_set_property_string(h, "speed", String(format: "%.2f", speed))
        if startAt > 0 {
            mpv_set_property_string(h, "start", String(format: "%.3f", startAt))
        } else {
            mpv_set_property_string(h, "start", "none")
        }
        applyFill()
        command(["loadfile", url.absoluteString, "replace"])
    }

    func stop() {
        command(["stop"])
    }

    func setPaused(_ paused: Bool) {
        guard let h = mpv else { return }
        mpv_set_property_string(h, "pause", paused ? "yes" : "no")
    }

    func seek(to sec: Double) {
        command(["seek", String(format: "%.3f", max(sec, 0)), "absolute+exact"])
    }

    func setSpeed(_ s: Float) {
        guard let h = mpv else { return }
        mpv_set_property_string(h, "speed", String(format: "%.2f", s))
    }

    func setShaders(_ paths: [String]) {
        guard let h = mpv else { return }
        mpv_set_property_string(h, "glsl-shaders", paths.joined(separator: ","))
    }

    // MARK: - Свойства

    private func stringProperty(_ name: String) -> String? {
        guard let h = mpv, let c = mpv_get_property_string(h, name) else { return nil }
        defer { mpv_free(UnsafeMutableRawPointer(c)) }
        return String(cString: c)
    }

    private func doubleProperty(_ name: String) -> Double? {
        guard let h = mpv else { return nil }
        var v: Double = 0
        let r = mpv_get_property(h, name, MPV_FORMAT_DOUBLE, &v)
        return r >= 0 && v.isFinite ? v : nil
    }

    private func flagProperty(_ name: String) -> Bool {
        guard let h = mpv else { return false }
        var v: Int32 = 0
        let r = mpv_get_property(h, name, MPV_FORMAT_FLAG, &v)
        return r >= 0 && v != 0
    }

    func drainEvents() {
        guard let h = mpv else { return }
        while let ev = mpv_wait_event(h, 0) {
            let id = ev.pointee.event_id
            if id == MPV_EVENT_NONE { break }
            if id == MPV_EVENT_LOG_MESSAGE, let d = ev.pointee.data {
                let m = d.assumingMemoryBound(to: mpv_event_log_message.self).pointee
                if let text = m.text {
                    let line = String(cString: text).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !line.isEmpty { logs.append(line) }
                    if logs.count > 40 { logs.removeFirst(logs.count - 40) }
                }
            }
        }
    }

    var debugSummary: String {
        let w = stringProperty("video-params/w") ?? "-"
        let hh = stringProperty("video-params/h") ?? "-"
        let tail = logs.suffix(4).joined(separator: " / ")
        return "ctx=\(renderCtx != nil) gl=\(glReady) broken=\(broken) frames=\(framesDrawn) size=\(w)x\(hh) :: \(tail)"
    }

    var position: Double { doubleProperty("time-pos") ?? 0 }
    var duration: Double { doubleProperty("duration") ?? 0 }
    var isPausedForCache: Bool { flagProperty("paused-for-cache") }
    var eofReached: Bool { flagProperty("eof-reached") }
    var isIdle: Bool { flagProperty("idle-active") }
    var trackLoaded: Bool { stringProperty("path") != nil }
}

/// Встраивает готовый вид mpv в SwiftUI.
struct MPVSurface: UIViewRepresentable {
    let view: MPVVideoView
    var mode: VideoFillMode = .fit

    func makeUIView(context: Context) -> MPVVideoView {
        view.fillMode = mode
        return view
    }

    func updateUIView(_ v: MPVVideoView, context: Context) {
        if v.fillMode != mode { v.fillMode = mode }
    }
}
