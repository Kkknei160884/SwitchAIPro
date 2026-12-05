import AppKit
import CoreGraphics
import Foundation

let iconsetPath = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "/tmp/AppIcon.iconset"

try? FileManager.default.removeItem(atPath: iconsetPath)
try FileManager.default.createDirectory(atPath: iconsetPath, withIntermediateDirectories: true)

func renderIcon(pixelSize: Int) -> Data? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    let nsCtx = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current = nsCtx
    guard let ctx = nsCtx?.cgContext else {
        NSGraphicsContext.restoreGraphicsState()
        return nil
    }

    let s = CGFloat(pixelSize)
    let inset = s * 0.08
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = rect.width * 0.23

    let bgPath = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()

    // Soft Pastel Lavender-Iris gradient base (Airbnb-inspired warmth & lightness)
    let colors = [
        CGColor(srgbRed: 0.74, green: 0.70, blue: 0.99, alpha: 1.0),
        CGColor(srgbRed: 0.56, green: 0.50, blue: 0.95, alpha: 1.0),
        CGColor(srgbRed: 0.45, green: 0.39, blue: 0.88, alpha: 1.0)
    ] as CFArray
    let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 0.58, 1.0])!
    ctx.drawLinearGradient(
        grad,
        start: CGPoint(x: rect.minX, y: rect.maxY),
        end: CGPoint(x: rect.maxX, y: rect.minY),
        options: []
    )

    // Subtle mosaic dot grid pattern
    let cols = 9
    let step = rect.width / CGFloat(cols)
    for gx in 0..<cols {
        for gy in 0..<cols {
            let cx = rect.minX + (CGFloat(gx) + 0.5) * step
            let cy = rect.minY + (CGFloat(gy) + 0.5) * step
            let dist = hypot(cx - s * 0.5, cy - s * 0.5) / (rect.width * 0.55)
            let alpha = max(0.05, 0.24 * (1.0 - dist))
            let dotR = step * 0.20
            let tileRect = CGRect(x: cx - dotR, y: cy - dotR, width: dotR * 2, height: dotR * 2)
            let tilePath = CGPath(roundedRect: tileRect, cornerWidth: dotR * 0.45, cornerHeight: dotR * 0.45, transform: nil)
            ctx.addPath(tilePath)
            ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: alpha))
            ctx.fillPath()
        }
    }

    // Inner Liquid Glass squircle lens
    let innerInset = s * 0.23
    let innerRect = CGRect(x: innerInset, y: innerInset, width: s - innerInset * 2, height: s - innerInset * 2)
    let innerPath = CGPath(roundedRect: innerRect, cornerWidth: innerRect.width * 0.28, cornerHeight: innerRect.width * 0.28, transform: nil)
    ctx.addPath(innerPath)
    ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.24))
    ctx.fillPath()

    ctx.addPath(innerPath)
    ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.78))
    ctx.setLineWidth(max(1.5, s * 0.014))
    ctx.strokePath()

    // Central 4-point AI star
    let cx = s * 0.5
    let cy = s * 0.5
    let outerR = s * 0.17
    let innerR = s * 0.048
    let star = CGMutablePath()
    for i in 0..<8 {
        let angle = CGFloat(i) * (.pi / 4.0)
        let r = (i % 2 == 0) ? outerR : innerR
        let px = cx + cos(angle) * r
        let py = cy + sin(angle) * r
        if i == 0 { star.move(to: CGPoint(x: px, y: py)) }
        else { star.addLine(to: CGPoint(x: px, y: py)) }
    }
    star.closeSubpath()
    ctx.addPath(star)
    ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.96))
    ctx.fillPath()

    ctx.restoreGState()

    // Outer glass rim highlight
    ctx.addPath(bgPath)
    ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.65))
    ctx.setLineWidth(max(1.0, s * 0.012))
    ctx.strokePath()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let sizes: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (name, px) in sizes {
    if let data = renderIcon(pixelSize: px) {
        let url = URL(fileURLWithPath: iconsetPath).appendingPathComponent(name)
        try data.write(to: url)
    }
}
