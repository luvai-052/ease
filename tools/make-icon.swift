// Renders Ease's app icon with the same liquid-glass shader the break screen uses.
// Usage: swift tools/make-icon.swift <out.png>
import AppKit
import Metal

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let swiftSrc = try! String(contentsOf: root.appendingPathComponent("Sources/Ease/GlassOrb.swift"), encoding: .utf8)
let shader = String(swiftSrc.components(separatedBy: "#\"\"\"")[1].components(separatedBy: "\"\"\"#")[0])

let S = 1024
let scale: Float = 2.0                       // px per point
let mint = SIMD3<Float>(0.42, 0.86, 0.84)

// --- Glass layer ---------------------------------------------------------------
let dev = MTLCreateSystemDefaultDevice()!
let lib = try! dev.makeLibrary(source: shader, options: nil)
let pd = MTLRenderPipelineDescriptor()
pd.vertexFunction = lib.makeFunction(name: "orb_vertex")
pd.fragmentFunction = lib.makeFunction(name: "orb_fragment")
pd.colorAttachments[0].pixelFormat = .rgba8Unorm
let pipe = try! dev.makeRenderPipelineState(descriptor: pd)

let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: S, height: S, mipmapped: false)
td.usage = [.renderTarget]; td.storageMode = .shared
let tex = dev.makeTexture(descriptor: td)!

// Points, origin at centre, y down. A main drop with a droplet budding up and right.
var u: [SIMD4<Float>] = [
    SIMD4(Float(S), Float(S), scale, 2),
    SIMD4(mint.x * 1.7, mint.y * 1.7, mint.z * 1.7, 1),
    SIMD4(40, 70, -70, -95),               // accent pool, white light
    SIMD4(-18, 20, 120, 120),              // main drop
    SIMD4(100, -96, 42, 42),               // budding droplet
]
while u.count < 11 { u.append(.zero) }

let rp = MTLRenderPassDescriptor()
rp.colorAttachments[0].texture = tex
rp.colorAttachments[0].loadAction = .clear
rp.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
rp.colorAttachments[0].storeAction = .store
let q = dev.makeCommandQueue()!
let cb = q.makeCommandBuffer()!
let enc = cb.makeRenderCommandEncoder(descriptor: rp)!
enc.setRenderPipelineState(pipe)
enc.setFragmentBytes(&u, length: MemoryLayout<SIMD4<Float>>.stride * u.count, index: 0)
enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
enc.endEncoding(); cb.commit(); cb.waitUntilCompleted()

var bytes = [UInt8](repeating: 0, count: S * S * 4)
tex.getBytes(&bytes, bytesPerRow: S * 4, from: MTLRegionMake2D(0, 0, S, S), mipmapLevel: 0)
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let glass = CGImage(width: S, height: S, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: S * 4, space: cs,
                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                    provider: CGDataProvider(data: Data(bytes) as CFData)!, decode: nil, shouldInterpolate: true,
                    intent: .defaultIntent)!

// --- Tile ----------------------------------------------------------------------
let ctx = CGContext(data: nil, width: S, height: S, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let inset: CGFloat = 100, side = CGFloat(S) - 2 * inset

// Superellipse (squircle) matching the macOS icon shape.
func squircle(_ r: CGRect, n: CGFloat = 4.2) -> CGPath {
    let p = CGMutablePath()
    let a = r.width / 2, b = r.height / 2, cx = r.midX, cy = r.midY
    for i in 0...720 {
        let t = CGFloat(i) / 720 * 2 * .pi
        let c = cos(t), s = sin(t)
        let x = cx + a * (c < 0 ? -1 : 1) * pow(abs(c), 2 / n)
        let y = cy + b * (s < 0 ? -1 : 1) * pow(abs(s), 2 / n)
        i == 0 ? p.move(to: CGPoint(x: x, y: y)) : p.addLine(to: CGPoint(x: x, y: y))
    }
    p.closeSubpath()
    return p
}
let tile = CGRect(x: inset, y: inset, width: side, height: side)
let shape = squircle(tile)

// Soft drop shadow under the tile (inside the 1024 canvas margin).
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: CGColor(gray: 0, alpha: 0.45))
ctx.addPath(shape); ctx.setFillColor(CGColor(gray: 0.02, alpha: 1)); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(shape); ctx.clip()
func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
// Midnight: a deep blue sky that falls to near-black.
let sky = CGGradient(colorsSpace: cs, colors: [c(0.09, 0.17, 0.27), c(0.035, 0.06, 0.11), c(0.01, 0.015, 0.03)] as CFArray,
                     locations: [0, 0.55, 1])!
ctx.drawLinearGradient(sky, start: CGPoint(x: 512, y: tile.maxY), end: CGPoint(x: 512, y: tile.minY), options: [])
// A faint far horizon glow, upper right, where the droplet is heading.
let haze = CGGradient(colorsSpace: cs, colors: [c(0.42, 0.86, 0.84, 0.30), c(0.42, 0.86, 0.84, 0)] as CFArray, locations: [0, 1])!
ctx.drawRadialGradient(haze, startCenter: CGPoint(x: 760, y: 760), startRadius: 0,
                       endCenter: CGPoint(x: 760, y: 760), endRadius: 420, options: [])
// Mint pool low behind the drop so the glass has something to bend.
let pool = CGGradient(colorsSpace: cs, colors: [c(0.30, 0.75, 0.74, 0.32), c(0.30, 0.75, 0.74, 0)] as CFArray, locations: [0, 1])!
ctx.drawRadialGradient(pool, startCenter: CGPoint(x: 470, y: 400), startRadius: 0,
                       endCenter: CGPoint(x: 470, y: 400), endRadius: 340, options: [])
ctx.draw(glass, in: CGRect(x: 0, y: 0, width: S, height: S))
ctx.restoreGState()

// A hairline rim on the tile, brighter at the top, like Liquid Glass icons.
ctx.saveGState()
ctx.addPath(shape); ctx.setLineWidth(3); ctx.replacePathWithStrokedPath(); ctx.clip()
let rim = CGGradient(colorsSpace: cs, colors: [c(1, 1, 1, 0.30), c(1, 1, 1, 0.04), c(1, 1, 1, 0.10)] as CFArray, locations: [0, 0.6, 1])!
ctx.drawLinearGradient(rim, start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.minY), options: [])
ctx.restoreGState()

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.png")
let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: out)
print("Wrote \(out.path)")
