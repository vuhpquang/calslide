#!/usr/bin/env swift
// scripts/make-icon.swift — the Android launcher icon, drawn from the Mac icon's motif and colours
// (macos/scripts/make-icon.swift): year band, day strip, the middle day slid open as a card.
//
//   swift android/scripts/make-icon.swift android/app/src/main/res/drawable-nodpi
//
// An adaptive icon is 108 dp of which a mask shows about 72 (a circle on Pixels), so the motif is simplified
// (fewer bars and columns) and kept inside the 66 dp safe circle. Writes background, foreground and monochrome.
import AppKit

let dir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
let px: CGFloat = 432 // 108 dp at xxxhdpi

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}
func rounded(_ r: NSRect, _ radius: CGFloat) -> NSBezierPath { NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius) }

func image(_ name: String, _ draw: () -> Void) {
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(px), pixelsHigh: Int(px), bitsPerSample: 8, samplesPerPixel: 4,
                                     hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
          let ctx = NSGraphicsContext(bitmapImageRep: rep) else { fatalError("no context") }
    NSGraphicsContext.current = ctx
    draw()
    NSGraphicsContext.current = nil
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
    print("wrote \(dir)/\(name).png")
}

/// The motif, centred, in a 432 px square. `mono` draws every part in one colour with different strengths.
func motif(mono: Bool) {
    func paint(_ c: NSColor, _ monoAlpha: CGFloat) -> NSColor { mono ? NSColor(white: 1, alpha: monoAlpha) : c }
    // Year band.
    let bars: [CGFloat] = [12, 20, 10, 26, 16, 30, 14, 22, 11, 24, 15]
    let step: CGFloat = 14, bandY: CGFloat = 292
    let x0 = px / 2 - step * CGFloat(bars.count) / 2 + 3
    for (i, h) in bars.enumerated() {
        paint(rgb(0xFFFFFF, 0.6), 0.55).setFill()
        rounded(NSRect(x: x0 + CGFloat(i) * step, y: bandY, width: 8, height: h), 3).fill()
    }
    // Day strip.
    let widths: [CGFloat] = [22, 32, 118, 32, 22]
    let gap: CGFloat = 8, bottom: CGFloat = 116, top: CGFloat = 276
    var x = px / 2 - (widths.reduce(0, +) + gap * 4) / 2
    let tints: [UInt32] = [0xFFD38A, 0xFFFFFF, 0xB8F0E6, 0xFFB3A7]
    for (i, w) in widths.enumerated() {
        let open = i == 2
        let inset: CGFloat = open ? 0 : (i == 0 || i == 4 ? 22 : 10)
        let col = NSRect(x: x, y: bottom + inset, width: w, height: top - bottom - inset * 2)
        if open {
            paint(rgb(0xFFFFFF), 1).setFill()
            rounded(col, 18).fill()
            if mono { NSGraphicsContext.current?.compositingOperation = .destinationOut }
            (mono ? NSColor.black : rgb(0x0F7C74)).setFill()
            rounded(NSRect(x: col.minX + 13, y: col.maxY - 38, width: 30, height: 25), 8).fill()
            let rows: [(UInt32, UInt32)] = [(0xE07B1F, 0xFBE3CC), (0x2F7DF6, 0xD8E6FD), (0x2F9D55, 0xD6EEDD)]
            for (j, c) in rows.enumerated() {
                let r = NSRect(x: col.minX + 11, y: col.maxY - 74 - CGFloat(j) * 35, width: w - 22, height: 28)
                if !mono {
                    rgb(c.1).setFill()
                    rounded(r, 7).fill()
                }
                (mono ? NSColor.black : rgb(c.0)).setFill()
                rounded(NSRect(x: r.minX, y: r.minY, width: mono ? r.width : 6, height: r.height), mono ? 7 : 3).fill()
            }
            NSGraphicsContext.current?.compositingOperation = .sourceOver
        } else {
            paint(rgb(0xFFFFFF, 0.18), 0.4).setFill()
            rounded(col, 10).fill()
            if !mono {
                for k in 0..<3 {
                    rgb(tints[(i + k) % 4], 0.9).setFill()
                    rounded(NSRect(x: col.minX + 4, y: col.maxY - 24 - CGFloat(k) * 26, width: w - 8, height: 14), 4).fill()
                }
            }
        }
        x += w + gap
    }
}

image("ic_launcher_background") {
    let all = NSRect(x: 0, y: 0, width: px, height: px)
    NSGradient(colors: [rgb(0x2BB3A3), rgb(0x0F7C74), rgb(0x0A4F4A)], atLocations: [0, 0.55, 1], colorSpace: .sRGB)!.draw(in: all, angle: -70)
    let c = NSPoint(x: 150, y: 330)
    NSGradient(starting: NSColor(white: 1, alpha: 0.2), ending: NSColor(white: 1, alpha: 0))!.draw(fromCenter: c, radius: 0, toCenter: c, radius: 260, options: [])
}
image("ic_launcher_foreground") { motif(mono: false) }
image("ic_launcher_monochrome") { motif(mono: true) }
