import CoreGraphics
import Foundation

private func hex(_ v: UInt32, _ a: Double = 1) -> Ink { Ink(hex: v, alpha: a) }

/// "The Keeper", the two-page story that comes with the app. Every picture is drawn by the code below, so nothing in it belongs to anyone else.
public enum SampleComic {
    public static let script = """
        The Keeper

        PAGE 1
        PANEL 1: Night. A dark lighthouse on a rock, waves all around.
        CAPTION: The light had been dark for nine years.
        PANEL 2: A cat in a red neckerchief sits on the wall under the moon, unimpressed.
        CAT (thinking): Nobody has fed me since *Tuesday*.
        PANEL 3: At the top of the tower the great lamp bursts into life.
        SFX: KLANG!
        PANEL 4: Close on the cat, every hair on end.
        CAT (shouting): ?!
        PANEL 5: A robot in a keeper's cap fills the doorway, light pouring out around it. The cat looks up from the path.
        ROBOT (radio): Good evening. I am the new keeper.
        CAT: Do you have *fish*?

        PAGE 2
        PANEL 1: Inside. The robot reads a large red manual.
        ROBOT (radio): The manual says *ships*. It does not mention fish.
        PANEL 2: Very close on the cat. Its eyes narrow.
        CAT: Read it *again*.
        PANEL 3: They look at each other across an empty bowl.
        PANEL 4: The light sweeps over the sea. A fishing boat follows it home. Two friends watch from the rocks.
        CAPTION: And so the light came back.
        CAPTION: And so did the *fish*.
        """

    public static let cast = [
        CastMember(name: "CAT", look: "a small cream-white cat with one dark gray ear and eye patch, green eyes and a red neckerchief"),
        CastMember(
            name: "ROBOT",
            look: "a round mint-green metal robot with a dark visor, two glowing yellow eyes, brass shoulders and a navy keeper's cap"),
    ]

    public static func make() -> (Comic, AssetStore) {
        var comic = Comic(title: "The Keeper", script: script, cast: cast)
        let store = AssetStore()
        let words = Script(parsing: script)
        let b = LayoutTemplate.Builder(size: comic.frame.size, gutter: comic.style.gutter)
        let one: (LayoutTemplate.Builder) -> PanelNode = { _ in .panel(Panel()) }
        comic.pages = [
            Page(
                root: b.rows(
                    [0.92, 1, 1.2], slant: [0, 0.022],
                    [
                        one, { $0.columns([1.12, 1], slant: [0.05], [one, one]) },
                        { $0.columns([0.78, 1.3], slant: [-0.04], [one, one]) },
                    ])),
            Page(root: b.rows([1.04, 0.62, 1.34], [{ $0.columns([1.32, 1], slant: [0.04], [one, one]) }, one, one])),
        ]
        comic.pages[1].root.updatePanel(comic.layout(comic.pages[1]).panels[3].id) { $0.bleeds = true }
        let scenes = [[dark, onTheWall, klang, startled, doorway], [manual, again, stare, home]]
        for i in comic.pages.indices {
            for (k, p) in comic.layout(comic.pages[i]).panels.enumerated() {
                let r = PageRenderer.pictureRect(p)
                let scene = scenes[i][k]
                let image = Sketch.picture(r.size) { s, w, h in _ = scene(s, w, h) }
                guard let id = store.add(image) else { continue }
                // Who is where is known, so nobody has to guess it from the drawing.
                var info = SceneReader.read(image)
                info.faces = faces(scene, r.size)
                store.setScene(info, for: id)
                comic.pages[i].root.updatePanel(p.id) {
                    $0.picture = Picture(asset: id)
                    $0.note = words.pages[i].panels[k].description
                }
            }
        }
        for i in comic.pages.indices { comic.pages[i] = AutoLetterer(comic, store: store).letter(comic.pages[i], with: words.pages[i]) }
        // One touch by hand: the noise breaks out over the top of its panel.
        let lamp = comic.layout(comic.pages[0]).panels[2].bounds
        for (k, e) in comic.pages[0].elements.enumerated() {
            guard case .effect(var noise) = e else { continue }
            noise.center = CGPoint(x: lamp.midX + 3, y: lamp.minY + lamp.height * 0.17)
            noise.size *= 1.12
            comic.pages[0].elements[k] = .effect(noise)
        }
        return (comic, store)
    }

