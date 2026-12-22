import AppKit
// Schneidet das App-Icon aus Logo.webp aus und stellt die abgerundeten Ecken frei.
let src = NSBitmapImageRep(data: try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2])))!
let k = CGFloat(src.pixelsWide) / 1344
let crop = CGRect(x: 461 * k, y: 105 * k, width: 422 * k, height: 421 * k)
let part = src.cgImage!.cropping(to: crop)!
func draw(_ px: Int) -> Data {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let g = NSGraphicsContext(bitmapImageRep: r)!.cgContext, f = CGFloat(px) / 1024
    let box = CGRect(x: 100 * f, y: 100 * f, width: 824 * f, height: 824 * f)
    let shape = CGPath(roundedRect: box, cornerWidth: 205 * f, cornerHeight: 205 * f, transform: nil)
    g.interpolationQuality = .high
    g.saveGState(); g.setShadow(offset: CGSize(width: 0, height: -10 * f), blur: 24 * f, color: CGColor(gray: 0, alpha: 0.35))
    g.setFillColor(CGColor(gray: 0.65, alpha: 1)); g.addPath(shape); g.fillPath(); g.restoreGState()
    g.addPath(shape); g.clip(); g.draw(part, in: box)
    return r.representation(using: .png, properties: [:])!
}
let dir = CommandLine.arguments[1]
try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
for s in [16, 32, 128, 256, 512] { try draw(s).write(to: URL(fileURLWithPath: "\(dir)/icon_\(s)x\(s).png")); try draw(s * 2).write(to: URL(fileURLWithPath: "\(dir)/icon_\(s)x\(s)@2x.png")) }
