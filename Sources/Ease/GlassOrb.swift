import MetalKit
import SwiftUI

// A liquid-glass object drawn on the GPU.
//
// Up to eight soft ellipses are joined with a smooth minimum (metaballs), so drops bud out of
// each other and melt back with a real liquid neck. Each pixel inside is shaded like a lens:
// a rounded bevel bends the light behind it (with a little colour dispersion at the rim),
// a Fresnel rim and a specular highlight catch a light from the top left, and a soft shadow
// and glow sit it in the scene. Shapes move on damped springs, so everything has weight.

let orbShaderSource = #"""
#include <metal_stdlib>
using namespace metal;

struct VOut { float4 pos [[position]]; float2 uv; };

vertex VOut orb_vertex(uint vid [[vertex_id]]) {
    float2 p = float2((vid << 1) & 2, vid & 2);
    VOut o;
    o.pos = float4(p * 2.0 - 1.0, 0.0, 1.0);
    o.uv = float2(p.x, 1.0 - p.y);
    return o;
}

struct OrbU {
    float4 info;    // width px, height px, px per point, blob count
    float4 accent;  // rgb, intensity
    float4 light;   // two moving lights behind the glass (points)
    float4 blobs[8];// centre x, y, radius x, y (points, y down)
};

static float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

static float sdEllipse(float2 p, float2 r) {
    float k0 = length(p / r);
    float k1 = length(p / (r * r));
    return k0 * (k0 - 1.0) / max(k1, 1e-5);
}

static float field(float2 p, constant OrbU& u) {
    int n = int(u.info.w);
    float d = 1e4;
    for (int i = 0; i < n; i++) {
        float4 b = u.blobs[i];
        if (max(b.z, b.w) < 0.5) continue;
        d = smin(d, sdEllipse(p - b.xy, max(b.zw, float2(0.5))), 36.0);
    }
    return d;
}

// What the glass "sees": a dark room with two soft lights drifting behind it.
static float3 env(float2 q, float3 acc, float4 L) {
    float3 c = float3(0.010, 0.013, 0.020) + acc * 0.03;
    float2 a = q - L.xy;
    c += acc * 0.42 * exp(-dot(a, a) / (2.0 * 130.0 * 130.0));
    float2 b = q - L.zw;
    c += float3(1.0, 0.98, 0.96) * 0.22 * exp(-dot(b, b) / (2.0 * 50.0 * 50.0));
    c += float3(0.85, 0.92, 1.0) * 0.09 * smoothstep(150.0, -230.0, q.y);
    return c;
}

