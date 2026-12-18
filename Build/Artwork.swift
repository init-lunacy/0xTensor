import AppKit

func color(_ rgb: Int, alpha: CGFloat = 1) -> NSColor {
    NSColor(
        srgbRed: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
        blue: CGFloat(rgb & 255) / 255, alpha: alpha)
}
func render(size: Int, icon: Bool) -> Data {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let c = NSGraphicsContext.current!.cgContext
    c.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
    c.translateBy(x: 512, y: 512)
    if icon {
        let shape = NSBezierPath(
            roundedRect: NSRect(x: -410, y: -410, width: 820, height: 820), xRadius: 192, yRadius: 192)
        c.saveGState()
        c.setShadow(
            offset: CGSize(width: 0, height: -15), blur: 26, color: color(0x17104b, alpha: 0.28).cgColor)
        color(0x181534).setFill()
        shape.fill()
        c.restoreGState()
        NSGradient(colors: [color(0x433994), color(0x181638), color(0x0d112c)])!.draw(
            in: shape, angle: -64)
        color(0xffffff, alpha: 0.25).setStroke()
        shape.lineWidth = 3
        shape.stroke()
        c.scaleBy(x: 0.70, y: 0.70)
    }
    let hues = [
        0x7362ff, 0x4945ed, 0x285ffe, 0x21bce5, 0x4585fd, 0x7042ed, 0xbc55f3, 0xee68d5, 0xaf5dfb,
        0x856aff,
    ]
    let path = NSBezierPath()
    path.move(to: .init(x: 20, y: 118))
    path.curve(
        to: .init(x: 98, y: 468), controlPoint1: .init(x: 155, y: 188),
        controlPoint2: .init(x: 240, y: 384))
    path.curve(
        to: .init(x: -95, y: 320), controlPoint1: .init(x: 10, y: 525),
        controlPoint2: .init(x: -119, y: 425))
    path.curve(
        to: .init(x: 20, y: 118), controlPoint1: .init(x: -73, y: 242),
        controlPoint2: .init(x: 8, y: 193))
    path.close()
    for i in 0..<10 {
        c.saveGState()
        c.rotate(by: CGFloat(i) * CGFloat.pi / 5)
        let base = color(hues[i])
        let tip = base.blended(withFraction: icon ? 0.46 : 0.25, of: .white)!
        let inner = base.blended(withFraction: 0.55, of: color(0x3d16be))!
        NSGradient(colors: [inner, base, tip])!.draw(in: path, angle: 71)
        color(0xffffff, alpha: 0.34).setStroke()
        path.lineWidth = 4
        path.stroke()
        c.restoreGState()
    }
    let symbol = NSBezierPath()
    symbol.lineWidth = 43
    symbol.lineCapStyle = .round
    symbol.move(to: .init(x: 0, y: -71))
    symbol.line(to: .init(x: 0, y: 71))
    symbol.move(to: .init(x: -71, y: 0))
    symbol.line(to: .init(x: 71, y: 0))
    (icon ? NSColor.white : color(0x7960fc)).setStroke()
    symbol.stroke()
    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using: .png, properties: [:])!
}
try render(size: 512, icon: false).write(to: URL(filePath: "Resources/Bloom.png"))
try FileManager.default.createDirectory(atPath: ".build/Max.iconset", withIntermediateDirectories: true)
for n in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let suffix = scale == 2 ? "@2x" : ""
        try render(size: n * scale, icon: true).write(
            to: URL(filePath: ".build/Max.iconset/icon_\(n)x\(n)\(suffix).png"))
    }
}