    typealias Scene = (Sketch, CGFloat, CGFloat) -> [SceneInfo.Face]

    private static func faces(_ scene: Scene, _ size: CGSize) -> [SceneInfo.Face] {
        var found: [SceneInfo.Face] = []
        _ = Sketch.picture(size, scale: 0.2) { s, w, h in found = scene(s, w, h) }
        return found
    }
    private static func face(_ name: String, _ x: CGFloat, _ y: CGFloat, _ k: CGFloat, _ w: CGFloat, _ h: CGFloat, mouth: CGFloat = 0.45)
        -> SceneInfo.Face
    {
        SceneInfo.Face(
            box: CGRect(x: (x - k) / w, y: (y - k) / h, width: 2 * k / w, height: 1.9 * k / h),
            mouth: CGPoint(x: x / w, y: (y + k * mouth) / h), name: name)
    }

    // MARK: Page 1

    static func dark(_ s: Sketch, _ w: CGFloat, _ h: CGFloat) -> [SceneInfo.Face] {
        let sea = h * 0.7
        Stage.sky(s, w, h, horizon: sea)
        Stage.moon(s, w * 0.3, h * 0.36, 19)
        for (x, y, k) in [(0.16, 0.5, 1.5), (0.46, 0.24, 1.2), (0.92, 0.42, 1.7), (0.4, 0.62, 1.1)] as [(CGFloat, CGFloat, CGFloat)] {
            Stage.cloud(s, w * x, h * y, k, hex(0x3E62A2))
        }
        Stage.sea(s, w, h, from: sea)
        for k in 0..<6 {
            let y = sea + 6 + CGFloat(k) * 7
            s.brush(
                [(w * 0.3 - 16 + CGFloat(k % 2) * 6, y), (w * 0.3, y - 1.5), (w * 0.3 + 14 - CGFloat(k % 3) * 5, y)], 1.5, hex(0xFFF0B8))
        }
        Stage.rock(
            s,
            top: [
                (w * 0.5, h * 0.94), (w * 0.55, h * 0.8), (w * 0.6, h * 0.77), (w * 0.64, h * 0.7), (w * 0.72, h * 0.67),
                (w * 0.8, h * 0.68), (w * 0.86, h * 0.75), (w * 0.93, h * 0.79), (w * 0.99, h * 0.94),
            ], bottom: h * 1.05)
        s.at(w * 0.735, h * 0.69, h * 0.0545) { Stage.lighthouse($0, lit: false) }
        s.shape(Sketch.box(w * 0.79, h * 0.57, 40, 24), hex(0x9FABD2), 1.2)
        s.shape(
            Sketch.poly([(w * 0.79 - 5, h * 0.58), (w * 0.79 + 7, h * 0.47), (w * 0.79 + 34, h * 0.47), (w * 0.79 + 46, h * 0.58)]),
            hex(0x4A4F7C), 1.2)
        s.shape(Sketch.box(w * 0.79 + 8, h * 0.615, 8, 8), hex(0x1C2748), 0.8)
        s.shape(Sketch.box(w * 0.79 + 24, h * 0.615, 8, 8), hex(0x1C2748), 0.8)
        for k in 0..<5 {
            let x = w * 0.5 + CGFloat(k) * 48
            s.brush([(x, h * 0.93), (x + 12, h * 0.885), (x + 26, h * 0.93), (x + 40, h * 0.9)], 2, .white)
        }
        return []
    }

    static func onTheWall(_ s: Sketch, _ w: CGFloat, _ h: CGFloat) -> [SceneInfo.Face] {
        Stage.sky(s, w, h, horizon: h, stars: 16, seed: 8)
        Stage.moon(s, w * 0.64, h * 0.56, h * 0.31, full: true)
        Stage.cloud(s, w * 0.2, h * 0.62, 2, hex(0x3E62A2))
        Stage.cloud(s, w * 0.95, h * 0.42, 1.8, hex(0x3E62A2))
        Stage.wall(s, CGRect(x: 0, y: h * 0.83, width: w, height: h * 0.2), brick: 34)
        s.shape(Sketch.box(-4, h * 0.79, w + 8, 12, 3), hex(0x9AA3CC), 1.3)
        let x = w * 0.62
        let y = h * 0.5
        let k = h * 0.108
        s.at(x, y, k) { Cat(eyes: .bored, look: -0.7).sitting($0) }
        return [face("CAT", x, y, k, w, h)]
    }