fragment float4 orb_fragment(VOut in [[stage_in]], constant OrbU& u [[buffer(0)]]) {
    float2 size = u.info.xy;
    float scale = u.info.z;
    float2 p = (in.uv * size - size * 0.5) / scale;
    float3 acc = u.accent.rgb;
    float intensity = u.accent.w;
    float aa = 0.9 / scale;

    float d = field(p, u);
    float ds = field(p - float2(0.0, 18.0), u);
    float shadow = 0.34 * exp(-max(ds, 0.0) / 26.0);
    float3 glow = acc * 0.13 * exp(-max(d, 0.0) / 46.0);

    float cover = smoothstep(aa, -aa, d);
    float3 rgb = glow * (1.0 - cover);
    float alpha = shadow * (1.0 - cover);

    if (d < aa) {
        float e = 0.6;
        float2 g = float2(field(p + float2(e, 0.0), u) - field(p - float2(e, 0.0), u),
                          field(p + float2(0.0, e), u) - field(p - float2(0.0, e), u));
        g /= max(length(g), 1e-4);

        // A rounded bevel: flat in the middle, curving away at the rim.
        float w = 26.0;
        float depth = clamp(-d / w, 0.0, 1.0);
        float h = sqrt(max(1.0 - (1.0 - depth) * (1.0 - depth), 0.0));
        float tilt = (1.0 - depth) / max(h, 0.14);
        float3 n = normalize(float3(g * tilt * 0.9, 1.0));

        // Refraction: magnify the middle a little, bend hard at the rim, split colours slightly.
        float2 base = p * 0.8;
        float2 off = n.xy * 48.0;
        float3 col;
        col.r = env(base - off * 0.90, acc, u.light).r;
        col.g = env(base - off * 1.00, acc, u.light).g;
        col.b = env(base - off * 1.12, acc, u.light).b;
        col = col * 1.0 + acc * 0.015;

        float3 Ld = normalize(float3(-0.45, -0.75, 0.9));
        float spec = pow(max(dot(n, normalize(Ld + float3(0.0, 0.0, 1.0))), 0.0), 110.0);
        float fres = pow(1.0 - n.z, 2.6);
        float facing = 0.5 + 0.5 * dot(-g, normalize(float2(-0.5, -0.86)));

        col += float3(1.0) * spec * 0.85;
        col += mix(float3(1.0), acc, 0.55) * fres * (0.22 + 0.62 * facing);
        float rim = exp(-abs(d + 1.1) / 1.0);
        col += float3(1.0) * rim * (0.08 + 0.55 * facing * facing);
        col *= 1.0 - 0.25 * fres * (1.0 - facing);
        col = col / (1.0 + col * 0.18);

        float a = cover * 0.9;
        rgb = col * a + rgb * (1.0 - a);
        alpha = a + alpha * (1.0 - a);
    }
    return float4(rgb, alpha) * intensity;
}
"""#

/// How the glass moves for each kind of step. Targets are where each drop wants to be;
/// springs decide how it gets there.
enum OrbChoreography: Equatable {
    case farFocus, blink, palming, breathe(BreathPattern), figure

    init(_ visual: ExerciseVisual) {
        switch visual {
        case .farFocus: self = .farFocus
        case .blink: self = .blink
        case .palming: self = .palming
        case .breathe(let p): self = .breathe(p)
        case .figure: self = .figure
        }
    }

    /// Spring response (seconds) and damping ratio.
    var spring: (response: Double, damping: Double) {
        switch self {
        case .blink: return (0.42, 0.78)
        case .breathe: return (0.9, 1.0)
        default: return (1.25, 0.86)
        }
    }

    var intensity: Float { self == .palming ? 0.7 : 1 }

    /// `t`: seconds since the stage appeared. `now`: wall-clock seconds (keeps breathing in step with its label).
    /// Each drop has a key; when it changes, the drop is reborn invisibly at its new spot.
    func targets(t: Double, now: Double) -> [(SIMD4<Float>, Int)] {
        func blob(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double? = nil, key: Int = 0) -> (SIMD4<Float>, Int) {
            (SIMD4(Float(x), Float(y), Float(max(0, rx)), Float(max(0, ry ?? rx))), key)
        }
        switch self {
        case .farFocus:
            // A calm drop. Every few seconds a droplet buds off and drifts into the distance,
            // shrinking as it goes: an invitation to look far away.
            var out = [blob(0, 0, 82 + 3 * sin(t * 0.8))]
            let cycle = 7.5
            for i in 0..<2 {
                let raw = t / cycle - 0.12 + Double(i) * 0.5
                guard raw > 0 else { out.append(blob(0, 0, 0, key: -1)); continue }
                let n = floor(raw), p = raw - n
                let angle = [-0.55, 2.55, -2.3, 0.75, -1.2, 3.4][Int(n * 2 + Double(i)) % 6]
                let dist = 38 + 200 * pow(p, 1.35)
                let r = 34 * pow(1 - p, 0.85)
                out.append(blob(cos(angle) * dist, sin(angle) * dist, r, key: Int(n)))
            }
            return out
        case .blink:
            let c = t.truncatingRemainder(dividingBy: 4.6)
            let closed = c > 3.0 && c < 3.38
            return [blob(0, 0, closed ? 104 : 96, closed ? 7 : 96)]
        case .palming:
            let p = 0.5 - 0.5 * cos(t / 10 * 2 * .pi)
            return [blob(0, 0, 82 + 16 * p)]
        case .breathe(let pattern):
            // Inhale: the droplets are drawn into one swelling drop. Exhale: it lets them go.
            let level = BreathState(pattern: pattern, t: now).level
            var out = [blob(0, 0, 58 + 56 * level)]
            for i in 0..<5 {
                let a = Double(i) * 2 * .pi / 5 + t * 0.04 - .pi / 2
                let dist = 36 + 160 * pow(1 - level, 1.2)
                out.append(blob(cos(a) * dist, sin(a) * dist, 17 - 5 * level))
            }
            return out
        case .figure:
            var out = [blob(0, 0, 106 + 3 * sin(t * 0.5))]
            for i in 0..<2 {
                let a = t * 0.11 + Double(i) * .pi + 0.7
                let dist = 172 + 10 * sin(t * 0.4 + Double(i) * 2)
                out.append(blob(cos(a) * dist, sin(a) * dist, 15))
            }
            return out
        }
    }
}

@MainActor
final class OrbRenderer: NSObject, MTKViewDelegate {
    private static var cachedPipeline: MTLRenderPipelineState?
    private static func pipeline(_ device: MTLDevice) -> MTLRenderPipelineState? {
        if let cachedPipeline { return cachedPipeline }
        do {
            let lib = try device.makeLibrary(source: orbShaderSource, options: nil)
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = lib.makeFunction(name: "orb_vertex")
            desc.fragmentFunction = lib.makeFunction(name: "orb_fragment")
            desc.colorAttachments[0].pixelFormat = .bgra8Unorm
            cachedPipeline = try device.makeRenderPipelineState(descriptor: desc)
        } catch {
            FileHandle.standardError.write("Orb shader failed: \(error)\n".data(using: .utf8)!)
        }
        return cachedPipeline
    }

    var choreography: OrbChoreography = .farFocus
    var accent: SIMD3<Float> = [0.42, 0.86, 0.84]
    var reduceMotion = false

    private let queue: MTLCommandQueue?
    private let pipe: MTLRenderPipelineState?
    private let born = CACurrentMediaTime()
    private var last = CACurrentMediaTime()
    private var pos: [SIMD4<Float>] = []
    private var vel: [SIMD4<Float>] = []
    private var keys: [Int] = []
    private var intensity: Float = 0

    override init() {
        let device = SceneRenderer.device
        queue = device?.makeCommandQueue()
        pipe = device.flatMap { Self.pipeline($0) }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    private func step() {
        let nowT = CACurrentMediaTime()
        let dt = Float(min(max(nowT - last, 0), 1.0 / 30))
        last = nowT
        let t = reduceMotion ? 2.0 : nowT - born
        let wall = reduceMotion ? 0 : Date().timeIntervalSinceReferenceDate
        let targets = choreography.targets(t: t, now: wall)

        if pos.count != targets.count {
            // First frame (or a new shape): every drop starts as a point and grows on its spring.
            pos = targets.map { SIMD4($0.0.x, $0.0.y, 0, 0) }
            vel = Array(repeating: .zero, count: targets.count)
            keys = targets.map(\.1)
        }
        let (response, damping) = choreography.spring
        let k = Float(pow(2 * .pi / response, 2))
        let c = Float(2 * damping) * k.squareRoot()
        for i in targets.indices {
            let target = targets[i].0
            if keys[i] != targets[i].1 {
                keys[i] = targets[i].1
                pos[i] = SIMD4(target.x, target.y, 0, 0)
                vel[i] = .zero
            }
            for _ in 0..<2 {
                let h = dt / 2
                vel[i] += (-(k * (pos[i] - target)) - c * vel[i]) * h
                pos[i] += vel[i] * h
            }
            pos[i].z = max(0, pos[i].z)
            pos[i].w = max(0, pos[i].w)
        }
        intensity += (choreography.intensity - intensity) * min(1, dt * 2.2)
    }

    func draw(in view: MTKView) {
        step()
        guard let pipe, let queue, let pass = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let cmd = queue.makeCommandBuffer(),
              let enc = cmd.makeRenderCommandEncoder(descriptor: pass) else { return }
        let size = view.drawableSize
        let scale = Float(size.width / max(view.bounds.width, 1))
        let t = Float(CACurrentMediaTime() - born)
        var u: [SIMD4<Float>] = [
            [Float(size.width), Float(size.height), scale, Float(min(pos.count, 8))],
            SIMD4(accent, intensity),
            [70 * cos(t * 0.21) - 20, 50 * sin(t * 0.17) + 30, -60 * sin(t * 0.13) - 40, -45 * cos(t * 0.19) - 60],
        ]
        for i in 0..<8 { u.append(i < pos.count ? pos[i] : .zero) }
        enc.setRenderPipelineState(pipe)
        enc.setFragmentBytes(&u, length: MemoryLayout<SIMD4<Float>>.stride * u.count, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
        cmd.present(drawable)
        cmd.commit()
    }
}

struct GlassOrb: NSViewRepresentable {
    let choreography: OrbChoreography
    let accent: Color
    var reduceMotion = false

    func makeCoordinator() -> OrbRenderer { OrbRenderer() }

    func makeNSView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: SceneRenderer.device)
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.preferredFramesPerSecond = 60
        view.framebufferOnly = true
        view.wantsLayer = true
        view.layer?.isOpaque = false
        view.layer?.backgroundColor = .clear
        view.delegate = context.coordinator
        apply(to: context.coordinator)
        return view
    }

    func updateNSView(_ view: MTKView, context: Context) { apply(to: context.coordinator) }

    private func apply(to r: OrbRenderer) {
        r.choreography = choreography
        r.reduceMotion = reduceMotion
        let c = NSColor(accent).usingColorSpace(.sRGB) ?? .white
        r.accent = [Float(c.redComponent), Float(c.greenComponent), Float(c.blueComponent)]
    }
}
