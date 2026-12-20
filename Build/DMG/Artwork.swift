// Reproducible native typography, existing flower artwork, no downloaded fonts.
import AppKit

let root = URL(fileURLWithPath: CommandLine.arguments[1])
let output = URL(fileURLWithPath: CommandLine.arguments[2])
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255,
            green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}
let bloom = NSImage(contentsOf: root.appendingPathComponent("Resources/Bloom.png"))!
let appIcon = NSImage(contentsOf: root.appendingPathComponent("Resources/Max.icns"))!
let folderIcon = NSImage(contentsOfFile: "/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/ApplicationsFolderIcon.icns")!
func render(scale: Int, preview: Bool) throws {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 800 * scale,
        pixelsHigh: 520 * scale, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    bitmap.size = NSSize(width: 800, height: 520)
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    let cg = context.cgContext
    cg.translateBy(x: 0, y: 520)
    cg.scaleBy(x: 1, y: -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
    let canvas = NSBezierPath(rect: NSRect(x: 0, y: 0, width: 800, height: 520))
    NSGradient(colors: [color(0xfaf8ff), color(0xeee9fc), color(0xe4eafa)])!.draw(in: canvas, angle: 32)
    // The original ten-petal bloom floats out of the edge, leaving the install path quiet.
    bloom.draw(in: NSRect(x: 534, y: -111, width: 380, height: 380),
        from: .zero, operation: .sourceOver, fraction: 0.17, respectFlipped: true, hints: nil)
    func text(_ value: String, _ x: CGFloat, _ y: CGFloat, _ font: NSFont, _ ink: NSColor) {
        (value as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [.font: font, .foregroundColor: ink])
    }
    text("0xTensor", 54, 37, .systemFont(ofSize: 19, weight: .semibold), color(0x302643))
    text("Bring intelligence home.", 52, 92, .systemFont(ofSize: 39, weight: .semibold), color(0x271f3d))
    text("Drag 0xTensor into Applications to begin.", 54, 151,
         .systemFont(ofSize: 17, weight: .regular), color(0x655b79))
    for x: CGFloat in [220, 580] {
        let well = NSBezierPath(ovalIn: NSRect(x: x - 84, y: 232, width: 168, height: 168))
        color(0xffffff, 0.48).setFill(); well.fill()
        color(0xffffff, 0.9).setStroke(); well.lineWidth = 1; well.stroke()
    }
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 363, y: 316)); arrow.line(to: NSPoint(x: 435, y: 316))
    arrow.move(to: NSPoint(x: 422, y: 303)); arrow.line(to: NSPoint(x: 435, y: 316))
    arrow.line(to: NSPoint(x: 422, y: 329))
    arrow.lineWidth = 2.5; arrow.lineCapStyle = .round; arrow.lineJoinStyle = .round
    color(0x8e79bd).setStroke(); arrow.stroke()
    let line = NSBezierPath(); line.move(to: NSPoint(x: 54, y: 451)); line.line(to: NSPoint(x: 746, y: 451))
    color(0x72668d, 0.17).setStroke(); line.lineWidth = 1; line.stroke()
    text("APPLE SILICON  /  macOS 26+", 54, 475,
         .monospacedSystemFont(ofSize: 10, weight: .medium), color(0x6c607d))
    text("Then open 0xTensor from Applications.", 520, 474, .systemFont(ofSize: 11), color(0x6c607d))
    if preview {
        for (image, x, label) in [(appIcon, CGFloat(220), "0xTensor"), (folderIcon, CGFloat(580), "Applications")] {
            image.draw(in: NSRect(x: x - 56, y: 260, width: 112, height: 112),
                from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 14), .foregroundColor: color(0x302643)]
            let size = (label as NSString).size(withAttributes: attrs)
            (label as NSString).draw(at: NSPoint(x: x - size.width / 2, y: 381), withAttributes: attrs)
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    let name = preview ? "layout-preview@2x.png" : "background\(scale == 2 ? "@2x" : "").png"
    try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(name))
}
try render(scale: 1, preview: false)
try render(scale: 2, preview: false)
try render(scale: 2, preview: true)
