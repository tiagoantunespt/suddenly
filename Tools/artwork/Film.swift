import ComicCore
import CoreGraphics
import CoreText
import Foundation

/// Takes a comic apart for the film in video/: every panel, balloon and sound effect as the shapes the app draws, and the pictures in each look.
enum Film {
    typealias JSON = [String: Any]

    // MARK: Shapes

    static func round(_ v: CGFloat) -> Double { (Double(v) * 100).rounded() / 100 }
    static func list(_ r: CGRect) -> [Double] { [round(r.minX), round(r.minY), round(r.width), round(r.height)] }
    static func list(_ p: CGPoint) -> [Double] { [round(p.x), round(p.y)] }
    static func hex(_ i: Ink) -> String {
        String(format: "#%02X%02X%02X", Int((i.r * 255).rounded()), Int((i.g * 255).rounded()), Int((i.b * 255).rounded()))
    }

    static func svg(_ path: CGPath) -> String {
        var out = ""
        func n(_ p: CGPoint) -> String { "\(round(p.x)) \(round(p.y))" }
        path.applyWithBlock { e in
            let p = e.pointee.points
            switch e.pointee.type {
            case .moveToPoint: out += "M\(n(p[0]))"
            case .addLineToPoint: out += "L\(n(p[0]))"
            case .addQuadCurveToPoint: out += "Q\(n(p[0])) \(n(p[1]))"
            case .addCurveToPoint: out += "C\(n(p[0])) \(n(p[1])) \(n(p[2]))"
            case .closeSubpath: out += "Z"
            @unknown default: break
            }
        }
        return out
    }

