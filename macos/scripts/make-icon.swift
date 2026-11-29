#!/usr/bin/env swift
// scripts/make-icon.swift
// Draws the CalSlide icon (1024×1024 PNG) with AppKit.
//
//   swift scripts/make-icon.swift Sources/CalSlide/Resources/AppIcon.png
//
// Motif: a teal squircle holding a strip of day columns; the middle day has slid open into a white
// card with three event rows, its neighbours narrowed to make room. A thin "year band" of bars runs
// along the top, like the app's overview. build.sh turns the PNG into AppIcon.icns.

import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.png"

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
      let gctx = NSGraphicsContext(bitmapImageRep: rep) else { fatalError("no context") }
NSGraphicsContext.current = gctx
let ctx = gctx.cgContext

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

func rounded(_ r: NSRect, _ radius: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius)
}

// Body: 824 pt squircle centred in 1024 (macOS icon grid), soft shadow.
let body = NSRect(x: 100, y: 100, width: 824, height: 824)
let bodyPath = rounded(body, 186)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 36, color: NSColor(white: 0, alpha: 0.32).cgColor)
rgb(0x0B5C56).setFill()
bodyPath.fill()
ctx.restoreGState()

ctx.saveGState()
bodyPath.addClip()
NSGradient(colors: [rgb(0x2BB3A3), rgb(0x0F7C74), rgb(0x0A4F4A)], atLocations: [0, 0.55, 1], colorSpace: .sRGB)!
    .draw(in: body, angle: -70)
NSGradient(starting: NSColor(white: 1, alpha: 0.22), ending: NSColor(white: 1, alpha: 0))!
    .draw(fromCenter: NSPoint(x: 330, y: 830), radius: 0, toCenter: NSPoint(x: 330, y: 830), radius: 560, options: [])

// Year band: small bars of varying height along the top.
let bandY: CGFloat = 760
let bandHeights: [CGFloat] = [22, 36, 18, 44, 30, 52, 26, 40, 20, 48, 34, 24, 56, 30, 42, 18, 38, 28, 50, 32, 22, 44, 36]
let bandX0: CGFloat = 176, bandStep: CGFloat = 30
for (i, h) in bandHeights.enumerated() {
    let r = NSRect(x: bandX0 + CGFloat(i) * bandStep, y: bandY, width: 16, height: h)
    rgb(0xFFFFFF, 0.55).setFill()
    rounded(r, 6).fill()
}
// The visible span outline in the band.
let spanRect = NSRect(x: bandX0 + 8 * bandStep - 10, y: bandY - 14, width: bandStep * 6 + 4, height: 84)
NSColor(white: 1, alpha: 0.95).setStroke()
let spanPath = rounded(spanRect, 14)
spanPath.lineWidth = 7
spanPath.stroke()

// Day strip: narrow columns, the middle one open as a card.
let stripTop: CGFloat = 690, stripBottom: CGFloat = 200
let widths: [CGFloat] = [44, 52, 74, 300, 74, 52, 44]
let gap: CGFloat = 16
let total = widths.reduce(0, +) + gap * CGFloat(widths.count - 1)
var x = body.midX - total / 2
let tints: [UInt32] = [0xFFD38A, 0xFFFFFF, 0xB8F0E6, 0xFFB3A7]
for (i, w) in widths.enumerated() {
    let col = NSRect(x: x, y: stripBottom, width: w, height: stripTop - stripBottom)
    if i == 3 {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 28, color: NSColor(white: 0, alpha: 0.28).cgColor)
        rgb(0xFFFFFF).setFill()
        rounded(col, 40).fill()
        ctx.restoreGState()
        // Date badge.
        let badge = NSRect(x: col.minX + 32, y: col.maxY - 92, width: 72, height: 60)
        rgb(0x0F7C74).setFill()
        rounded(badge, 18).fill()
        // Three event rows: stripe + tinted body.
        let rowColors: [(UInt32, UInt32)] = [(0xE07B1F, 0xFBE3CC), (0x2F7DF6, 0xD8E6FD), (0x2F9D55, 0xD6EEDD)]
        for (j, c) in rowColors.enumerated() {
            let ry = col.maxY - 180 - CGFloat(j) * 96
            let row = NSRect(x: col.minX + 28, y: ry, width: w - 56, height: 72)
            rgb(c.1).setFill()
            rounded(row, 16).fill()
            rgb(c.0).setFill()
            rounded(NSRect(x: row.minX, y: row.minY, width: 14, height: row.height), 7).fill()
            rgb(c.0, 0.55).setFill()
            rounded(NSRect(x: row.minX + 32, y: row.midY - 8, width: row.width * (j == 1 ? 0.45 : 0.6), height: 16), 8).fill()
        }
    } else {
        rgb(0xFFFFFF, 0.16).setFill()
        rounded(col, min(w / 2, 22)).fill()
        // Event ticks inside narrow columns.
        let n = 2 + (i * 5) % 3
        for k in 0..<n {
            let ty = stripTop - 80 - CGFloat(k) * 70 - CGFloat((i * 37) % 40)
            let tick = NSRect(x: col.minX + 8, y: ty, width: w - 16, height: 34)
            rgb(tints[(i + k) % tints.count], 0.85).setFill()
            rounded(tick, min(10, (w - 16) / 2)).fill()
        }
    }
    x += w + gap
}
ctx.restoreGState()

NSGraphicsContext.current = nil
guard let png = rep.representation(using: .png, properties: [:]) else { fatalError("png") }
try! png.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
