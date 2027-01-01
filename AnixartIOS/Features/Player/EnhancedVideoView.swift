import UIKit
import SwiftUI
import Metal
import MetalKit
import MetalFX
import AVFoundation
import QuartzCore
import CoreVideo
import simd

/// Улучшение картинки: апскейл и подчёркивание контуров силами GPU (Metal).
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

    /// Сила подчёркивания контуров.
    var sharpness: Float {
        switch self {
        case .off: return 0
        case .soft: return 0.6
        case .strong: return 1.3
        }
    }
}

private let enhancedShaderSource = """
#include <metal_stdlib>
using namespace metal;

constexpr sampler enhSampler(mag_filter::linear, min_filter::linear, address::clamp_to_edge);

struct NV12Params {
    float3x3 matrix;
    float yOffset;
    float yScale;
    float uvOffset;
    float uvScale;
};

kernel void nv12ToBgra(texture2d<float, access::sample> yTex [[texture(0)]],
                       texture2d<float, access::sample> uvTex [[texture(1)]],
                       texture2d<float, access::write> outTex [[texture(2)]],
                       constant NV12Params &p [[buffer(0)]],
                       uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= outTex.get_width() || gid.y >= outTex.get_height()) return;
    float2 uv = (float2(gid) + 0.5) / float2(outTex.get_width(), outTex.get_height());
    float y = (yTex.sample(enhSampler, uv).r - p.yOffset) * p.yScale;
    float2 c = (uvTex.sample(enhSampler, uv).rg - float2(p.uvOffset)) * p.uvScale;
    float3 rgb = p.matrix * float3(y, c.x, c.y);
    rgb = clamp(rgb, 0.0, 1.0);
    outTex.write(float4(rgb, 1.0), gid);
}

struct ScaleParams {
    float2 srcSize;
    float2 dispOrigin;
    float2 dispSize;
    float2 drawSize;
    float amount;
};

kernel void scaleSharpen(texture2d<float, access::sample> src [[texture(0)]],
                         texture2d<float, access::write> dst [[texture(1)]],
                         constant ScaleParams &p [[buffer(0)]],
                         uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= uint(p.drawSize.x) || gid.y >= uint(p.drawSize.y)) return;
    float2 g = float2(gid) + 0.5;
    float2 rel = (g - p.dispOrigin) / p.dispSize;
    if (rel.x < 0.0 || rel.x > 1.0 || rel.y < 0.0 || rel.y > 1.0) {
        dst.write(float4(0.0, 0.0, 0.0, 1.0), gid);
        return;
    }
    float3 c = src.sample(enhSampler, rel).rgb;
    if (p.amount > 0.001) {
        float2 px = 1.0 / p.srcSize;
        float3 n = src.sample(enhSampler, rel + float2(px.x, 0.0)).rgb;
        n += src.sample(enhSampler, rel - float2(px.x, 0.0)).rgb;
        n += src.sample(enhSampler, rel + float2(0.0, px.y)).rgb;
        n += src.sample(enhSampler, rel - float2(0.0, px.y)).rgb;
        n *= 0.25;
        float3 blurred = c * 0.5 + n * 0.5;
        c = clamp(c + (c - blurred) * p.amount, 0.0, 1.0);
    }
    dst.write(float4(c, 1.0), gid);
}
"""

private struct NV12Params {
    var matrix: simd_float3x3
    var yOffset: Float
    var yScale: Float
    var uvOffset: Float
    var uvScale: Float
}

private struct ScaleParams {
    var srcSize: SIMD2<Float>
    var dispOrigin: SIMD2<Float>
    var dispSize: SIMD2<Float>
    var drawSize: SIMD2<Float>
    var amount: Float
}

/// Показывает кадры AVPlayer через GPU: перевод в RGB, апскейл MetalFX
/// до размера экрана и подчёркивание контуров. Звук, перемотка и скорость остаются у AVPlayer.
final class EnhancedVideoView: MTKView, MTKViewDelegate {
    private var queue: MTLCommandQueue?
    private var nv12Pipe: MTLComputePipelineState?
    private var finalPipe: MTLComputePipelineState?
    private var textureCache: CVMetalTextureCache?
    private var scaler: MTLFXSpatialScaler?
    private var scalerInput: CGSize = .zero
    private var scalerOutput: CGSize = .zero
    private var metalFXOff = false
    private var bgraTex: MTLTexture?
    private var upTex: MTLTexture?
    private var output: AVPlayerItemVideoOutput?
    private var latest: CVPixelBuffer?
    private var needsRedraw = true

