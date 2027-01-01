import IOSurface
import SwiftUI

/// A picture the screen shows from the very memory it was drawn to. Any
/// other one the system copies first and keeps both: a figure of several
/// moments then takes its room twice.
enum AUVThemeOneCopy {
    /// Only its address counts.
    nonisolated(unsafe) private static var key: UInt8 = 0
    /// Below this a copy costs less than a surface of its own.
    static let least = 128 * 128
    private static let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

    static func image(_ image: CGImage) -> CGImage { image.width * image.height >= least ? always(image) : image }

    /// Also a small one.
    static func always(_ image: CGImage) -> CGImage {
        let width = image.width, height = image.height
        guard surface(image) == nil, let space = CGColorSpace(name: CGColorSpace.sRGB), let surface = surface(width, height) else { return image }
        surface.lock(options: [], seed: nil)
        defer { surface.unlock(options: [], seed: nil) }
        memset(surface.baseAddress, 0, surface.allocationSize)
        guard let context = CGContext(data: surface.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: surface.bytesPerRow, space: space, bitmapInfo: info) else { return image }
        context.setBlendMode(.copy)
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        context.flush()
        return Self.image(over: surface) ?? image
    }

    /// An empty one in the colours AUV draws in.
    static func surface(_ width: Int, _ height: Int) -> IOSurface? {
        guard let surface = IOSurface(properties: [.width: width, .height: height, .bytesPerElement: 4, .pixelFormat: 0x4247_5241 as UInt32]) else { return nil }
        // Without it the colours would be taken for the screen's own.
        if let list = CGColorSpace(name: CGColorSpace.sRGB)?.copyPropertyList() { surface.setAttachment(list, forKey: kIOSurfaceColorSpace as String) }
        #if DEBUG
        lock.withLock { all.add(surface) }
        #endif
        return surface
    }

    #if DEBUG
    private static let lock = NSLock()
    nonisolated(unsafe) private static let all = NSHashTable<IOSurface>.weakObjects()
    /// Every one that is still there.
    static var census: String {
        lock.withLock { Dictionary(grouping: all.allObjects) { "\($0.width)x\($0.height)" }.map { ($0.key, $0.value.count, $0.value.reduce(0) { $0 + $1.allocationSize }) } }
            .sorted { $0.2 > $1.2 }.map { "\($0.0) x\($0.1) \($0.2 / 1024)K" }.joined(separator: ", ")
    }
    #endif

    /// The picture that lies in `surface`, which lives as long as it is shown
    /// or drawn from.
    static func image(over surface: IOSurface) -> CGImage? {
        let held = Unmanaged.passRetained(surface)
        guard let provider = CGDataProvider(dataInfo: held.toOpaque(), data: surface.baseAddress, size: surface.bytesPerRow * surface.height, releaseData: { info, _, _ in
            if let info { Unmanaged<IOSurface>.fromOpaque(info).release() }
        }) else { held.release(); return nil }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let made = CGImage(width: surface.width, height: surface.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: surface.bytesPerRow, space: space,
                                 bitmapInfo: CGBitmapInfo(rawValue: info), provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        objc_setAssociatedObject(made, &key, surface, .OBJC_ASSOCIATION_RETAIN)
        return made
    }

    static func surface(_ image: CGImage) -> IOSurface? { objc_getAssociatedObject(image, &key) as? IOSurface }

    /// For a layer.
    static func contents(_ image: CGImage) -> Any { surface(image) ?? image }
}

/// A picture at the size of its place. In a window it is shown from its own
/// memory; where a view is only drawn once, such as in a widget or a small
/// preview, SwiftUI draws it.
struct AUVThemeStill: View {
    let image: CGImage
    var isLive = true
    /// Every dot as it is.
    var isSharp = false
    /// Cut to fill its place instead of being stretched to it.
    var fills = false

    var body: some View {
        if isLive, AUVThemeOneCopy.surface(image) != nil {
            AUVThemeStillLayer(image: image, isSharp: isSharp, fills: fills)
        } else if fills {
            GeometryReader { room in
                Image(decorative: image, scale: 1).resizable().interpolation(isSharp ? .none : .high).scaledToFill().frame(width: room.size.width, height: room.size.height).clipped()
            }
        } else {
            Image(decorative: image, scale: 1).resizable().interpolation(isSharp ? .none : .high)
        }
    }
}

private struct AUVThemeStillLayer {
    let image: CGImage, isSharp, fills: Bool

    @MainActor func show(on layer: CALayer, _ shown: inout IOSurface?) {
        let surface = AUVThemeOneCopy.surface(image)
        guard shown == nil || shown !== surface else { return }
        shown = surface
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = surface
        layer.contentsGravity = fills ? .resizeAspectFill : .resize
        layer.masksToBounds = fills
        layer.magnificationFilter = isSharp ? .nearest : .linear
        layer.minificationFilter = .linear
        CATransaction.commit()
    }
}

#if os(macOS)
extension AUVThemeStillLayer: NSViewRepresentable {
    func makeNSView(context: Context) -> Host { Host() }
    func updateNSView(_ view: Host, context: Context) { if let layer = view.layer { show(on: layer, &view.shown) } }

    final class Host: NSView {
        var shown: IOSurface?
        override init(frame: NSRect) {
            super.init(frame: frame)
            layer = CALayer()
            wantsLayer = true
            // Its contents are set by hand.
            layerContentsRedrawPolicy = .never
            setAccessibilityElement(false)
        }
        required init?(coder: NSCoder) { nil }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
#else
extension AUVThemeStillLayer: UIViewRepresentable {
    func makeUIView(context: Context) -> Host { Host() }
    func updateUIView(_ view: Host, context: Context) { show(on: view.layer, &view.shown) }

    final class Host: UIView {
        var shown: IOSurface?
        override init(frame: CGRect) { super.init(frame: frame); isUserInteractionEnabled = false }
        required init?(coder: NSCoder) { nil }
    }
}
#endif

/// What a card says, over its character: each piece in its place.
struct AUVThemeWords: View {
    let sheets: [AUVThemeLayers.Sheet]

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(sheets.enumerated()), id: \.offset) { _, sheet in
                AUVThemeStill(image: sheet.image, isSharp: true).frame(width: sheet.box.width, height: sheet.box.height).offset(x: sheet.box.minX, y: sheet.box.minY)
            }
        }
        .allowsHitTesting(false)
    }
}
