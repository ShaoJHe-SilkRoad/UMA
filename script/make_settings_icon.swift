// Draws Assets/SettingsIcon.icns: AUV's ruler and red tassel as three sliders.
// Usage: swift script/make_settings_icon.swift <out.iconset>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
let navy = CGColor(srgbRed: 0.008, green: 0.137, blue: 0.396, alpha: 1), cream = CGColor(srgbRed: 1, green: 0.965, blue: 0.914, alpha: 1)
let red = CGColor(srgbRed: 0.93, green: 0.17, blue: 0.13, alpha: 1)

func draw(_ side: Int) -> CGImage {
    let c = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x: CGFloat(side) / 512, y: CGFloat(side) / 512)
    c.setFillColor(navy)
    c.fill(CGRect(x: 0, y: 0, width: 512, height: 512))
    for (y, knob, isRed) in [(CGFloat(366), CGFloat(330), false), (256, 182, true), (146, 290, false)] {
        c.setFillColor(cream)
        c.addPath(CGPath(roundedRect: CGRect(x: 96, y: y - 19, width: 320, height: 38), cornerWidth: 19, cornerHeight: 19, transform: nil))
        c.fillPath()
        c.setFillColor(navy)
        c.fillEllipse(in: CGRect(x: knob - 50, y: y - 50, width: 100, height: 100))
        c.setFillColor(isRed ? red : cream)
        c.fillEllipse(in: CGRect(x: knob - 37, y: y - 37, width: 74, height: 74))
    }
    return c.makeImage()!
}
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let png = NSBitmapImageRep(cgImage: draw(base * scale)).representation(using: .png, properties: [:])!
        try png.write(to: out.appendingPathComponent("icon_\(base)x\(base)\(scale == 2 ? "@2x" : "").png"))
    }
}