    var fillMode: VideoFillMode = .fit {
        didSet { if fillMode != oldValue { needsRedraw = true } }
    }

    /// 0: без подчёркивания, иначе сила из PlayerEnhance.
    var sharpness: Float = 0.6 {
        didSet { needsRedraw = true }
    }

    override init(frame: CGRect = .zero, device: MTLDevice? = MTLCreateSystemDefaultDevice()) {
        super.init(frame: frame, device: device)
        backgroundColor = .black
        isOpaque = true
        colorPixelFormat = .bgra8Unorm
        framebufferOnly = false
        isPaused = false
        enableSetNeedsDisplay = false
        autoResizeDrawable = true
        preferredFramesPerSecond = 60
        guard let dev = self.device else { return }
        queue = dev.makeCommandQueue()
        CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, dev, nil, &textureCache)
        if let lib = try? dev.makeLibrary(source: enhancedShaderSource, options: nil) {
            if let f = lib.makeFunction(name: "nv12ToBgra") {
                nv12Pipe = try? dev.makeComputePipelineState(function: f)
            }
            if let f = lib.makeFunction(name: "scaleSharpen") {
                finalPipe = try? dev.makeComputePipelineState(function: f)
            }
        }
        delegate = self
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Поток

    func attach(to item: AVPlayerItem) {
        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        ]
        let o = AVPlayerItemVideoOutput(pixelBufferAttributes: attrs)
        item.add(o)
        output = o
        latest = nil
        needsRedraw = true
    }

    func detach() {
        output = nil
        latest = nil
    }

    // MARK: - MTKViewDelegate

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        needsRedraw = true
    }

    func draw(in view: MTKView) {
        guard let output else { return }
        let host = CACurrentMediaTime()
        let itemTime = output.itemTime(forHostTime: host)
        var fresh = false
        if output.hasNewPixelBuffer(forItemTime: itemTime),
           let pb = output.copyPixelBuffer(forItemTime: itemTime, itemTimeForDisplay: nil) {
            latest = pb
            fresh = true
        }
        guard fresh || needsRedraw, let pb = latest else { return }
        needsRedraw = false
        render(pb)
    }

    // MARK: - Отрисовка

    private func makeTexture(from cache: CVMetalTextureCache, image: CVImageBuffer, plane: Int, format: MTLPixelFormat) -> MTLTexture? {
        let w = CVPixelBufferGetWidthOfPlane(image, plane)
        let h = CVPixelBufferGetHeightOfPlane(image, plane)
        var cvTex: CVMetalTexture?
        let r = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault, cache, image, nil, format, w, h, plane, &cvTex
        )
        guard r == kCVReturnSuccess, let cvTex else { return nil }
        return CVMetalTextureGetTexture(cvTex)
    }

    private func render(_ pb: CVPixelBuffer) {
        guard let dev = device, let queue, let nv12 = nv12Pipe, let fin = finalPipe,
              let cache = textureCache, let drawable = currentDrawable else { return }
        let vw = CVPixelBufferGetWidth(pb), vh = CVPixelBufferGetHeight(pb)
        let dw = drawable.texture.width, dh = drawable.texture.height
        guard vw > 0, vh > 0, dw > 0, dh > 0 else { return }

        // Куда на экране помещается кадр: вписать, растянуть по ширине с обрезкой или растянуть целиком.
        let vwf = CGFloat(vw), vhf = CGFloat(vh), dwf = CGFloat(dw), dhf = CGFloat(dh)
        var dispW = dwf, dispH = dhf, ox: CGFloat = 0, oy: CGFloat = 0
        if fillMode != .stretch {
            let scale = fillMode == .width ? max(dwf / vwf, dhf / vhf) : min(dwf / vwf, dhf / vhf)
            dispW = max((vwf * scale).rounded(), 1)
            dispH = max((vhf * scale).rounded(), 1)
            ox = ((dwf - dispW) / 2).rounded()
            oy = ((dhf - dispH) / 2).rounded()
        }

        guard let yTex = makeTexture(from: cache, image: pb, plane: 0, format: .r8Unorm),
              let uvTex = makeTexture(from: cache, image: pb, plane: 1, format: .rg8Unorm) else { return }

        if bgraTex == nil || bgraTex!.width != vw || bgraTex!.height != vh {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: vw, height: vh, mipmapped: false)
            d.usage = [.shaderRead, .shaderWrite]
            d.storageMode = .private
            bgraTex = dev.makeTexture(descriptor: d)
        }
        guard let bgra = bgraTex else { return }

        guard let cb = queue.makeCommandBuffer() else { return }

        // 1. NV12 -> BGRA (BT.709, video range)
        if let enc = cb.makeComputeEncoder() {
            enc.setComputePipelineState(nv12)
            enc.setTexture(yTex, index: 0)
            enc.setTexture(uvTex, index: 1)
            enc.setTexture(bgra, index: 2)
            var p = NV12Params(
                matrix: simd_float3x3(columns: (
                    SIMD3<Float>(1, 1, 1),
                    SIMD3<Float>(0, -0.1873, 1.8556),
                    SIMD3<Float>(1.5748, -0.4681, 0)
                )),
                yOffset: 16.0 / 255.0,
                yScale: 255.0 / 219.0,
                uvOffset: 128.0 / 255.0,
                uvScale: 255.0 / 224.0
            )
            enc.setBytes(&p, length: MemoryLayout<NV12Params>.stride, index: 0)
            let tw = nv12.threadExecutionWidth
            let th = max(nv12.maxTotalThreadsPerThreadgroup / tw, 1)
            enc.dispatchThreadgroups(
                MTLSize(width: (vw + tw - 1) / tw, height: (vh + th - 1) / th, depth: 1),
                threadsPerThreadgroup: MTLSize(width: tw, height: th, depth: 1)
            )
            enc.endEncoding()
        }

        // 2. Апскейл MetalFX до размера кадра на экране.
        var srcTex: MTLTexture = bgra
        if !metalFXOff {
            let outW = Int(dispW), outH = Int(dispH)
            if scaler == nil || scalerInput != CGSize(width: vw, height: vh) || scalerOutput != CGSize(width: outW, height: outH) {
                let od = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: outW, height: outH, mipmapped: false)
                od.usage = [.shaderRead, .shaderWrite]
                od.storageMode = .private
                let desc = MTLFXSpatialScalerDescriptor()
                desc.inputWidth = vw
                desc.inputHeight = vh
                desc.outputWidth = outW
                desc.outputHeight = outH
                desc.colorTextureFormat = .bgra8Unorm
                desc.outputTextureFormat = .bgra8Unorm
                desc.colorProcessingMode = .perceptual
                if let s = desc.makeSpatialScaler(device: dev), let up = dev.makeTexture(descriptor: od) {
                    scaler = s
                    upTex = up
                    scalerInput = CGSize(width: vw, height: vh)
                    scalerOutput = CGSize(width: outW, height: outH)
                } else {
                    metalFXOff = true
                    scaler = nil
                    upTex = nil
                }
            }
            if let s = scaler, let up = upTex {
                s.colorTexture = bgra
                s.outputTexture = up
                s.inputContentWidth = vw
                s.inputContentHeight = vh
                s.outputContentWidth = outW
                s.outputContentHeight = outH
                s.encode(commandBuffer: cb)
                srcTex = up
            }
        }

        // 3. Подчёркивание контуров и вывод в окно.
        if let enc = cb.makeComputeEncoder() {
            enc.setComputePipelineState(fin)
            enc.setTexture(srcTex, index: 0)
            enc.setTexture(drawable.texture, index: 1)
            var sp = ScaleParams(
                srcSize: SIMD2<Float>(Float(srcTex.width), Float(srcTex.height)),
                dispOrigin: SIMD2<Float>(Float(ox), Float(oy)),
                dispSize: SIMD2<Float>(Float(dispW), Float(dispH)),
                drawSize: SIMD2<Float>(Float(dw), Float(dh)),
                amount: sharpness
            )
            enc.setBytes(&sp, length: MemoryLayout<ScaleParams>.stride, index: 0)
            let tw = fin.threadExecutionWidth
            let th = max(fin.maxTotalThreadsPerThreadgroup / tw, 1)
            enc.dispatchThreadgroups(
                MTLSize(width: (dw + tw - 1) / tw, height: (dh + th - 1) / th, depth: 1),
                threadsPerThreadgroup: MTLSize(width: tw, height: th, depth: 1)
            )
            enc.endEncoding()
        }

        cb.present(drawable)
        cb.commit()
    }
}

/// Встраивает готовый вид улучшенного видео в SwiftUI.
struct EnhancedSurface: UIViewRepresentable {
    let view: EnhancedVideoView
    var mode: VideoFillMode = .fit
    var sharpness: Float = 0.6

    func makeUIView(context: Context) -> EnhancedVideoView {
        view.fillMode = mode
        view.sharpness = sharpness
        return view
    }

    func updateUIView(_ v: EnhancedVideoView, context: Context) {
        if v.fillMode != mode { v.fillMode = mode }
        if v.sharpness != sharpness { v.sharpness = sharpness }
    }
}
