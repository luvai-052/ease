import AppKit

/// Development aid: EASE_SNAPSHOT=/some/dir saves images of Ease's own break window a few moments
/// into a demo break, so the design can be checked without screen-recording access.
@MainActor
enum Snapshot {
    static let directory = ProcessInfo.processInfo.environment["EASE_SNAPSHOT"]

    private typealias CreateImage = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
    private static let createImage: CreateImage? = {
        guard let h = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_NOW),
              let sym = dlsym(h, "CGWindowListCreateImage") else { return nil }
        return unsafeBitCast(sym, to: CreateImage.self)
    }()

    static func schedule(label: String, at times: [Double]) {
        guard let directory else { return }
        for t in times {
            DispatchQueue.main.asyncAfter(deadline: .now() + t) {
                guard let id = windowNumberProvider?(), let make = createImage,
                      let image = make(.null, 8 /* including window */, UInt32(id), 1 /* ignore framing */)?.takeRetainedValue()
                else { return }
                let rep = NSBitmapImageRep(cgImage: image)
                let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.82])
                try? data?.write(to: URL(fileURLWithPath: "\(directory)/\(label)_\(String(format: "%04.1f", t)).jpg"))
            }
        }
    }

    static var windowNumberProvider: (() -> Int?)?
}
