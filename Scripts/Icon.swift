import AppKit

func rgb(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
}

func draw(size: Int) -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                  colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 32)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let context = NSGraphicsContext.current!.cgContext
    let scale = CGFloat(size) / 1024
    context.scaleBy(x: scale, y: scale)
    func tile(_ rect: NSRect, _ radius: CGFloat, _ start: Int, _ end: Int) {
        let shape = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -12 * scale), blur: 19 * scale,
                          color: NSColor.black.withAlphaComponent(0.32).cgColor)
        rgb(end).setFill()
        shape.fill()
        context.restoreGState()
        NSGradient(starting: rgb(start), ending: rgb(end))!.draw(in: shape, angle: -72)
        NSColor.white.withAlphaComponent(0.23).setStroke()
        shape.lineWidth = 4
        shape.stroke()
    }
    tile(NSRect(x: 100, y: 100, width: 824, height: 824), 187, 0x40375E, 0x17152A)
    for (x, y, angle, a, b) in [(394, 518, 18, 0xA477FF, 0x6541D4),
                                 (494, 544, 3, 0xB7A9FE, 0x9173FF),
                                 (600, 485, -13, 0xFFFFFF, 0xD4CAFF)] {
        context.saveGState()
        context.translateBy(x: CGFloat(x), y: CGFloat(y))
        context.rotate(by: CGFloat(angle) * .pi / 180)
        tile(NSRect(x: -168, y: -212, width: 336, height: 424), 62, a, b)
        if angle == -13 {
            rgb(0x6251B8).setFill()
            for (offset, length) in [(72, 212), (-6, 146)] {
                NSBezierPath(roundedRect: NSRect(x: -108, y: offset, width: length, height: 38),
                             xRadius: 19, yRadius: 19).fill()
            }
        }
        context.restoreGState()
    }
    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using: .png, properties: [:])!
}

let target = URL(fileURLWithPath: CommandLine.arguments[1])
for points in [16, 32, 128, 256, 512] {
    for scale in 1...2 {
        let file = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try draw(size: points * scale).write(to: target.appendingPathComponent(file))
    }
}
