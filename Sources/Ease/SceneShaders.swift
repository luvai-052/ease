import MetalKit
import SwiftUI

/// Living backgrounds for the break screen, drawn on the GPU.
/// The shader source is compiled at launch (`makeLibrary(source:)`), so no Xcode / metal compiler is needed.
enum BreakScene: String, CaseIterable, Identifiable {
    case midnight, silk, aurora, nebula, fireflies, tide
    var id: String { rawValue }
    var title: String {
        switch self {
        case .midnight: return "Midnight (darkest)"
        case .silk: return "Silk"
        case .aurora: return "Aurora"
        case .nebula: return "Nebula"
        case .fireflies: return "Fireflies"
        case .tide: return "Tide lines"
        }
    }
    var index: Int32 { Int32(BreakScene.allCases.firstIndex(of: self)!) }
}

struct ScenePalette {
    var glow: SIMD3<Float>
    var second: SIMD3<Float>
    var deep: SIMD3<Float>

    static func forKind(_ kind: BreakKind) -> ScenePalette {
        kind == .short
            ? ScenePalette(glow: [0.30, 0.92, 0.86], second: [0.36, 0.40, 1.00], deep: [0.012, 0.03, 0.07])
            : ScenePalette(glow: [1.00, 0.62, 0.42], second: [0.92, 0.32, 0.58], deep: [0.05, 0.02, 0.06])
    }
}

let sceneShaderSource = #"""
#include <metal_stdlib>
using namespace metal;

struct VOut { float4 pos [[position]]; float2 uv; };

vertex VOut scene_vertex(uint vid [[vertex_id]]) {
    float2 p = float2((vid << 1) & 2, vid & 2);
    VOut o;
    o.pos = float4(p * 2.0 - 1.0, 0.0, 1.0);
    o.uv = float2(p.x, 1.0 - p.y);
    return o;
}

struct Uniforms {
    float4 info;   // time, width, height, scene
    float4 glow;
    float4 second;
    float4 deep;
    float4 extra;  // dim (0 = normal, 1 = nearly black), unused…
};

static float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

