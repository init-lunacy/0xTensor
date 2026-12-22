import AppKit
import SwiftMath

// One bounded local typesetting job. A malformed equation cannot take the chat down.
// Read through stdin so model output never appears in command arguments or files.
alarm(4)
let fonts = Bundle.main.bundleURL.appending(path: "SwiftMath_SwiftMath.bundle/mathFonts.bundle")
guard FileManager.default.fileExists(atPath: fonts.path) else { exit(1) }
let bytes = FileHandle.standardInput.readData(ofLength: 2049)
guard bytes.count <= 2048, let formula = String(data: bytes, encoding: .utf8),
      !formula.isEmpty else { exit(1) }
var renderer = MathImage(latex: formula, fontSize: 40, textColor: .black)
let (error, image, _) = renderer.asImage()
guard error == nil, let image, image.size.width > 0, image.size.height > 0,
      image.size.width <= 6000, image.size.height <= 1600,
      image.size.width * image.size.height <= 3_000_000,
      let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(ceil(image.size.width)),
          pixelsHigh: Int(ceil(image.size.height)), bitsPerSample: 8, samplesPerPixel: 4,
          hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
      let context = NSGraphicsContext(bitmapImageRep: rep) else { exit(1) }
NSGraphicsContext.current = context
image.draw(at: .zero, from: .zero, operation: .copy, fraction: 1)
guard let data = rep.representation(using: .png, properties: [:]) else { exit(1) }
FileHandle.standardOutput.write(data)