    static func klang(_ s: Sketch, _ w: CGFloat, _ h: CGFloat) -> [SceneInfo.Face] {
        let x = w * 0.5
        let y = h * 0.74
        s.fill(Sketch.box(0, 0, w, h), hex(0xFFC21F))
        for k in 0..<22 {
            let a = CGFloat(k) / 22 * 2 * .pi
            let r = w + h
            let d: CGFloat = 0.075 + CGFloat(k % 3) * 0.012
            s.fill(
                Sketch.poly([(x, y), (x + cos(a - d) * r, y + sin(a - d) * r), (x + cos(a + d) * r, y + sin(a + d) * r)]), hex(0xFFF4B0))
        }
        s.glow(x, y, h * 0.5, hex(0xFFFFFF, 0.95))
        s.at(x, y, h * 0.035, turn: -0.09) { s in
            s.shape(Sketch.poly([(-6.4, 16), (-5.2, 6.6), (5.2, 6.6), (6.4, 16)]), hex(0xE23B30), 1.4)
            let glass = Sketch.box(-3.9, -4.6, 7.8, 9.6)
            s.fill(glass, hex(0xFFFBE0))
            for r in [CGFloat(3.4), 2.6, 1.8] {
                s.shape(Sketch.oval(0, 0.2, r, r * 1.25), r > 3 ? hex(0xFFE97A) : r > 2 ? hex(0xFFF3B5) : .white, 0.9)
            }
            s.line(glass, 1.5)
            for q in [CGFloat(-1.3), 1.3] { s.line(Sketch.curve([(q, -4.6), (q, 5)]), 1.1) }
            s.shape(Sketch.blob([(-5, -4.4), (-3.7, -7.2), (0, -9), (3.7, -7.2), (5, -4.4), (0, -4)]), hex(0xE23B30), 1.6)
            s.brush([(-3.2, -5.6), (-2.2, -7), (-0.8, -7.8)], 1.8, .white)
            s.shape(Sketch.oval(0, -9.6, 0.8), hex(0xF0B23E), 1.2)
            s.shape(Sketch.box(-7.4, 5, 14.8, 1.8, 0.3), .white, 1.5)
            for k in 0..<9 {
                let q = -7 + CGFloat(k) * 1.75
                s.line(Sketch.curve([(q, 5), (q, 1.4)]), 1.1)
            }
            s.line(Sketch.curve([(-7.2, 1.4), (7.2, 1.4)]), 1.7)
        }
        return []
    }

    static func startled(_ s: Sketch, _ w: CGFloat, _ h: CGFloat) -> [SceneInfo.Face] {
        let x = w * 0.5
        let y = h * 0.64
        let k = min(w * 0.335, h * 0.27)
        s.fill(Sketch.box(0, 0, w, h), hex(0xF15A2B))
        for q in 0..<30 {
            let a = CGFloat(q) / 30 * 2 * .pi
            let r = w + h
            let d: CGFloat = 0.03 + CGFloat(q % 4) * 0.011
            s.fill(
                Sketch.poly([
                    (x + cos(a) * k * 1.35, y + sin(a) * k * 1.35), (x + cos(a - d) * r, y + sin(a - d) * r),
                    (x + cos(a + d) * r, y + sin(a + d) * r),
                ]), hex(0xFFD62E))
        }
        s.at(x, y, k, turn: 0.05) { s in
            var spikes: [Sketch.P] = [(-0.62, 0.5)]
            for q in 0..<8 {
                let t = CGFloat(q)
                spikes.append((-0.85 - t * 0.07 - 0.2, 0.8 + t * 0.26))
                spikes.append((-0.75 - t * 0.07, 0.95 + t * 0.26))
            }
            let right = spikes.reversed().map { (-$0.0, $0.1) }
            s.shape(Sketch.poly(spikes + right), Cat.fur, 1.35)
            s.shape(Sketch.blob([(-0.78, 0.62), (0, 0.9), (0.78, 0.62), (0.76, 0.88), (0, 1.14), (-0.76, 0.88)]), Cat.scarf, 1.1)
            Cat(eyes: .wide, puffed: true, lit: hex(0xFFD62E)).head(s)
        }
        return [face("CAT", x, y, k, w, h, mouth: 0.5)]
    }

