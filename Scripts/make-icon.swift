#!/usr/bin/env swift
// Draws the app icon and writes Amberjack/Assets.xcassets/AppIcon.appiconset.
// Usage: swift Scripts/make-icon.swift   (run from the repository root)

import AppKit

let output = URL(fileURLWithPath: "Amberjack/Assets.xcassets/AppIcon.appiconset", isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func render(pixels: Int) -> Data {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let unit = CGFloat(pixels) / 1024
    context.scaleBy(x: unit, y: unit)

    // Body: the standard macOS icon grid leaves a 100 pt margin.
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let bodyPath = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)
    context.saveGState()
    context.addPath(bodyPath)
    context.clip()
    let gradient = CGGradient(colorsSpace: space, colors: [color(0x34363D), color(0x17181B)] as CFArray, locations: [0, 1])!
    context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 924), end: CGPoint(x: 0, y: 100), options: [])
    context.restoreGState()

    // Screen.
    let screen = CGRect(x: 190, y: 250, width: 644, height: 524)
    context.addPath(CGPath(roundedRect: screen, cornerWidth: 70, cornerHeight: 70, transform: nil))
    context.setFillColor(color(0x0A0B0C))
    context.fillPath()

    // Segmented bars.
    let heights = [3, 5, 8, 6, 9, 7, 4, 6, 3]
    let barWidth: CGFloat = 46
    let gap: CGFloat = 18
    let segment: CGFloat = 30
    let segmentGap: CGFloat = 12
    let total = CGFloat(heights.count) * barWidth + CGFloat(heights.count - 1) * gap
    let originX = screen.midX - total / 2
    let originY = screen.minY + 62
    for (index, height) in heights.enumerated() {
        for row in 0..<9 {
            let rect = CGRect(x: originX + CGFloat(index) * (barWidth + gap),
                              y: originY + CGFloat(row) * (segment + segmentGap),
                              width: barWidth, height: segment)
            context.addPath(CGPath(roundedRect: rect, cornerWidth: 7, cornerHeight: 7, transform: nil))
            context.setFillColor(row < height ? color(0xFFB13B) : color(0xFFB13B, 0.1))
            context.fillPath()
        }
    }

    // Rim light.
    context.addPath(CGPath(roundedRect: body.insetBy(dx: 3, dy: 3), cornerWidth: 182, cornerHeight: 182, transform: nil))
    context.setStrokeColor(color(0xFFFFFF, 0.1))
    context.setLineWidth(6)
    context.strokePath()

    let bitmap = NSBitmapImageRep(cgImage: context.makeImage()!)
    return bitmap.representation(using: .png, properties: [:])!
}

var images: [[String: String]] = []
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try render(pixels: points * scale).write(to: output.appendingPathComponent(name))
        images.append(["idiom": "mac", "size": "\(points)x\(points)", "scale": "\(scale)x", "filename": name])
    }
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    .write(to: output.appendingPathComponent("Contents.json"))
print("Wrote \(images.count) icons to \(output.path)")
