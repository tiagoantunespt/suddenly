import ComicCore
import CoreGraphics
import Foundation

/// Contact sheets of the actors who play whoever has no photo, and how long one picture takes. Usage: artwork troupe <folder> [player …]
enum TroupeSheet {
    static func run(_ a: [String]) throws {
        guard let path = a.first else { return print("Usage: artwork troupe <folder> [player …]") }
        let out = URL(fileURLWithPath: path)
        let who = a.count > 1 ? a.dropFirst().compactMap(Player.init) : Player.allCases
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        try Exporter.png(sheet(who, 420, marks: false))!.write(to: out.appendingPathComponent("moods.png"))
        try Exporter.png(sheet(who, 120, marks: false))!.write(to: out.appendingPathComponent("small.png"))
        try Exporter.png(busts(who))!.write(to: out.appendingPathComponent("busts.png"))
        try Exporter.png(sheet(who, 240, marks: true))!.write(to: out.appendingPathComponent("faces.png"))
        for p in who {
            let start = Date()
            for m in Player.Mood.allCases { _ = p.picture(m) }
            print(p.name, String(format: "%.0f ms", Date().timeIntervalSince(start) * 1000 / Double(Player.Mood.allCases.count)))
        }
    }

    /// Every actor in every mood with nothing around them, and every place by day and by night, for pictures that are put together
    /// outside the app, like the covers on the website's blog. Usage: artwork pieces <folder>
    static func pieces(_ a: [String]) throws {
        guard let path = a.first else { return print("Usage: artwork pieces <folder>") }
        let out = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        func write(_ image: CGImage, _ name: String) throws {
            try Exporter.png(image)!.write(to: out.appendingPathComponent(name + ".png"))
        }
        for p in Player.allCases {
            for m in Player.Mood.allCases { try write(p.picture(m, height: 1400), "\(p.rawValue)-\(m.rawValue)") }
        }
        for p in Place.allCases {
            for night in [false, true] {
                try write(p.picture(CGSize(width: 477, height: 738), night: night), "\(p.rawValue)-tall\(night ? "-night" : "")")
                try write(p.picture(CGSize(width: 738, height: 492), night: night), "\(p.rawValue)-wide\(night ? "-night" : "")")
            }
        }
    }

    private static func paper(_ w: CGFloat, _ h: CGFloat, _ body: (CGContext) -> Void) -> CGImage {
        let c = CGContext(
            data: nil, width: Int(w), height: Int(h), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(CGColor(srgbRed: 0.62, green: 0.72, blue: 0.78, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        body(c)
        return c.makeImage()!
    }

    /// Everybody in every mood, `tall` pixels high. With `marks`, where their faces and mouths are said to be.
    private static func sheet(_ who: [Player], _ tall: CGFloat, marks: Bool) -> CGImage {
        let moods = Player.Mood.allCases
        let w = tall * 0.92
        let h = tall * 1.06
        return paper(w * CGFloat(moods.count), h * CGFloat(who.count)) { c in
            for (j, p) in who.enumerated() {
                for (i, m) in moods.enumerated() {
                    let im = p.picture(m, height: tall)
                    let r = CGRect(
                        x: CGFloat(i) * w + (w - CGFloat(im.width)) / 2, y: CGFloat(who.count - 1 - j) * h + tall * 0.03,
                        width: CGFloat(im.width), height: tall)
                    c.draw(im, in: r)
                    guard marks else { continue }
                    let f = p.face(m)
                    c.setStrokeColor(CGColor(srgbRed: 1, green: 0, blue: 0.6, alpha: 1))
                    c.setLineWidth(2)
                    c.stroke(
                        CGRect(
                            x: r.minX + f.box.minX * r.width, y: r.maxY - f.box.maxY * r.height, width: f.box.width * r.width,
                            height: f.box.height * r.height))
                    c.setFillColor(CGColor(srgbRed: 0, green: 1, blue: 0.3, alpha: 1))
                    c.fillEllipse(
                        in: CGRect(x: r.minX + f.mouth.x * r.width - 4, y: r.maxY - f.mouth.y * r.height - 4, width: 8, height: 8))
                }
            }
        }
    }

    /// Everybody from the waist up, the way a close panel shows them.
    private static func busts(_ who: [Player]) -> CGImage {
        let side: CGFloat = 380
        let moods = Player.Mood.allCases
        return paper(side * CGFloat(moods.count), side * CGFloat(who.count)) { c in
            for (j, p) in who.enumerated() {
                for (i, m) in moods.enumerated() {
                    let im = p.picture(m, height: 1200)
                    let f = p.face(m)
                    let k = side * 0.44 / (f.box.height * 1200)
                    let w = CGFloat(im.width) * k
                    let h = 1200 * k
                    let cell = CGRect(x: CGFloat(i) * side, y: CGFloat(who.count - 1 - j) * side, width: side, height: side)
                    c.saveGState()
                    c.clip(to: cell.insetBy(dx: 3, dy: 3))
                    c.interpolationQuality = .high
                    c.draw(
                        im,
                        in: CGRect(x: cell.midX - f.box.midX * w, y: cell.maxY - side * 0.42 - (1 - f.box.midY) * h, width: w, height: h))
                    c.restoreGState()
                }
            }
        }
    }
}
