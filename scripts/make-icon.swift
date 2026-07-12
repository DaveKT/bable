// Draws the Bable app icon and emits Bable.icns.
// Regenerate with:  swift scripts/make-icon.swift
// Design: macOS squircle, forest-green map gradient with a faint graticule,
// a route polyline traced between a start point and an end waypoint pin.
// Palette: forest green plate, warm sand route, terracotta pin, gold start.

import AppKit
import CoreGraphics

let canvas: CGFloat = 1024

// Apple's macOS icon grid: the squircle occupies ~824pt of a 1024pt canvas.
let iconRect = CGRect(x: 100, y: 100, width: 824, height: 824)
let cornerRadius: CGFloat = 824 * 0.2237

func draw(into ctx: CGContext, scale: CGFloat) {
    ctx.scaleBy(x: scale, y: scale)

    let squircle = CGPath(
        roundedRect: iconRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius,
        transform: nil)

    // Drop shadow behind the plate.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 36,
                  color: CGColor(gray: 0, alpha: 0.35))
    ctx.addPath(squircle)
    ctx.setFillColor(CGColor(red: 0.05, green: 0.16, blue: 0.09, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    // Everything else clips to the squircle.
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    // Forest-green vertical gradient.
    let colors = [
        CGColor(red: 0.18, green: 0.45, blue: 0.26, alpha: 1),   // top: forest canopy
        CGColor(red: 0.05, green: 0.20, blue: 0.11, alpha: 1),   // bottom: deep pine
    ] as CFArray
    let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: colors, locations: [0, 1])!
    ctx.drawLinearGradient(
        gradient,
        start: CGPoint(x: canvas / 2, y: iconRect.maxY),
        end: CGPoint(x: canvas / 2, y: iconRect.minY),
        options: [])

    // Faint graticule (map lat/lon lines).
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.08))
    ctx.setLineWidth(3)
    for i in 1..<6 {
        let t = iconRect.minX + iconRect.width * CGFloat(i) / 6
        ctx.move(to: CGPoint(x: t, y: iconRect.minY))
        ctx.addLine(to: CGPoint(x: t, y: iconRect.maxY))
        ctx.move(to: CGPoint(x: iconRect.minX, y: t))
        ctx.addLine(to: CGPoint(x: iconRect.maxX, y: t))
    }
    ctx.strokePath()

    // The route: a smooth polyline from lower-left to upper-right.
    let route: [CGPoint] = [
        CGPoint(x: 240, y: 260),
        CGPoint(x: 380, y: 420),
        CGPoint(x: 330, y: 560),
        CGPoint(x: 520, y: 640),
        CGPoint(x: 650, y: 540),
        CGPoint(x: 700, y: 610),
    ]
    let path = CGMutablePath()
    path.move(to: route[0])
    for i in 1..<route.count {
        let prev = route[i - 1], curr = route[i]
        let mid = CGPoint(x: (prev.x + curr.x) / 2, y: (prev.y + curr.y) / 2)
        path.addQuadCurve(to: mid, control: prev)
    }
    path.addLine(to: route.last!)

    // Route casing (dark) then bright stroke, hiking-map style.
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.addPath(path)
    ctx.setStrokeColor(CGColor(red: 0.02, green: 0.11, blue: 0.06, alpha: 0.9))
    ctx.setLineWidth(58)
    ctx.strokePath()
    ctx.addPath(path)
    ctx.setStrokeColor(CGColor(red: 0.95, green: 0.89, blue: 0.72, alpha: 1))  // warm sand
    ctx.setLineWidth(34)
    ctx.strokePath()

    // Intermediate trackpoints: segment midpoints lie exactly on the
    // quad-curve path, so dots land on the stroke.
    ctx.setFillColor(CGColor(red: 0.28, green: 0.47, blue: 0.32, alpha: 1))  // moss
    for i in 1..<(route.count - 1) {
        let p = CGPoint(x: (route[i].x + route[i + 1].x) / 2,
                        y: (route[i].y + route[i + 1].y) / 2)
        ctx.fillEllipse(in: CGRect(x: p.x - 13, y: p.y - 13, width: 26, height: 26))
    }

    // Start point: golden ring.
    let start = route[0]
    ctx.setFillColor(CGColor(red: 0.93, green: 0.72, blue: 0.25, alpha: 1))
    ctx.fillEllipse(in: CGRect(x: start.x - 44, y: start.y - 44, width: 88, height: 88))
    ctx.setFillColor(CGColor(red: 1.0, green: 0.97, blue: 0.88, alpha: 1))
    ctx.fillEllipse(in: CGRect(x: start.x - 20, y: start.y - 20, width: 40, height: 40))

    // End: classic teardrop map pin, anchored at the route's last point.
    let tip = route.last!
    let pinRadius: CGFloat = 78
    let head = CGPoint(x: tip.x, y: tip.y + 150)
    let pin = CGMutablePath()
    // Angle where the teardrop sides leave the circular head.
    let flare: CGFloat = .pi * 0.28
    pin.move(to: tip)
    pin.addArc(center: head, radius: pinRadius,
               startAngle: -.pi / 2 + flare, endAngle: -.pi / 2 - flare + 2 * .pi,
               clockwise: false)
    pin.closeSubpath()

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 20,
                  color: CGColor(gray: 0, alpha: 0.4))
    ctx.addPath(pin)
    ctx.setFillColor(CGColor(red: 0.80, green: 0.38, blue: 0.21, alpha: 1))  // terracotta
    ctx.fillPath()
    ctx.restoreGState()
    ctx.setFillColor(CGColor(red: 1, green: 0.95, blue: 0.90, alpha: 1))
    ctx.fillEllipse(in: CGRect(x: head.x - 30, y: head.y - 30, width: 60, height: 60))

    ctx.restoreGState()  // squircle clip
}

func renderPNG(pixels: Int, to url: URL) {
    let ctx = CGContext(
        data: nil, width: pixels, height: pixels,
        bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    draw(into: ctx, scale: CGFloat(pixels) / canvas)
    let image = ctx.makeImage()!
    let rep = NSBitmapImageRep(cgImage: image)
    try! rep.representation(using: .png, properties: [:])!.write(to: url)
}

// Emit the full iconset and compile it.
let repoRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent()
let iconset = repoRoot.appendingPathComponent("Bable.iconset")
try? FileManager.default.removeItem(at: iconset)
try! FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

let sizes = [16, 32, 128, 256, 512]
for size in sizes {
    renderPNG(pixels: size, to: iconset.appendingPathComponent("icon_\(size)x\(size).png"))
    renderPNG(pixels: size * 2, to: iconset.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path,
                      "-o", repoRoot.appendingPathComponent("assets/Bable.icns").path]
try! FileManager.default.createDirectory(
    at: repoRoot.appendingPathComponent("assets"), withIntermediateDirectories: true)
try! iconutil.run()
iconutil.waitUntilExit()
try? FileManager.default.removeItem(at: iconset)
print(iconutil.terminationStatus == 0
    ? "Wrote assets/Bable.icns"
    : "iconutil failed (\(iconutil.terminationStatus))")