    /// The letters of a line as one outline, placed the way the page places them.
    static func outline(_ line: CTLine, at p: CGPoint) -> CGPath {
        let all = CGMutablePath()
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let n = CTRunGetGlyphCount(run)
            let font = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String] as! CTFont
            var glyphs = [CGGlyph](repeating: 0, count: n)
            var at = [CGPoint](repeating: .zero, count: n)
            CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: 0), &at)
            for i in 0..<n {
                if let g = CTFontCreatePathForGlyph(font, glyphs[i], nil) {
                    all.addPath(g, transform: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: p.x + at[i].x, ty: p.y - at[i].y))
                }
            }
        }
        return all
    }

    static func balloon(_ b: Balloon, _ style: ComicStyle) -> JSON {
        let art = BalloonArt(b, style: style)
        let t = art.text
        let lines = t.lines.map { l -> String in
            let x = b.kind == .caption ? b.center.x - t.body.width / 2 + t.fontSize * 0.75 : b.center.x - l.width / 2
            return svg(outline(l.line, at: CGPoint(x: x, y: b.center.y + l.center + t.capHeight / 2)))
        }
        return [
            "kind": b.kind.rawValue, "words": b.text, "center": list(b.center), "size": [round(t.body.width), round(t.body.height)],
            "bounds": list(art.bounds), "outline": svg(art.outline), "puffs": art.puffs.map(list),
            "lines": lines, "fill": hex(b.fill ?? b.defaultFill), "stroke": style.balloonStroke * (b.kind == .shout ? 1.7 : 1),
            "tips": b.tails.map { list($0.tip) },
        ]
    }

    /// A sound effect around zero, before it is turned: each letter by itself, so they can land one at a time.
    static func effect(_ e: SoundEffect) -> JSON {
        let art = EffectArt(e)
        var rings: [(CGRect, CGMutablePath)] = []
        var ring = CGMutablePath()
        art.letters.applyWithBlock { x in
            let p = x.pointee.points
            switch x.pointee.type {
            case .moveToPoint:
                ring = CGMutablePath()
                ring.move(to: p[0])
            case .addLineToPoint: ring.addLine(to: p[0])
            case .addQuadCurveToPoint: ring.addQuadCurve(to: p[1], control: p[0])
            case .addCurveToPoint: ring.addCurve(to: p[2], control1: p[0], control2: p[1])
            case .closeSubpath:
                ring.closeSubpath()
                rings.append((ring.boundingBoxOfPath, ring))
            @unknown default: break
            }
        }
        // Holes and dots belong to the letter they share most of their width with.
        var letters: [(CGRect, CGMutablePath)] = []
        for (box, path) in rings where box.width > 0.4 && box.height > 0.4 {
            if let i = letters.indices.last(where: {
                min(letters[$0].0.maxX, box.maxX) - max(letters[$0].0.minX, box.minX) > min(box.width, letters[$0].0.width) * 0.6
            }) {
                letters[i].1.addPath(path)
                letters[i].0 = letters[i].0.union(box)
            } else {
                letters.append((box, path))
            }
        }
        var out: JSON = [
            "words": e.text, "center": list(e.center), "turn": Double(e.rotation), "size": e.size, "bounds": list(art.bounds),
            "reach": list(art.reach(e)), "letters": letters.map { svg($0.1) }, "boxes": letters.map { list($0.0) },
            "top": hex(e.top), "bottom": hex(e.bottom), "outline": hex(e.outline), "outlineWidth": e.outlineWidth, "depth": e.depth,
        ]
        if let halo = e.halo { out["halo"] = hex(halo) }
        if let burst = e.burst {
            out["burst"] = hex(burst)
            out["star"] = svg(EffectArt.star(around: art.bounds, seed: e.id))
        }
        return out
    }

    static func panels(_ comic: Comic, _ page: Page, _ store: AssetStore) -> [JSON] {
        comic.layout(page).panels.map { p in
            var out: JSON = ["outline": p.outline.points.map(list), "bounds": list(p.bounds)]
            if let picture = p.panel.picture {
                out["picture"] = list(picture.placement(of: store.size(picture.asset), in: PageRenderer.pictureRect(p)))
                out["asset"] = picture.asset
                out["popsOut"] = p.panel.popsOut
            }
            return out
        }
    }

    // MARK: Pictures

    static func save(_ image: CGImage?, _ url: URL) throws {
        guard let image, let data = url.pathExtension == "png" ? Exporter.png(image) : Exporter.jpeg(image) else {
            print("could not draw \(url.lastPathComponent)")
            return
        }
        try data.write(to: url)
    }

    /// One picture on a page of its own, with nothing around it.
    static func plate(_ store: AssetStore, _ id: String, _ look: Look, scale: CGFloat) -> CGImage? {
        var c = Comic(size: .screen)
        c.style.margin = 0
        c.style.borderWidth = 0
        c.style.look = look
        c.pages = [Page(root: .panel(Panel(picture: Picture(asset: id), border: .none)))]
        return Exporter(c, store: store).bitmap(c.pages[0], scale: scale)
    }

    static func write(_ json: Any, _ url: URL) throws {
        try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys, .withoutEscapingSlashes]).write(to: url)
    }

    // MARK: Everything

    /// film page <comic> <folder> <before>: the page, its parts, and its pictures in every look. "Before" is the same comic with its sound effect still small.
    static func page(_ file: URL, _ out: URL, before: URL) throws {
        let (comic, store) = try ComicPackage.read(file)
        let page = comic.pages[0]
        let layout = comic.layout(page)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        var balloons: [JSON] = []
        var effects: [JSON] = []
        for e in page.elements {
            switch e {
            case .balloon(let b): balloons.append(balloon(b, comic.style))
            case .effect(let x): effects.append(effect(x))
            case .sticker: break
            }
        }
        // Where the first sound effect was before anyone pulled it larger.
        var quiet: JSON = [:]
        for case .effect(let x) in try ComicPackage.read(before).0.pages[0].elements {
            quiet = ["center": list(x.center), "size": round(x.size)]
            break
        }
        try write(
            [
                "size": [comic.size.width, comic.size.height], "border": comic.style.borderWidth, "panels": panels(comic, page, store),
                "balloons": balloons, "effects": effects, "quiet": quiet,
            ], out.appendingPathComponent("page.json"))
        for look in Look.allCases {
            var c = comic
            c.style.look = look
            var whole = page
            whole.root.updateAllPanels { $0.look = nil }
            c.pages = [whole]
            if look != .original {
                try save(Exporter(c, store: store).bitmap(whole, scale: 2.2), out.appendingPathComponent("whole-\(look.rawValue).jpg"))
            }
            var bare = page
            bare.elements = []
            bare.root.updateAllPanels {
                $0.look = nil
                $0.popsOut = false
            }
            c.pages = [bare]
            try save(Exporter(c, store: store).bitmap(bare, scale: 4), out.appendingPathComponent("page-\(look.rawValue).jpg"))
            // The panel the camera goes into is drawn finer.
            for (i, p) in layout.panels.enumerated() where i == 2 {
                let r = PageRenderer(c, store: store)
                let q = c.layout(bare).panels[i]
                // All of the photo, also what the panel hides.
                let all = p.panel.picture.map { $0.placement(of: store.size($0.asset), in: PageRenderer.pictureRect(p)) }
                if let job = r.job(for: q, scale: 7, region: all) {
                    try save(Inker.shared.render(job, from: store), out.appendingPathComponent("close-\(look.rawValue).jpg"))
                }
                if p.panel.popsOut,
                    let job = PageRenderer(comic, store: store).job(for: p, scale: 5, region: PageRenderer.pictureRect(p), cutout: true)
                {
                    var j = job
                    j.look = look
                    try save(Inker.shared.render(j, from: store), out.appendingPathComponent("popout-\(look.rawValue).png"))
                }
            }
        }
    }

    /// film cuts <comic> …: the panels of several comics, one after the other.
    static func cuts(_ files: [URL], _ out: URL) throws {
        try write(
            files.map { f -> [JSON] in
                let (c, s) = try ComicPackage.read(f)
                return panels(c, c.pages[0], s)
            }, out)
    }

    /// film words <folder>: the balloons and noises that are not part of the page.
    static func words(_ out: URL) throws {
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        var style = ComicStyle()
        style.balloonStroke = 1.3
        func say(_ kind: Balloon.Kind, _ text: String, tail: CGPoint? = nil, bend: Double = 0, width: Double? = nil, seed: UInt64) -> JSON {
            var dice = Dice(seed)
            let id = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, UInt8(dice.next() * 255)))
            return balloon(
                Balloon(id: id, kind: kind, text: text, center: .zero, width: width, tails: tail.map { [Tail(tip: $0, bend: bend)] } ?? []),
                style)
        }
        let said: JSON = [
            "comic": say(.shout, "it’s a *comic!*", tail: CGPoint(x: -72, y: 34), bend: 0.15, seed: 4),
            "again": say(.speech, "Read it *again*.", tail: CGPoint(x: -37, y: 30), bend: 0.25, seed: 7),
        ]
        let name = SoundEffect(
            id: UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 3, 99)), text: "SUDDENLY", center: .zero, size: 64, rotation: -0.055,
            shape: .bulge, amount: 0.34, top: .red, bottom: .red, outlineWidth: 3.2, halo: nil, depth: 6)
        var noises: [JSON] = []
        for (k, p) in EffectPreset.all.enumerated() {
            var e = p.effect()
            e.id = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 3, UInt8(k + 11)))
            var one = effect(e)
            // The same word at every bend, for the slider.
            if k == 0 || k == 3 || k == 5 {
                one["bends"] = stride(from: 0.0, through: 1.2, by: 0.1).map { a -> JSON in
                    var f = e
                    f.amount = a
                    let j = effect(f)
                    return ["letters": j["letters"]!, "bounds": j["bounds"]!]
                }
            }
            noises.append(one)
        }
        try write(["said": said, "noises": noises, "title": effect(name)], out.appendingPathComponent("words.json"))
    }

    /// film plate <photo> <name> <folder> [looks…]: one photo filling the frame, in some looks.
    static func plates(_ photo: URL, _ name: String, _ out: URL, _ looks: [Look]) throws {
        let store = AssetStore()
        guard let id = store.add(contentsOf: photo) else {
            print("not a picture")
            return
        }
        for look in looks { try save(plate(store, id, look, scale: 4), out.appendingPathComponent("\(name)-\(look.rawValue).jpg")) }
    }

    /// film whole <photo> <name> <folder> <width> <scale> <like> <look>…: a whole photo, whatever its shape, `width` points wide on the page.
    /// `like` is the photo whose lights and darks it goes by: "-" for its own.
    static func whole(_ photo: URL, _ name: String, _ out: URL, width: Double, scale: Double, like: String, _ looks: [Look]) throws {
        let store = AssetStore()
        guard let id = store.add(contentsOf: photo) else {
            print("not a picture")
            return
        }
        let levels = like == "-" ? nil : store.add(contentsOf: URL(fileURLWithPath: like)).flatMap { store.image($0) }.map { Levels($0) }
        let size = store.size(id)
        let r = CGRect(x: 0, y: 0, width: width, height: width * size.height / size.width)
        for look in looks {
            try save(
                Inker.shared.render(PictureJob(asset: id, placed: r, region: r, look: look, scale: scale), from: store, levels: levels),
                out.appendingPathComponent("\(name)-\(look.rawValue).png"))
        }
    }

    /// film scene <photo>…: what the app's eyes find in photos, as JSON.
    static func scenes(_ photos: [URL]) throws {
        let store = AssetStore()
        for p in photos {
            guard let id = store.add(contentsOf: p) else { continue }
            let data = try JSONEncoder().encode(store.scene(id))
            print("\"\(p.deletingPathExtension().lastPathComponent)\": \(String(decoding: data, as: UTF8.self)),")
        }
    }

    /// film sticker <photo> <name> <folder> [look]: the subject cut out by the app, with its white edge.
    static func sticker(_ photo: URL, _ name: String, _ out: URL, _ look: Look, edge: Double) throws {
        let store = AssetStore()
        guard let id = store.add(contentsOf: photo) else {
            print("not a picture")
            return
        }
        let size = store.size(id)
        let r = CGRect(x: 0, y: 0, width: 300, height: 300 * size.height / size.width)
        let room = r.insetBy(dx: -edge * 1.5, dy: -edge * 1.5)
        try save(
            Inker.shared.render(
                PictureJob(asset: id, placed: r, region: room, look: look, scale: 4, cutout: true, edge: edge), from: store),
            out.appendingPathComponent("\(name).png"))
    }

    /// film cover <photo> <folder>: the front of the comic the robot reads at the end.
    static func cover(_ photo: URL, _ out: URL) throws {
        let store = AssetStore()
        guard let id = store.add(contentsOf: photo) else {
            print("not a picture")
            return
        }
        var c = Comic(size: .comicBook)
        c.style.margin = 0
        c.style.borderWidth = 0
        c.style.look = .ink
        let name = SoundEffect(
            text: "KEEPER", center: CGPoint(x: 236, y: 128), size: 100, rotation: -0.05, shape: .bulge, amount: 0.42, top: .yellow,
            bottom: .orange, outlineWidth: 4, halo: .white, depth: 8)
        let the = SoundEffect(
            text: "THE", center: CGPoint(x: 92, y: 44), size: 40, rotation: -0.07, shape: .straight, amount: 0, top: .white, bottom: .white,
            outlineWidth: 3.5, halo: nil, depth: 4)
        let line = Balloon(kind: .caption, text: "Nine years of dark. One *hungry* cat.", center: CGPoint(x: 238, y: 690), scale: 1.9)
        c.pages = [
            Page(
                root: .panel(Panel(picture: Picture(asset: id, center: CGPoint(x: 0.5, y: 0.56), zoom: 1.12), border: .none)),
                elements: [.effect(name), .effect(the), .balloon(line)])
        ]
        try save(Exporter(c, store: store).bitmap(c.pages[0], scale: 2.6), out.appendingPathComponent("cover.jpg"))
    }

    static func run(_ a: [String]) throws {
        func url(_ i: Int) -> URL { URL(fileURLWithPath: a[i]) }
        switch a.first {
        case "page" where a.count == 4: try page(url(1), url(2), before: url(3))
        case "grip" where a.count == 2:
            // Where to take hold of the first sound effect: its middle, then its lower right corner.
            let (c, _) = try ComicPackage.read(url(1))
            for case .effect(let e) in c.pages[0].elements {
                let r = EffectArt(e).reach(e)
                let p = CGPoint(x: e.center.x + r.maxX, y: e.center.y + r.maxY).rotated(around: e.center, by: e.rotation)
                print(e.center.x, e.center.y, p.x, p.y)
                break
            }
        case "cuts" where a.count > 2: try cuts((1..<a.count - 1).map(url), url(a.count - 1))
        case "words" where a.count == 2: try words(url(1))
        case "cover" where a.count == 3: try cover(url(1), url(2))
        case "plate" where a.count > 4: try plates(url(1), a[2], url(3), a[4...].compactMap(Look.init))
        case "whole" where a.count > 7:
            try whole(url(1), a[2], url(3), width: Double(a[4]) ?? 320, scale: Double(a[5]) ?? 4, like: a[6], a[7...].compactMap(Look.init))
        case "scene" where a.count > 1: try scenes(a[1...].map { URL(fileURLWithPath: $0) })
        case "sticker" where a.count > 3: try sticker(url(1), a[2], url(3), a.count > 4 ? Look(rawValue: a[4]) ?? .ink : .ink, edge: 5)
        default:
            print(
                "Usage: artwork film page <comic> <folder> <the comic before its last step> | cuts <comic>… <file.json> | grip <comic> | words <folder> | cover <photo> <folder> | plate <photo> <name> <folder> <look>… | whole <photo> <name> <folder> <width> <scale> <like> <look>… | scene <photo>… | sticker <photo> <name> <folder> [look]"
            )
        }
    }
}