    static func doorway(_ s: Sketch, _ w: CGFloat, _ h: CGFloat) -> [SceneInfo.Face] {
        let x = w * 0.6
        let floor = h * 0.86
        Stage.wall(s, CGRect(x: 0, y: 0, width: w, height: floor), brick: 32, light: hex(0x6A74A6), dark: hex(0x474F80), seed: 4)
        s.fade(Sketch.box(0, floor, w, h - floor), hex(0x39406E), hex(0x1D2246), (0, floor), (0, h))
        let door = Sketch.box(x - w * 0.27, h * 0.17, w * 0.54, h * 0.9, w * 0.27)
        s.clip(Sketch.box(0, 0, w, floor)) {
            s.fill(door, hex(0xFFD95A))
            s.glow(x, h * 0.5, w * 0.4, hex(0xFFF8D0))
            s.line(Sketch.box(x - w * 0.27 - 5, h * 0.17 - 5, w * 0.54 + 10, h, w * 0.27 + 5), 4.4, hex(0x9AA3CC))
            s.line(Sketch.box(x - w * 0.27 - 9, h * 0.17 - 9, w * 0.54 + 18, h, w * 0.27 + 9), 1)
            s.line(door, 1.4)
        }
        s.fill(Sketch.poly([(x - w * 0.27, floor), (x + w * 0.27, floor), (x + w * 0.4, h), (x - w * 0.62, h)]), hex(0xFFD95A))
        s.line(Sketch.curve([(0, floor), (x - w * 0.27, floor)]), 1.2)
        s.line(Sketch.curve([(x + w * 0.27, floor), (w, floor)]), 1.2)
        let k = h * 0.107
        let y = h * 0.43
        s.at(x, y, k) { Robot(look: -0.8, down: 0.6, right: [(1.05, 1.5), (1.75, 1.0), (1.72, 0.05)]).draw($0) }
        let cx = w * 0.2
        let cy = h * 0.71
        let ck = h * 0.092
        s.at(cx, cy, ck) { Cat(back: true, lit: hex(0xFFE27A)).sitting($0) }
        return [face("CAT", cx, cy, ck, w, h, mouth: -0.2), face("ROBOT", x, y, k * 1.1, w, h, mouth: 0.42)]
    }

    // MARK: Page 2

    static func manual(_ s: Sketch, _ w: CGFloat, _ h: CGFloat) -> [SceneInfo.Face] {
        Stage.planks(s, w, h, floor: h * 1.2)
        Stage.porthole(s, w * 0.15, h * 0.5, h * 0.115)
        let x = w * 0.5
        let y = h * 0.58
        let k = h * 0.14
        s.glow(x, y, h * 0.6, hex(0xFFD98A, 0.55))
        Stage.lantern(s, w * 0.9, h * 0.44, h * 0.045)
        s.at(x, y, k) {
            Robot(
                look: 0.1, down: 1, left: [(-1.05, 1.5), (-1.75, 2.0), (-1.36, 2.55)], right: [(1.05, 1.5), (1.75, 2.0), (1.36, 2.55)],
                book: true
            ).draw($0)
        }
        return [face("ROBOT", x, y, k * 1.1, w, h, mouth: 0.45)]
    }

    static func again(_ s: Sketch, _ w: CGFloat, _ h: CGFloat) -> [SceneInfo.Face] {
        s.fade(Sketch.box(0, 0, w, h), hex(0xE8402E), hex(0x8E1B34), (0, 0), (0, h))
        let x = w * 0.5
        let y = h * 0.7
        let k = w * 0.43
        s.at(x, y, k) { s in
            s.shape(Sketch.blob([(-0.6, 0.4), (-1.0, 1.5), (0, 2), (1.0, 1.5), (0.6, 0.4)]), Cat.fur, 1.35)
            Cat(eyes: .narrow).head(s)
        }
        return [face("CAT", x, y, k * 0.8, w, h)]
    }

