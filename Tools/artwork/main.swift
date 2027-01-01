import ComicCore
import CoreGraphics
import Foundation

// Draws the app's icon and, for checking, the welcome picture and sheets of the drawn places. Usage: artwork icon <folder.iconset> | splash <file.png> | places <folder>

func icon(_ px: Int) -> CGImage {
    let c = CGContext(
        data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.translateBy(x: 0, y: CGFloat(px))
    c.scaleBy(x: CGFloat(px) / 1024, y: -CGFloat(px) / 1024)
    let small = px <= 64
    let plate = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = CGPath(roundedRect: plate, cornerWidth: 186, cornerHeight: 186, transform: nil)
    c.saveGState()
    c.setShadow(
        offset: CGSize(width: 0, height: -10 * CGFloat(px) / 1024), blur: 24 * CGFloat(px) / 1024, color: CGColor(gray: 0, alpha: 0.35))
    c.addPath(shape)
    c.setFillColor(Ink.yellow.cgColor)
    c.fillPath()
    c.restoreGState()

    c.saveGState()
    c.addPath(shape)
    c.clip()
    let g = CGGradient(
        colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [Ink(hex: 0xFFE14A).cgColor, Ink(hex: 0xFFC31C).cgColor] as CFArray,
        locations: nil)!
    c.drawLinearGradient(g, start: CGPoint(x: 0, y: 100), end: CGPoint(x: 0, y: 924), options: [])
    // Halftone, heavier toward one corner.
    if px >= 128 {
        c.setFillColor(Ink.orange.cgColor)
        for i in 0..<30 {
            for j in 0..<30 {
                let x = 90 + CGFloat(i) * 30 + (j % 2 == 0 ? 0 : 15)
                let y = 90 + CGFloat(j) * 30
                let r = max(0, ((x + y) / 2048 - 0.42)) * 30
                if r > 1.2 { c.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)) }
            }
        }
    }
    c.restoreGState()

    // A shout balloon with one thing to say.
    let middle = CGPoint(x: 512, y: 486)
    let n = 14
    let burst = CGMutablePath()
    let long: [CGFloat] = [1, 0.9, 1.04, 0.92, 1, 0.94, 1.05, 0.9, 1, 0.93, 1.03, 0.9, 1.02, 0.94]
    for k in 0..<n * 2 {
        let a = (CGFloat(k) - 0.5) / CGFloat(n * 2) * 2 * .pi - .pi / 2
        let r: CGFloat = k % 2 == 0 ? (small ? 250 : 264) : 352 * long[k / 2]
        var p = CGPoint(x: middle.x + cos(a) * r * 1.02, y: middle.y + sin(a) * r * 0.96)
        if k == 17 { p = CGPoint(x: 286, y: 880) }  // the tail
        if k == 0 { burst.move(to: p) } else { burst.addLine(to: p) }
    }
    burst.closeSubpath()
    c.saveGState()
    c.addPath(shape)
    c.clip()
    c.addPath(burst)
    c.setFillColor(CGColor(gray: 1, alpha: 1))
    c.setStrokeColor(Ink.black.cgColor)
    c.setLineWidth(small ? 46 : 32)
    c.setLineJoin(.miter)
    c.setMiterLimit(6)
    c.drawPath(using: .fillStroke)
    c.restoreGState()

    let bang = CGMutablePath()
    bang.addLines(between: [CGPoint(x: 450, y: 326), CGPoint(x: 580, y: 312), CGPoint(x: 550, y: 532), CGPoint(x: 480, y: 540)])
    bang.closeSubpath()
    let mark = bang.copy(strokingWithWidth: 26, lineCap: .round, lineJoin: .round, miterLimit: 2).union(bang).union(
        CGPath(ellipseIn: CGRect(x: 467, y: 584, width: 94, height: 94), transform: nil))
    if !small {
        c.saveGState()
        c.translateBy(x: 13, y: 13)
        c.addPath(mark)
        c.setFillColor(Ink.black.cgColor)
        c.setStrokeColor(Ink.black.cgColor)
        c.setLineWidth(16)
        c.setLineJoin(.round)
        c.drawPath(using: .fillStroke)
        c.restoreGState()
    }
    c.addPath(mark)
    c.setFillColor(Ink.red.cgColor)
    c.setStrokeColor(Ink.black.cgColor)
    c.setLineWidth(small ? 0 : 16)
    c.setLineJoin(.round)
    c.drawPath(using: small ? .fill : .fillStroke)
    c.addPath(shape)
    c.setStrokeColor(Ink.black.cgColor)
    c.setLineWidth(small ? 40 : 26)
    c.strokePath()
    return c.makeImage()!
}

let args = CommandLine.arguments
if args.count > 1, args[1] == "film" {
    try Film.run(Array(args.dropFirst(2)))
    exit(0)
}
if args.count > 1, args[1] == "pieces" {
    try TroupeSheet.pieces(Array(args.dropFirst(2)))
    exit(0)
}
if args.count > 1, args[1] == "troupe" {
    try TroupeSheet.run(Array(args.dropFirst(2)))
    exit(0)
}
if args.count > 1, args[1] == "try" {
    try Try.run(Array(args.dropFirst(2)))
    exit(0)
}
if args.count == 3, args[1] == "places" {
    try Sheets.run(URL(fileURLWithPath: args[2]))
    exit(0)
}
guard args.count == 3 else {
    print("Usage: artwork icon <folder.iconset> | splash <file.png> | places <folder> | troupe <folder> | pieces <folder> | film …")
    exit(1)
}
let out = URL(fileURLWithPath: args[2])
if args[1] == "icon" {
    try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    for size in [16, 32, 128, 256, 512] {
        for k in [1, 2] {
            try Exporter.png(icon(size * k))!.write(to: out.appendingPathComponent("icon_\(size)x\(size)\(k == 2 ? "@2x" : "").png"))
        }
    }
} else {
    try Exporter.png(SampleComic.splash(scale: 2)!)!.write(to: out)
}
