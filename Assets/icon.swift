// Draws the app icon. Run from the project folder: swift Assets/icon.swift && iconutil -c icns build/Rollcall.iconset -o Assets/Rollcall.icns
import AppKit

func rgb(_ hex: Int, _ a: Double = 1) -> CGColor {
    CGColor(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: a)
}
func icon(_ px: Int) -> Data {
    let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x: Double(px) / 1024, y: Double(px) / 1024)
    func shape(_ r: CGRect, _ radius: Double) -> CGPath { CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil) }
    c.addPath(shape(CGRect(x: 100, y: 100, width: 824, height: 824), 185)); c.setFillColor(rgb(0x0F5E4C)); c.fillPath()
    // Three machines: two answering calmly, one that needs a look.
    for (i, (fill, color)) in [(0.42, 0xFFFFFF), (0.80, 0xFF9F2E), (0.24, 0xFFFFFF)].enumerated() {
        let box = CGRect(x: 257 + Double(i) * 190, y: 272, width: 130, height: 480), path = shape(box, 40)
        c.saveGState(); c.addPath(path); c.clip()
        c.setFillColor(rgb(0xFFFFFF, 0.2)); c.fill(box)
        c.setFillColor(rgb(color)); c.fill(CGRect(x: box.minX, y: box.minY, width: box.width, height: box.height * fill))
        c.restoreGState()
    }
    return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
}
let folder = URL(fileURLWithPath: "build/Rollcall.iconset")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for s in [16, 32, 128, 256, 512] {
    try icon(s).write(to: folder.appendingPathComponent("icon_\(s)x\(s).png"))
    try icon(s * 2).write(to: folder.appendingPathComponent("icon_\(s)x\(s)@2x.png"))
}