    static func stare(_ s: Sketch, _ w: CGFloat, _ h: CGFloat) -> [SceneInfo.Face] {
        Stage.planks(s, w, h, floor: h * 0.9)
        Stage.porthole(s, w * 0.5, h * 0.33, h * 0.17)
        s.shape(Sketch.box(w * 0.36, h * 0.8, w * 0.6, h * 0.09, 3), hex(0x8E5230), 1.4)
        for q in [0.4, 0.9] as [CGFloat] { s.shape(Sketch.box(w * q, h * 0.89, 9, h * 0.2), hex(0x6E3A22), 1.1) }
        let k = h * 0.215
        s.at(w * 0.2, h * 0.47, k) {
            Robot(look: 1, left: [(-1.05, 1.5), (-1.62, 2.1), (-1.5, 2.95)], right: [(1.05, 1.5), (1.5, 2.2), (1.35, 3)]).draw($0)
        }
        s.shape(
            Sketch.blob([
                (w * 0.5 - 21, h * 0.7), (w * 0.5, h * 0.72), (w * 0.5 + 21, h * 0.7), (w * 0.5 + 16, h * 0.8), (w * 0.5, h * 0.815),
                (w * 0.5 - 16, h * 0.8),
            ]), hex(0x4FA7D8), 1.3)
        s.shape(Sketch.oval(w * 0.5, h * 0.7, 21, 4), hex(0x1C2748), 1.1)
        s.at(w * 0.78, h * 0.36, h * 0.15) { Cat(eyes: .bored, look: -1).sitting($0) }
        return [face("ROBOT", w * 0.2, h * 0.47, k, w, h), face("CAT", w * 0.78, h * 0.36, h * 0.15, w, h)]
    }

    static func home(_ s: Sketch, _ w: CGFloat, _ h: CGFloat) -> [SceneInfo.Face] {
        let sea = h * 0.62
        let lx = w * 0.79
        let ly = h * 0.67
        let u = h * 0.047
        let lampX = lx
        let lampY = ly - 9.1 * u
        Stage.sky(s, w, h, horizon: sea, top: hex(0x1B2A6B), low: hex(0x7FA9D6), stars: 34, seed: 17)
        Stage.cloud(s, w * 0.12, h * 0.42, 2, hex(0x5479B8))
        Stage.cloud(s, w * 0.5, h * 0.5, 1.8, hex(0x6F97CC))
        Stage.sea(s, w, h, from: sea, seed: 11)
        s.fill(Sketch.poly([(lampX, lampY - 3), (-10, h * 0.3), (-10, h * 0.62), (lampX, lampY + 4)]), hex(0xFFE87E, 0.85))
        s.fill(Sketch.poly([(lampX, lampY - 2), (w + 10, h * 0.1), (w + 10, h * 0.27), (lampX, lampY + 3)]), hex(0xFFE87E, 0.85))
        for k in 0..<9 {
            let y = sea + 7 + CGFloat(k) * 8
            let q = CGFloat(k % 3) * 12
            s.brush([(w * 0.03 + q, y), (w * 0.14 + q, y - 2), (w * 0.3 - q, y)], 2, hex(0xFFE87E))
        }
        // The boat, heavy with fish.
        s.at(w * 0.23, h * 0.68, h * 0.05) { s in
            for (x, y, t) in [(-1.3, -0.35, -0.3), (-0.2, -0.55, 0.2), (0.9, -0.3, -0.1), (-0.8, -0.85, 0.5), (0.3, -1.0, -0.4)]
                as [(CGFloat, CGFloat, CGFloat)]
            { Stage.fish(s, x, y, 0.75, turn: t) }
            s.line(Sketch.curve([(2.0, 0), (2.0, -4.2)]), 1.3)
            s.shape(Sketch.poly([(2.0, -4.1), (2.0, -3.1), (3.1, -3.6)]), hex(0xE23B30), 1)
            s.shape(Sketch.blob([(-3.1, -0.15), (0, 0.12), (3.3, -0.4), (2.6, 1.25), (0, 1.45), (-2.4, 1.2)]), hex(0xE23B30), 1.4)
            s.line(Sketch.curve([(-2.9, 0.35), (0, 0.6), (3.1, 0.15)]), 1.6, .white)
        }
        Stage.fish(s, w * 0.47, h * 0.7, h * 0.03, turn: -0.9, hex(0xF7B36A))
        s.brush([(w * 0.44, h * 0.755), (w * 0.455, h * 0.73), (w * 0.47, h * 0.75), (w * 0.49, h * 0.735)], 1.6, .white)
        Stage.rock(
            s,
            top: [
                (w * 0.42, h * 1.02), (w * 0.47, h * 0.92), (w * 0.52, h * 0.88), (w * 0.57, h * 0.84), (w * 0.64, h * 0.795),
                (w * 0.7, h * 0.76), (w * 0.74, h * 0.67), (w * 0.86, h * 0.66), (w * 0.93, h * 0.73), (w * 1.03, h * 0.76),
            ], bottom: h * 1.02, seed: 14)
        s.at(lx, ly, u) { Stage.lighthouse($0, lit: true) }
        for (a, b) in [(-0.5, 1.4), (-1.1, 1.25), (-2.0, 1.25), (-2.6, 1.4)] as [(CGFloat, CGFloat)] {
            s.brush(
                [(lampX + cos(a) * u * 1.5, lampY + sin(a) * u * 1.9), (lampX + cos(a) * u * (1.7 + b), lampY + sin(a) * u * (2.1 + b))],
                1.8, hex(0xFFE87E))
        }
        s.at(w * 0.555, h * 0.715, h * 0.036) { Robot(right: [(1.05, 1.5), (1.7, 1.2), (2.0, 0.45)], back: true).draw($0) }
        s.at(w * 0.665, h * 0.705, h * 0.027) { Cat(back: true, lit: hex(0xFFE27A)).sitting($0) }
        return []
    }

