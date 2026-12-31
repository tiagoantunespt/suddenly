import ComicCore
import CoreGraphics
import Foundation

/// For looking at what the app makes of somebody's photos.
/// artwork try people <file.png> <photo>…            everybody cut out
/// artwork try stage <file.png> <script> <style> <place> NAME/role=<photo or actor>[,<photo>]…   whole pages
/// artwork try books <file.png> [template]…            every kind of story with its covers, as a comic and as a storybook
enum Try {
    static func run(_ a: [String]) throws {
        if a.count > 5, a[0] == "stage" { return try stage(a) }
        if a.count > 1, a[0] == "cards" { return try cards(a[1]) }
        if a.count > 1, a[0] == "stories" { return try stories(a[1], Array(a.dropFirst(2))) }
        if a.count > 1, a[0] == "books" { return try books(a[1], Array(a.dropFirst(2))) }
        if a.count > 1, a[0] == "scripts" {
            for t in StoryTemplate.all {
                for n in max(1, t.fewest)...4 {
                    print("=====", t.name, n)
                    print(t.script(Array((t.roles.map(\.name) + ["UNCLE JOÃO", "RITA"]).prefix(n))).text)
                }
            }
            return
        }
        guard a.count > 2, a[0] == "people" else {
            return print(
                "Usage: artwork try people <file.png> <photo>… | stage <file.png> <script> <style> <place> NAME/role=<photo or actor>…")
        }
        var rows: [[CGImage]] = []
        for path in a.dropFirst(2) {
            let store = AssetStore()
            guard let id = store.add(contentsOf: URL(fileURLWithPath: path)), let image = store.image(id) else {
                print("not a picture:", path)
                continue
            }
            let start = Date()
            let found = SceneReader.figures(in: image)
            print(
                (path as NSString).lastPathComponent, found.count, "cut out in", String(format: "%.1f s", Date().timeIntervalSince(start)))
            rows.append(
                [image]
                    + found.map { one in
                        let f = one.image
                        let a = store.add(f)!
                        let e = store.extent(a)
                        let s = store.scene(a)
                        print(
                            one.isPet ? "  pet" : "  ", f.width, "x", f.height, "cut out:", store.comesCutOut(a), "left/right/below:",
                            e.cutLeft, e.cutRight, e.cutBelow, "faces:",
                            s.faces.map { "\(Int($0.box.midX * 100)),\(Int($0.box.midY * 100))" })
                        return f
                    })
        }
        try Exporter.png(sheet(rows, 260))!.write(to: URL(fileURLWithPath: a[1]))
    }

    /// Every template as it comes, with the actors, or only the ones named.
    static func stories(_ out: String, _ only: [String]) throws {
        var rows: [[CGImage]] = []
        for t in StoryTemplate.all where only.isEmpty || only.contains(t.id) {
            let store = AssetStore()
            var comic = Comic(size: t.size)
            comic.style.look = t.style.look
            comic.cast = t.cast
            comic.pages = []
            comic.follow(t.script(comic.cast.map(\.name)), store: store)
            comic.stage(usual: t.usual, store: store)
            rows.append(comic.pages.compactMap { Exporter(comic, store: store).bitmap($0, scale: 1.5) })
        }
        let tall = CGFloat(rows.flatMap { $0 }.map(\.height).max() ?? 100) + 24
        try Exporter.png(sheet(rows, tall))!.write(to: URL(fileURLWithPath: out))
    }

    /// Every template between its covers, as a comic and as a storybook.
    static func books(_ out: String, _ only: [String]) throws {
        var rows: [[CGImage]] = []
        for t in StoryTemplate.all where only.isEmpty || only.contains(t.id) {
            for isBook in [false, true] {
                let store = AssetStore()
                var comic = Comic(size: t.size)
                comic.style.look = t.style.look
                if isBook { comic.style.tellStories(on: t.size) }
                comic.cast = t.cast
                comic.pages = []
                let script = t.script(comic.cast.map(\.name))
                comic.follow(isBook ? script.pageByPage : script, store: store)
                comic.stage(usual: t.usual, store: store)
                comic.author = "Rosa Leal"
                let start = Date()
                comic.putOn(.cover, usual: t.usual, tone: t.tone, store: store)
                comic.putOn(.back, usual: t.usual, tone: t.tone, store: store)
                print(t.name, isBook ? "storybook" : "comic", "covers in", String(format: "%.2f s", Date().timeIntervalSince(start)))
                rows.append(comic.pages.compactMap { Exporter(comic, store: store).bitmap($0, scale: 1) })
            }
        }
        let tall = CGFloat(rows.flatMap { $0 }.map(\.height).max() ?? 100) + 24
        try Exporter.png(sheet(rows, tall, tight: true))!.write(to: URL(fileURLWithPath: out))
    }

