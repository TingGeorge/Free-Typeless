import AppKit

let dir = URL(fileURLWithPath: CommandLine.arguments[1])
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let n = base * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let factor = CGFloat(n) / 1024
        NSGraphicsContext.current!.cgContext.scaleBy(x: factor, y: factor)
        let box = NSBezierPath(roundedRect: NSRect(x: 96, y: 96, width: 832, height: 832), xRadius: 192, yRadius: 192)
        NSGradient(starting: NSColor(white: 0.08, alpha: 1), ending: NSColor(white: 0.27, alpha: 1))!.draw(in: box, angle: 72)
        NSColor.white.setFill()
        for (i,h) in [156,312,468,246,354].enumerated() {
            let rect = NSRect(x: CGFloat(233 + 122*i), y: CGFloat(512 - h/2), width: 70, height: CGFloat(h))
            NSBezierPath(roundedRect: rect, xRadius: 35, yRadius: 35).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(base)x\(base)" + (scale == 1 ? "" : "@2x") + ".png"
        try rep.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent(name))
    }
}