    /// The picture on the welcome window: a page like any other, drawn by the app itself.
    public static func splash(scale: CGFloat, height: CGFloat = 540) -> CGImage? {
        let size = PageSize(name: "Splash", width: 440, height: height)
        let k = height / 540
        var comic = Comic(size: size)
        comic.style.margin = 0
        comic.style.borderWidth = 0
        comic.style.balloonStroke = 1.8
        let store = AssetStore()
        let art = Sketch.picture(CGSize(width: size.width, height: size.height), scale: 3) { s, w, h in
            let x = w * 0.62
            let y = h * 0.55
            s.fill(Sketch.box(0, 0, w, h), hex(0x3D79B8))
            for k in 0..<26 {
                let a = CGFloat(k) / 26 * 2 * .pi
                let r = w + h
                let d: CGFloat = 0.05 + CGFloat(k % 3) * 0.014
                s.fill(
                    Sketch.poly([(x, y), (x + cos(a - d) * r, y + sin(a - d) * r), (x + cos(a + d) * r, y + sin(a + d) * r)]), hex(0x9CCBE0)
                )
            }
            s.glow(x, y, h * 0.42, hex(0xFFFFFF, 0.9))
            s.at(x + 12, h * 0.535, 56, turn: 0.04) {
                Robot(look: -0.5, left: [(-1.05, 1.5), (-1.95, 1.75), (-2.45, 1.05)], right: [(1.05, 1.5), (1.7, 1.0), (1.6, 0.1)]).draw($0)
            }
            s.at(w * 0.235, h * 0.695, 48, turn: -0.03) { Cat(eyes: .soft, look: 0.7).sitting($0) }
        }
        guard let id = store.add(art) else { return nil }
        comic.pages = [
            Page(
                root: .panel(Panel(picture: Picture(asset: id), border: .none)),
                elements: [
                    .balloon(Balloon(kind: .caption, text: "Suddenly,", center: CGPoint(x: 122, y: 78 * k), scale: 3.4)),
                    .balloon(
                        Balloon(
                            kind: .shout, text: "it’s a *comic!*", center: CGPoint(x: 322, y: 126 * k),
                            tails: [Tail(tip: CGPoint(x: 232, y: 232 * k), bend: -0.2)], scale: 2)),
                ])
        ]
        return Exporter(comic, store: store).bitmap(comic.pages[0], scale: scale)
    }

    /// A small landscape for showing looks when there is no picture to show them on.
    public static func swatch() -> CGImage {
        Sketch.picture(CGSize(width: 240, height: 180), scale: 2) { s, w, h in
            Stage.sky(s, w, h, horizon: h * 0.62, top: hex(0x2F6FC0), low: hex(0xBFE3F2), stars: 0)
            s.shape(Sketch.oval(w * 0.72, h * 0.34, 26), hex(0xFFD62E), 1.4)
            Stage.cloud(s, w * 0.3, h * 0.3, 1.5, .white)
            Stage.sea(s, w, h, from: h * 0.62, near: hex(0x1F5E9E), far: hex(0x58A9D8))
            Stage.rock(
                s, top: [(-6, h * 0.62), (w * 0.12, h * 0.56), (w * 0.3, h * 0.6), (w * 0.42, h * 0.76), (w * 0.56, h * 1.0)],
                bottom: h * 1.02, light: hex(0x7ECB62), dark: hex(0x2F7D4A))
            s.at(w * 0.2, h * 0.6, h * 0.045) { Stage.lighthouse($0, lit: true) }
        }
    }
}