    /// What the guide shows for every template: the poster, the cover, and everybody's portrait, the first one in every style.
    static func cards(_ out: String) throws {
        var rows: [[CGImage]] = []
        var start = Date()
        for t in StoryTemplate.all {
            let store = AssetStore()
            var c = Comic(size: t.size)
            c.style.look = t.style.look
            c.cast = t.cast
            c.title = t.script(c.cast.map(\.name)).title
            var row = [
                t.poster(CGSize(width: 440, height: 660))!,
                c.cover(CGSize(width: 440, height: 660), usual: t.usual, tone: t.tone, store: store)!,
            ]
            for (i, m) in c.cast.enumerated() {
                row.append(c.portrait(of: m.name, CGSize(width: 160, height: 148), card: i, store: store)!)
            }
            for s in Illustrator.Style.allCases {
                var d = c
                d.style.look = s.look
                row.append(d.portrait(of: c.cast[0].name, CGSize(width: 118, height: 110), store: store)!)
            }
            rows.append(row)
            print(t.name, String(format: "%.2f s", Date().timeIntervalSince(start)))
            start = Date()
        }
        try Exporter.png(sheet(rows, 420, tight: true, side: 290))!.write(to: URL(fileURLWithPath: out))
        try Exporter.png(SampleComic.splash(scale: 2, height: 660)!)!.write(
            to: URL(fileURLWithPath: out).deletingLastPathComponent().appendingPathComponent("splash.png"))
    }

    static func stage(_ a: [String]) throws {
        let store = AssetStore()
        let script = Script(parsing: try String(contentsOfFile: a[2], encoding: .utf8))
        let style = Illustrator.Style(rawValue: a[3]) ?? .clear
        var comic = Comic()
        comic.style.look = style.look
        for one in a.dropFirst(5) {
            let halves = one.split(separator: "=", maxSplits: 1).map(String.init)
            let who = halves[0].split(separator: "/", maxSplits: 1).map(String.init)
            var m = CastMember(name: who[0], role: who.count > 1 ? who[1] : "")
            for from in halves[1].split(separator: ",").map(String.init) {
                if let p = Player(rawValue: from) {
                    m.player = p
                    continue
                }
                let parts = from.split(separator: "#").map(String.init)
                guard let id = store.add(contentsOf: URL(fileURLWithPath: parts[0])), let image = store.image(id) else {
                    print("not a picture:", from)
                    continue
                }
                let found = SceneReader.figures(in: image)
                let n = parts.count > 1 ? Int(parts[1]) ?? 0 : 0
                if found.indices.contains(n), let cut = store.add(found[n].image) { m.photos.append(cut) } else { m.photos.append(id) }
            }
            comic.cast.append(m)
        }
        var start = Date()
        comic.pages = []
        comic.follow(script, store: store)
        print("lettered in", String(format: "%.1f s", Date().timeIntervalSince(start)))
        start = Date()
        comic.stage(usual: .init(Place(rawValue: a[4]) ?? .home), store: store)
        print("staged in", String(format: "%.1f s", Date().timeIntervalSince(start)))
        let pages = comic.pages.compactMap { Exporter(comic, store: store).bitmap($0, scale: 1.7) }
        try Exporter.png(sheet([pages], CGFloat(max(comic.size.width, comic.size.height)) * 1.7 + 24, tight: true))!.write(
            to: URL(fileURLWithPath: a[1]))
    }

    static func sheet(_ rows: [[CGImage]], _ tall: CGFloat, tight: Bool = false, side given: CGFloat? = nil) -> CGImage {
        let side = given ?? (tight ? CGFloat(rows[0][0].width) + 24 : tall)
        let wide = rows.map(\.count).max() ?? 1
        let w = CGFloat(wide) * side
        let h = CGFloat(rows.count) * tall
        let c = CGContext(
            data: nil, width: Int(w), height: Int(h), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(CGColor(srgbRed: 1, green: 0.72, blue: 0.8, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        for (j, row) in rows.enumerated() {
            for (i, im) in row.enumerated() {
                let k = min((side - 12) / CGFloat(im.width), (tall - 12) / CGFloat(im.height))
                let s = CGSize(width: CGFloat(im.width) * k, height: CGFloat(im.height) * k)
                c.draw(
                    im,
                    in: CGRect(
                        x: CGFloat(i) * side + (side - s.width) / 2, y: h - CGFloat(j + 1) * tall + (tall - s.height) / 2, width: s.width,
                        height: s.height))
            }
        }
        return c.makeImage()!
    }
}