static float vnoise(float2 p) {
    float2 i = floor(p), f = fract(p);
    float2 u = f * f * (3.0 - 2.0 * f);
    float a = hash21(i), b = hash21(i + float2(1, 0));
    float c = hash21(i + float2(0, 1)), d = hash21(i + float2(1, 1));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

static float fbm(float2 p) {
    float v = 0.0, a = 0.5;
    float2x2 m = float2x2(1.6, 1.2, -1.2, 1.6);
    for (int i = 0; i < 5; i++) { v += a * vnoise(p); p = m * p; a *= 0.5; }
    return v;
}

static float3 stars(float2 p, float t, float density) {
    float2 g = floor(p * density);
    float2 f = fract(p * density) - 0.5;
    float h = hash21(g);
    if (h < 0.92) return float3(0.0);
    float2 o = float2(hash21(g + 3.1), hash21(g + 7.7)) - 0.5;
    float d = length(f - o * 0.6);
    float tw = 0.55 + 0.45 * sin(t * (0.6 + h * 2.0) + h * 40.0);
    return float3(1.0) * smoothstep(0.06, 0.0, d) * tw * (h - 0.92) * 12.0;
}

// Near-black with a few large pools of light drifting slowly: the best stage for clear glass.
static float3 midnight(float2 uv, float aspect, float t, float3 c1, float3 c2, float3 c0) {
    float2 p = float2(uv.x * aspect, uv.y);
    float3 col = c0 * 0.55;
    for (int i = 0; i < 3; i++) {
        float fi = float(i);
        float2 c = float2(aspect * (0.5 + 0.34 * sin(t * (0.045 + fi * 0.013) + fi * 2.1)),
                          0.5 + 0.30 * cos(t * (0.037 + fi * 0.011) + fi * 1.3));
        float2 d = p - c;
        float glow = exp(-dot(d, d) * (2.6 + fi * 1.2));
        col += mix(c1, c2, fi * 0.5) * glow * (0.34 - fi * 0.06);
    }
    col += c1 * 0.025 * fbm(p * 2.5 + t * 0.02);
    return col;
}

// Domain-warped flowing colour: soft silk folding over itself.
static float3 silk(float2 uv, float aspect, float t, float3 c1, float3 c2, float3 c0) {
    float2 p = float2(uv.x * aspect, uv.y) * 1.05;
    float s = t * 0.03;
    float2 q = float2(fbm(p + float2(0.0, s)), fbm(p + float2(5.2, 1.3) - s));
    float2 r = float2(fbm(p + 2.6 * q + float2(1.7, 9.2) + s * 1.5),
                      fbm(p + 2.6 * q + float2(8.3, 2.8) - s * 1.2));
    float f = fbm(p + 2.4 * r);
    float3 col = c0;
    col = mix(col, c2 * 0.8, smoothstep(0.15, 0.70, f));
    col = mix(col, c1 * 0.95, smoothstep(0.45, 0.95, r.y) * 0.85);
    float fold = pow(clamp(1.0 - abs(f - 0.58) * 7.0, 0.0, 1.0), 4.0);   // bright crease
    col += (c1 * 0.6 + float3(0.25)) * fold * 0.55;
    col *= 0.6 + 0.7 * smoothstep(0.1, 0.7, f);
    col += c2 * 0.10 * (1.0 - uv.y);
    return col;
}

// Curtains of light drifting across a starry sky.
static float3 aurora(float2 uv, float aspect, float t, float3 c1, float3 c2, float3 c0) {
    float2 p = float2(uv.x * aspect, uv.y);
    float3 col = mix(c2 * 0.10 + c0, c0 * 0.5, smoothstep(0.0, 1.0, uv.y));
    col += stars(p, t, 140.0) * 0.9 * smoothstep(0.75, 0.15, uv.y);
    for (int i = 0; i < 3; i++) {
        float fi = float(i);
        float x = p.x * (0.9 + fi * 0.3) + t * (0.02 + fi * 0.008);
        float wave = 0.52 + fi * 0.07 + 0.11 * sin(x * 2.3 + fi * 1.9 + t * 0.06)
                   + 0.09 * (fbm(float2(x * 1.6, fi * 3.0 + t * 0.04)) - 0.5);
        float d = uv.y - wave;
        float body = 0.35 + 0.9 * fbm(float2(x * 2.2 + fi * 4.0, t * 0.05));     // brightness along the curtain
        float streak = 0.55 + 0.6 * vnoise(float2(p.x * 60.0 + fi * 13.0, t * 0.25)); // fine vertical rays
        float edge = exp(-d * d * 380.0);                            // bright lower hem
        float curtain = smoothstep(0.03, -0.42, d) * exp(d * 3.8) * step(d, 0.03);
        float3 tint = mix(c1, c2, smoothstep(-0.02, -0.35, d) + fi * 0.12);
        col += tint * (edge * 0.75 + curtain * 0.45 * streak) * body;
    }
    return col;
}

// Deep space clouds.
static float3 nebula(float2 uv, float aspect, float t, float3 c1, float3 c2, float3 c0) {
    float2 p = (float2(uv.x * aspect, uv.y) - float2(aspect * 0.5, 0.5)) * 2.0;
    float a = t * 0.012;
    p = float2x2(cos(a), -sin(a), sin(a), cos(a)) * p;
    float n1 = fbm(p * 1.1 + fbm(p * 0.7 + t * 0.02) * 2.0);
    float n2 = fbm(p * 2.6 - float2(t * 0.015, 0.0) + n1 * 1.5);
    float3 col = c0;
    col += c2 * smoothstep(0.2, 0.8, n1) * 0.85;
    col += c2 * 0.12 * exp(-dot(p, p) * 0.6);
    col += c1 * pow(smoothstep(0.4, 0.9, n2 * n1 * 1.6), 1.5) * 1.3;
    col += float3(1.0, 0.95, 0.9) * pow(smoothstep(0.62, 0.95, n2 * n1 * 1.8), 3.0) * 0.6;
    col += stars(p + 10.0, t, 42.0) * (1.1 - n1);
    return col;
}

// Glowing motes drifting upward through the dark.
static float3 fireflies(float2 uv, float aspect, float t, float3 c1, float3 c2, float3 c0) {
    float2 p = float2(uv.x * aspect, uv.y);
    float3 col = mix(c2 * 0.12 + c0, c0 * 0.6, uv.y) + c2 * 0.10 * fbm(p * 2.0 + t * 0.03);
    for (int i = 0; i < 44; i++) {
        float fi = float(i);
        float h1 = hash21(float2(fi, 1.3)), h2 = hash21(float2(fi, 7.1)), h3 = hash21(float2(fi, 3.7));
        float2 pos = float2(h1 * aspect + 0.05 * sin(t * (0.25 + h3 * 0.3) + fi),
                            1.1 - fract(h2 + t * (0.010 + h2 * 0.016)) * 1.2);
        pos.x += 0.025 * sin(t * 0.8 + fi * 2.0);
        float d = length(p - pos);
        float r = 0.0025 + h3 * 0.004;
        float flicker = 0.35 + 0.65 * pow(0.5 + 0.5 * sin(t * (0.8 + h1 * 1.8) + fi * 5.0), 2.0);
        float core = exp(-d * d / (r * r));
        float halo = 0.0009 / (d * d + 0.0009);
        float3 tint = mix(c1, float3(1.0, 0.95, 0.8), 0.25 + h3 * 0.3);
        col += tint * (core * 1.2 + halo * 0.10) * flicker;
    }
    return col;
}

// Topographic contour lines flowing slowly.
static float3 tide(float2 uv, float aspect, float t, float3 c1, float3 c2, float3 c0) {
    float2 p = float2(uv.x * aspect, uv.y) * 1.4;
    float h = fbm(p + fbm(p * 0.7 + t * 0.02) * 1.4 + float2(0.0, t * 0.01));
    float bands = h * 18.0;
    float line = smoothstep(0.0, 1.0, 1.0 - abs(fract(bands) - 0.5) * 2.0);
    line = pow(line, 18.0);
    float3 col = mix(c0 * 0.9, c2 * 0.22, h);
    col += mix(c2, c1, smoothstep(0.35, 0.75, h)) * line * 0.75;
    return col;
}

fragment float4 scene_fragment(VOut in [[stage_in]], constant Uniforms& u [[buffer(0)]]) {
    float t = u.info.x;
    float aspect = u.info.y / max(u.info.z, 1.0);
    int scene = int(u.info.w);
    float2 uv = in.uv;
    float3 c1 = u.glow.rgb, c2 = u.second.rgb, c0 = u.deep.rgb;

    float3 col;
    if (scene == 0)      col = midnight(uv, aspect, t, c1, c2, c0);
    else if (scene == 1) col = silk(uv, aspect, t, c1, c2, c0) * 0.45;
    else if (scene == 2) col = aurora(uv, aspect, t, c1, c2, c0) * 0.5;
    else if (scene == 3) col = nebula(uv, aspect, t, c1, c2, c0) * 0.6;
    else if (scene == 4) col = fireflies(uv, aspect, t, c1, c2, c0) * 0.8;
    else                 col = tide(uv, aspect, t, c1, c2, c0) * 0.6;

    // Vignette and a touch of film grain so gradients never band.
    float2 v = uv - 0.5;
    col *= 1.0 - dot(v, v) * 1.5;   // deep vignette
    col += (hash21(uv * u.info.yz + fract(t)) - 0.5) * 0.018;
    col *= 1.0 - u.extra.x * 0.88;
    col = col / (1.0 + col * 0.35);   // gentle tone-map
    return float4(max(col, 0.0), 1.0);
}
"""#

/// Compiles the shaders once and shares the pipeline.
@MainActor
final class SceneRenderer: NSObject, MTKViewDelegate {
    static let device = MTLCreateSystemDefaultDevice()
    private static var cachedPipeline: MTLRenderPipelineState?
    static var compileError: String?

    private let queue: MTLCommandQueue?
    private let pipeline: MTLRenderPipelineState?
    private let start = CACurrentMediaTime() - Double.random(in: 0...400)
    var scene: BreakScene = .silk
    var palette = ScenePalette.forKind(.short)
    var targetDim: Float = 0
    private var dim: Float = 0

    static func makePipeline() -> MTLRenderPipelineState? {
        if let cachedPipeline { return cachedPipeline }
        guard let device else { return nil }
        do {
            let lib = try device.makeLibrary(source: sceneShaderSource, options: nil)
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = lib.makeFunction(name: "scene_vertex")
            desc.fragmentFunction = lib.makeFunction(name: "scene_fragment")
            desc.colorAttachments[0].pixelFormat = .bgra8Unorm
            cachedPipeline = try device.makeRenderPipelineState(descriptor: desc)
        } catch {
            compileError = "\(error)"
        }
        return cachedPipeline
    }

    override init() {
        queue = Self.device?.makeCommandQueue()
        pipeline = Self.makePipeline()
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let pipeline, let queue, let pass = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let cmd = queue.makeCommandBuffer(),
              let enc = cmd.makeRenderCommandEncoder(descriptor: pass) else { return }
        dim += (targetDim - dim) * 0.03 // ease toward the target each frame
        // Once the screen has settled dark, draw rarely: almost no GPU while you look away.
        let settled = abs(targetDim - dim) < 0.004
        let fps = settled && targetDim > 0.8 ? 6 : 60
        if view.preferredFramesPerSecond != fps { view.preferredFramesPerSecond = fps }
        let size = view.drawableSize
        var u: [SIMD4<Float>] = [
            [Float(CACurrentMediaTime() - start), Float(size.width), Float(size.height), Float(scene.index)],
            SIMD4(palette.glow, 1), SIMD4(palette.second, 1), SIMD4(palette.deep, 1),
            [dim, 0, 0, 0],
        ]
        enc.setRenderPipelineState(pipeline)
        enc.setFragmentBytes(&u, length: MemoryLayout<SIMD4<Float>>.stride * u.count, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
        cmd.present(drawable)
        cmd.commit()
    }
}

/// Renders at half resolution: the scenes are soft, and this keeps the GPU cool.
final class SceneMTKView: MTKView {
    override func layout() {
        super.layout()
        let scale = (window?.backingScaleFactor ?? 2) * 0.5
        drawableSize = CGSize(width: bounds.width * scale, height: bounds.height * scale)
    }
}

struct SceneBackground: NSViewRepresentable {
    let scene: BreakScene
    let kind: BreakKind
    var dim: Double = 0

    func makeCoordinator() -> SceneRenderer { SceneRenderer() }

    func makeNSView(context: Context) -> MTKView {
        let view = SceneMTKView(frame: .zero, device: SceneRenderer.device)
        view.colorPixelFormat = .bgra8Unorm
        view.autoResizeDrawable = false
        view.preferredFramesPerSecond = 60
        view.framebufferOnly = true
        view.delegate = context.coordinator
        return view
    }

    func updateNSView(_ view: MTKView, context: Context) {
        context.coordinator.scene = scene
        context.coordinator.palette = .forKind(kind)
        context.coordinator.targetDim = Float(dim)
    }
}
