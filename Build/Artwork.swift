import AppKit
import ImageIO

// Build with the exact plate used by the application. See Build/bundle.zsh.

func color(_ rgb: Int, alpha: CGFloat = 1) -> NSColor {
    NSColor(
        srgbRed: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
        blue: CGFloat(rgb & 255) / 255, alpha: alpha)
}
func render(size: Int, icon: Bool, turn: Double = 0, phone: Bool = false) -> Data {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: phone ? 3 : 4,
        hasAlpha: !phone, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: phone ? 32 : 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let c = NSGraphicsContext.current!.cgContext
    c.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
    c.translateBy(x: 512, y: 512)
    if phone {
        NSGradient(colors: [color(0x39364e), color(0x191923), color(0x0e0e14)])!.draw(
            in: NSRect(x: -512, y: -512, width: 1024, height: 1024), angle: -64)
    } else if icon {
        let shape = NSBezierPath(
            roundedRect: NSRect(x: -410, y: -410, width: 820, height: 820), xRadius: 192, yRadius: 192)
        c.saveGState()
        c.setShadow(
            offset: CGSize(width: 0, height: -15), blur: 26, color: color(0x17104b, alpha: 0.28).cgColor)
        color(0x181534).setFill()
        shape.fill()
        c.restoreGState()
        NSGradient(colors: [color(0x39364e), color(0x191923), color(0x0e0e14)])!.draw(
            in: shape, angle: -64)
        color(0xffffff, alpha: 0.25).setStroke()
        shape.lineWidth = 3
        shape.stroke()
    }

    let diameter = icon ? 648.0 : 966.0
    let pixels = diameter * CGFloat(size) / 1024
    let plate = BloomPlate.at(pixels)
    let scale = diameter / (2 * BloomPlate.radius)
    c.scaleBy(x: scale, y: -scale)
    let path = NSBezierPath(cgPath: plate.outline.cgPath)
    let fold = NSBezierPath(cgPath: plate.fold.cgPath)
    let pitch = BloomPlate.pitch
    for i in BloomPlate.indices {
        c.saveGState()
        let theta = BloomPlate.angle(i)
        let angle = theta + turn * pitch
        c.rotate(by: angle)
        c.concatenate(BloomPlate.hinge(index: i, turn: turn, root: plate.root))
        let ivory = color(icon ? 0xf7f6ff : 0x514a8c)
        let iris = color(icon ? 0x9b8cff : 0x9286f5)
        let silvery = ivory.blended(withFraction: 0.42 + 0.28 * cos(angle), of: iris)!
        NSGradient(colors: [silvery, ivory])!.draw(in: path, angle: 64)
        if pixels >= 64 {
            let shadow = color(icon ? 0x201846 : 0x211552)
            if pixels >= 150 {
                c.saveGState()
                path.addClip()
                c.setFillColor(shadow.withAlphaComponent(0.44).cgColor)
                c.addPath(BloomPlate.screen.cgPath)
                c.fillPath()
                c.restoreGState()
            }
            shadow.withAlphaComponent(0.65).setStroke()
            fold.lineWidth = 0.85
            fold.stroke()
            ivory.withAlphaComponent(0.8).setStroke()
            path.lineWidth = 0.54
            path.stroke()
        }
        c.restoreGState()
    }
    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using: .png, properties: [:])!
}
@main enum Artwork {
    static func main() throws {
        if CommandLine.arguments.contains("--iphone") {
            try render(size: 1024, icon: true, phone: true).write(
                to: URL(filePath: "iPhone/Assets.xcassets/AppIcon.appiconset/Bloom.png"))
            return
        }
        if CommandLine.arguments.contains("--motion") {
            let url = URL(filePath: "Docs/Media/bloom.gif")
            let frames = 60
            let gif = CGImageDestinationCreateWithURL(url as CFURL, "com.compuserve.gif" as CFString, frames, nil)!
            let settings = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]]
            CGImageDestinationSetProperties(gif, settings as CFDictionary)
            for frame in 0..<frames {
                let progress = min(1, Double(frame) / 35)
                let turn = (1 - cos(progress * .pi)) / 2
                let bitmap = NSBitmapImageRep(data: render(size: 222, icon: false, turn: turn))!
                let metadata = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.05]]
                CGImageDestinationAddImage(gif, bitmap.cgImage!, metadata as CFDictionary)
            }
            guard CGImageDestinationFinalize(gif) else { throw CocoaError(.fileWriteUnknown) }
            return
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
    }
}
