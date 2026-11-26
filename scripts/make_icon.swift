// make_icon.swift: draws the Kafinat app icon into an .iconset folder.
// Concept: one object that is both a coffee cup and a MacBook screen (notch, thin base).
// Flat, restrained, no glows: depth comes only from a soft contact shadow and thin highlights.
// Usage: swift scripts/make_icon.swift <output dir>   (writes <dir>/light and <dir>/dark)
import AppKit
import CoreGraphics

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: r, green: g, blue: b, alpha: a)
}

let cs = CGColorSpaceCreateDeviceRGB()

func linear(_ ctx: CGContext, _ cols: [CGColor], _ a: CGPoint, _ b: CGPoint) {
    ctx.drawLinearGradient(CGGradient(colorsSpace: cs, colors: cols as CFArray, locations: [0, 1])!, start: a, end: b, options: [])
}

func drawIcon(size: Int, dark: Bool, bare: Bool = false) -> Data {
    func pick<T>(_ light: T, _ darkValue: T) -> T { dark ? darkValue : light }
    let s = CGFloat(size)
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                        space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high

    let margin = bare ? 0 : s * 0.0977
    let tile = CGRect(x: margin, y: margin, width: s - 2 * margin, height: s - 2 * margin)
    let w = tile.width
    let tilePath = CGPath(roundedRect: tile, cornerWidth: w * 0.2237, cornerHeight: w * 0.2237, transform: nil)

    // tile shadow
    if !bare {
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.012), blur: s * 0.028, color: rgb(0, 0, 0, 0.30))
    ctx.addPath(tilePath)
    ctx.setFillColor(pick(rgb(0.93, 0.91, 0.87), rgb(0.05, 0.05, 0.05)))
    ctx.fillPath()
    ctx.restoreGState()
    }

    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()

    // warm paper background, almost flat
    if !bare { linear(ctx, pick([rgb(0.96, 0.94, 0.90), rgb(0.91, 0.88, 0.83)], [rgb(0.21, 0.20, 0.20), rgb(0.11, 0.10, 0.10)]), CGPoint(x: tile.midX, y: tile.maxY), CGPoint(x: tile.midX, y: tile.minY)) }

    let ink = pick(rgb(0.11, 0.11, 0.12), rgb(0.33, 0.33, 0.37))
    let accent = pick(rgb(0.80, 0.36, 0.22), rgb(0.96, 0.52, 0.34))   // terracotta

    // geometry: an open laptop (screen + keyboard deck) that is also a cup (handle, steam, soft lower corners)
    let cx = tile.midX   // laptop is centered on the tile; the cup handle sticks out to the right
    let bodyW = w * 0.50, bodyH = w * 0.31
    // the base is exactly as wide as the screen at the hinge and flares only slightly toward the front
    let deckTopW = bodyW, deckW = bodyW * 1.10, deckH = w * 0.135
    let deckBottom = tile.midY - w * 0.32
    let deckTop = deckBottom + deckH
    let body = CGRect(x: cx - bodyW / 2, y: deckTop - w * 0.012, width: bodyW, height: bodyH)

    // keyboard deck: shallow trapezoid (perspective), light aluminum
    let deck = CGMutablePath()
    deck.move(to: CGPoint(x: cx - deckW / 2, y: deckBottom))
    deck.addLine(to: CGPoint(x: cx + deckW / 2, y: deckBottom))
    deck.addLine(to: CGPoint(x: cx + deckTopW / 2, y: deckTop))
    deck.addLine(to: CGPoint(x: cx - deckTopW / 2, y: deckTop))
    deck.closeSubpath()
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -w * 0.012), blur: w * 0.03, color: rgb(0.25, 0.18, 0.10, 0.35))
    ctx.addPath(deck)
    ctx.setFillColor(pick(rgb(0.72, 0.73, 0.76), rgb(0.50, 0.51, 0.55)))
    ctx.setStrokeColor(pick(rgb(0.72, 0.73, 0.76), rgb(0.50, 0.51, 0.55)))
    ctx.setLineWidth(w * 0.014)
    ctx.setLineJoin(.round)
    ctx.drawPath(using: .fillStroke)
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(deck)
    ctx.clip()
    linear(ctx, pick([rgb(0.91, 0.92, 0.94), rgb(0.74, 0.75, 0.79)], [rgb(0.66, 0.67, 0.71), rgb(0.50, 0.51, 0.55)]), CGPoint(x: 0, y: deckTop), CGPoint(x: 0, y: deckBottom))

    // width of the deck at a given depth t (0 = front edge, 1 = back edge)
    func deckWidth(_ t: CGFloat) -> CGFloat { deckW - (deckW - deckTopW) * t }
    // dark keyboard well
    let wellFront: CGFloat = 0.30, wellBack: CGFloat = 0.95
    let wellInset: CGFloat = w * 0.030
    let well = CGMutablePath()
    well.move(to: CGPoint(x: cx - (deckWidth(wellFront) - wellInset * 2) / 2, y: deckBottom + deckH * wellFront))
    well.addLine(to: CGPoint(x: cx + (deckWidth(wellFront) - wellInset * 2) / 2, y: deckBottom + deckH * wellFront))
    well.addLine(to: CGPoint(x: cx + (deckWidth(wellBack) - wellInset * 2) / 2, y: deckBottom + deckH * wellBack))
    well.addLine(to: CGPoint(x: cx - (deckWidth(wellBack) - wellInset * 2) / 2, y: deckBottom + deckH * wellBack))
    well.closeSubpath()
    ctx.addPath(well)
    ctx.setFillColor(pick(rgb(0.13, 0.13, 0.15), rgb(0.07, 0.07, 0.08)))
    ctx.fillPath()
    // five rows of small keys, like a normal laptop keyboard
    let rowCount = 5
    for r in 0..<rowCount {
        let t = wellFront + (wellBack - wellFront) * (0.10 + 0.80 * CGFloat(r) / CGFloat(rowCount - 1))
        let y = deckBottom + deckH * t
        let rowW = deckWidth(t) - wellInset * 2 - w * 0.03
        let count = 13
        let gap = w * 0.0045
        let keyW = (rowW - gap * CGFloat(count - 1)) / CGFloat(count)
        let keyH = deckH * 0.085
        var x = cx - rowW / 2
        for _ in 0..<count {
            ctx.addPath(CGPath(roundedRect: CGRect(x: x, y: y - keyH / 2, width: keyW, height: keyH), cornerWidth: keyH * 0.25, cornerHeight: keyH * 0.25, transform: nil))
            ctx.setFillColor(pick(rgb(0.34, 0.35, 0.39), rgb(0.38, 0.39, 0.43)))
            ctx.fillPath()
            x += keyW + gap
        }
    }
    // trackpad
    let tp = CGRect(x: cx - w * 0.09, y: deckBottom + deckH * 0.045, width: w * 0.18, height: deckH * 0.20)
    ctx.addPath(CGPath(roundedRect: tp, cornerWidth: w * 0.008, cornerHeight: w * 0.008, transform: nil))
    ctx.setStrokeColor(pick(rgb(0.58, 0.59, 0.64), rgb(0.38, 0.39, 0.43)))
    ctx.setLineWidth(max(1, w * 0.004))
    ctx.strokePath()
    ctx.restoreGState()

    // hinge: a thin dark bar so the screen is visibly attached to the base
    let hingeW = bodyW * 0.94, hingeH = w * 0.022
    let hinge = CGRect(x: cx - hingeW / 2, y: deckTop - hingeH * 0.55, width: hingeW, height: hingeH)
    ctx.addPath(CGPath(roundedRect: hinge, cornerWidth: hingeH / 2, cornerHeight: hingeH / 2, transform: nil))
    ctx.setFillColor(pick(rgb(0.30, 0.31, 0.34), rgb(0.20, 0.20, 0.23)))
    ctx.fillPath()

    // cup body: a screen-shaped rounded rect, rounder at the bottom like a cup
    let top = body.maxY, bottom = body.minY
    let rTop = w * 0.030, rBottom = w * 0.050
    let cup = CGMutablePath()
    cup.move(to: CGPoint(x: body.minX + rTop, y: top))
    cup.addLine(to: CGPoint(x: body.maxX - rTop, y: top))
    cup.addArc(tangent1End: CGPoint(x: body.maxX, y: top), tangent2End: CGPoint(x: body.maxX, y: top - rTop), radius: rTop)
    cup.addLine(to: CGPoint(x: body.maxX, y: bottom + rBottom))
    cup.addArc(tangent1End: CGPoint(x: body.maxX, y: bottom), tangent2End: CGPoint(x: body.maxX - rBottom, y: bottom), radius: rBottom)
    cup.addLine(to: CGPoint(x: body.minX + rBottom, y: bottom))
    cup.addArc(tangent1End: CGPoint(x: body.minX, y: bottom), tangent2End: CGPoint(x: body.minX, y: bottom + rBottom), radius: rBottom)
    cup.addLine(to: CGPoint(x: body.minX, y: top - rTop))
    cup.addArc(tangent1End: CGPoint(x: body.minX, y: top), tangent2End: CGPoint(x: body.minX + rTop, y: top), radius: rTop)
    cup.closeSubpath()

    // handle
    ctx.saveGState()
    ctx.setStrokeColor(ink)
    ctx.setLineWidth(w * 0.040)
    ctx.setLineCap(.round)
    ctx.addArc(center: CGPoint(x: body.maxX - w * 0.014, y: body.midY + w * 0.012), radius: w * 0.070,
               startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: false)
    ctx.strokePath()
    ctx.restoreGState()

    // body fill with a very subtle top-to-bottom tone (no glow)
    ctx.saveGState()
    ctx.addPath(cup)
    ctx.clip()
    linear(ctx, pick([rgb(0.17, 0.17, 0.19), rgb(0.08, 0.08, 0.09)], [rgb(0.36, 0.36, 0.40), rgb(0.25, 0.25, 0.28)]), CGPoint(x: 0, y: top), CGPoint(x: 0, y: bottom))
    // thin highlight along the top edge, like machined glass
    ctx.setFillColor(rgb(1, 1, 1, 0.10))
    ctx.fill(CGRect(x: body.minX, y: top - w * 0.006, width: body.width, height: w * 0.006))
    // inner display edge: reads as a screen without changing the cup shape
    let glass = body.insetBy(dx: w * 0.016, dy: w * 0.016)
    ctx.addPath(CGPath(roundedRect: glass, cornerWidth: w * 0.020, cornerHeight: w * 0.050, transform: nil))
    ctx.setStrokeColor(rgb(1, 1, 1, pick(0.13, 0.20)))
    ctx.setLineWidth(max(1, w * 0.004))
    ctx.strokePath()
    ctx.restoreGState()

    // notch: small pill cut at the top center
    let nW = bodyW * 0.20, nH = bodyH * 0.075
    let notch = CGRect(x: body.midX - nW / 2, y: top - nH, width: nW, height: nH)
    ctx.addPath(CGPath(roundedRect: notch, cornerWidth: nH * 0.45, cornerHeight: nH * 0.45, transform: nil))
    ctx.setFillColor(pick(rgb(0.95, 0.93, 0.89), rgb(0.17, 0.16, 0.16)))
    ctx.fillPath()

    // simple steam, flat terracotta
    ctx.saveGState()
    ctx.setStrokeColor(accent)
    ctx.setLineWidth(w * 0.026)
    ctx.setLineCap(.round)
    for (i, dx) in ([-0.085, 0.0, 0.085] as [CGFloat]).enumerated() {
        let x = body.midX + dx * w
        let h = w * (i == 1 ? 0.17 : 0.13)
        let y0 = top + w * 0.045
        ctx.move(to: CGPoint(x: x, y: y0))
        ctx.addCurve(to: CGPoint(x: x, y: y0 + h),
                     control1: CGPoint(x: x + w * 0.030, y: y0 + h * 0.33),
                     control2: CGPoint(x: x - w * 0.030, y: y0 + h * 0.66))
        ctx.strokePath()
    }
    ctx.restoreGState()

    ctx.restoreGState()

    // hairline edge
    if !bare {
    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.setLineWidth(max(1, s * 0.0022))
    ctx.setStrokeColor(pick(rgb(0, 0, 0, 0.10), rgb(1, 1, 1, 0.10)))
    ctx.strokePath()
    ctx.restoreGState()
    }

    return NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
}

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icons"
let variants: [(String, Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32), ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256), ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]
for (mode, isDark) in [("light", false), ("dark", true)] {
    let dir = "\(out)/\(mode)"
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    for (name, px) in variants {
        try drawIcon(size: px, dark: isDark).write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
    }
}
for (mode, isDark) in [("light", false), ("dark", true)] {
    let dir = "\(out)/bare"
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    try drawIcon(size: 1024, dark: isDark, bare: true).write(to: URL(fileURLWithPath: "\(dir)/\(mode).png"))
}
print("Wrote light and dark icons to \(out)")
