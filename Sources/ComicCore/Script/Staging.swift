import CoreGraphics
import Foundation

/// Puts the cast on the page the way a director would: who is in each panel, how close we are, where they stand and what is behind them.
/// Everybody is cut out of their own photo, or played by a drawn actor, and stands in front of a drawn place. No AI, nothing leaves the Mac.
public struct Staging {
    public enum Shot: String, CaseIterable, Codable, Sendable { case close, medium, full, wide }

    public struct Setting: Codable, Equatable, Hashable, Sendable {
        public var place: Place, night: Bool
        public init(_ place: Place, night: Bool = false) {
            self.place = place
            self.night = night
        }
    }

    /// What somebody wants to have a say in. The rest is worked out from the script.
    public struct Direction: Sendable {
        public var who: [String]?, shot: Shot?, setting: Setting?, backdrop: Backdrop?
        /// The time of day, wherever the script has them.
        public var night: Bool?
        /// How much of the panel to leave free above everybody, for something other than balloons.
        public var air: Double?
        /// Leaves whatever is behind them already.
        public var keeps: Bool
        public init(
            who: [String]? = nil, shot: Shot? = nil, setting: Setting? = nil, night: Bool? = nil, backdrop: Backdrop? = nil,
            air: Double? = nil, keeps: Bool = false
        ) {
            self.who = who
            self.shot = shot
            self.setting = setting
            self.night = night
            self.backdrop = backdrop
            self.air = air
            self.keeps = keeps
        }
    }

    let store: AssetStore
    /// Where the story is at the moment. It stays there until the script goes somewhere else.
    public var now: Setting
    /// How it should feel, in one of `Writer.tones`. It colors what is behind people when we are close to them.
    let tone: String
    private var before: (shot: Shot, who: [String], assets: Set<String>)?
    private var turns: [String: Int] = [:]
    /// How far below its panel a photo ends that ends before the person in it does. Where the panel runs off the paper, more of it may be printed.
    private var under: CGFloat = 4
    private static func under(_ p: Panel) -> CGFloat { p.bleeds ? 14 : 4 }

    public init(_ store: AssetStore, usual: Setting = Setting(.home), tone: String = "") {
        self.store = store
        self.tone = tone
        now = usual
        if Self.eerie.contains(tone) { now.night = true }
    }
    /// Stories that are better in the dark, unless the script says what time it is.
    private static let eerie: Set<String> = ["Spooky", "Mysterious"]

    // MARK: A page

    /// Stages the panels of a page that the script describes, or just some of them, and places the words again to suit.
    public mutating func stage(_ comic: inout Comic, page i: Int, panels only: Set<UUID>? = nil, _ direction: Direction = Direction()) {
        let script = Script(parsing: comic.script)
        guard comic.pages.indices.contains(i) else { return }
        let layout = comic.layout(comic.pages[i])
        var written = comic.written(i, in: script)?.panels ?? []
        for k in written.indices { written[k].lines = comic.inside(written[k]) }
        // A cover doesn't change how the pages after it come out.
        let story = comic.story
        let at = comic.storyPage(i) ?? 0
        for (k, p) in layout.panels.enumerated() {
            var words = written.indices.contains(k) ? written[k] : Script.Panel()
            if words.description.isEmpty { words.description = p.panel.note }
            move(comic.cast.reduce(words.description) { $0.without($1.name) })
            guard only?.contains(p.id) ?? written.indices.contains(k) else { continue }
            var dice = Dice(UInt64(at * 31 + k + 1))
            let last = i == story.last && k == layout.panels.count - 1
            stage(p, words, k == 0 && i == story.first, last, direction, &dice, &comic, i)
        }
        // With the people in, their words can go where they belong.
        let mine = zip(layout.panels, written).filter { only?.contains($0.0.id) ?? true }
        let spoken = comic.scripted(i)
        for (p, words) in mine {
            guard let now = comic.layout(comic.pages[i]).placed(p.id) else { continue }
            if let old = spoken[p.id] {
                comic.pages[i].elements.removeAll { old.elements.contains($0.id) }
            } else if comic.pages[i].elements.contains(where: { !$0.isSticker && layout.home(of: $0)?.id == p.id }) {
                continue
            }
            comic.pages[i].elements += AutoLetterer(comic, store: store).letter(now, words.lines, with: comic.pages[i].figures(in: p.id))
        }
    }

    /// The part of a cover that is kept for the title.
    static let titled = 0.34

    /// Where a story starts, as far as its script says.
    static func opening(of comic: Comic, usual: Setting) -> Setting {
        for p in Script(parsing: comic.script).pages.flatMap(\.panels) {
            let words = comic.cast.reduce(p.description) { $0.without($1.name) }
            if let there = Place.named(in: words) { return Setting(there.place, night: there.night || says(words, evening)) }
        }
        return usual
    }

    /// The story moves on: another place, or another time of day. The words come without names, since a Ms Park is no park.
    private mutating func move(_ words: String) {
        if let there = Place.named(in: words) {
            now = Setting(there.place, night: there.night || now.night && !Self.says(words, Self.morning))
        }
        if Self.says(words, Self.evening) { now.night = true } else if Self.says(words, Self.morning) { now.night = false }
    }

    private mutating func stage(
        _ p: PageLayout.PlacedPanel, _ words: Script.Panel, _ first: Bool, _ last: Bool, _ direction: Direction, _ dice: inout Dice,
        _ comic: inout Comic, _ i: Int
    ) {
        let r = PageRenderer.pictureRect(p)
        let most = r.width > r.height * 1.25 ? 4 : r.width > r.height * 0.8 ? 3 : 2
        let who = Array((direction.who ?? present(words, comic)).prefix(max(most, direction.who?.count ?? 0)))
        let shouting = words.lines.contains { $0.kind == .balloon(.shout) && who.contains($0.speaker) }
        let people = who.compactMap { name in comic.member(name).map { ($0, Self.mood(of: name, words)) } }
        var bodies = people.compactMap { body($0.0, $0.1, words) }
        // On the covers everybody leaves room for the words above them.
        let role = comic.pages[i].role
        var shot =
            direction.shot
            ?? (role == nil
                ? shot(words, bodies.count, shouting, first, last, &dice) : role == .cover && bodies.count == 1 ? .medium : .full)
        // Whoever was photographed from the waist up can't be seen from head to toe.
        if shot == .full || shot == .wide, bodies.contains(where: \.cut.cutBelow) { shot = .medium }

        under = Self.under(p.panel)
        // Whoever stands on the cover does so a little higher, above the name of whoever made it.
        let step = role == .cover && shot == .full ? 0.045 : 0
        let air = direction.air ?? (role == .cover ? Self.titled + step : role == .back ? 0.6 : nil)
        var figures = bodies.isEmpty ? [] : place(&bodies, shot, r, words, comic.style, p.id, air.map { CGFloat($0) }, &dice)
        for k in figures.indices {
            figures[k].center.y -= r.height * step
            // At the back, out of the corner where a shop's barcode goes, but not over the edge.
            if role == .back {
                figures[k].center.x -= r.width * 0.2
                let there = figures[k].pageRect(store.extent(figures[k].asset).box, of: store.size(figures[k].asset))
                figures[k].center.x += max(0, comic.size.width * 0.05 - there.minX)
            }
        }
        comic.pages[i].clearFigures(in: [p.id])
        // Under the lettering, over whatever was there.
        comic.pages[i].elements.insert(contentsOf: figures.map(Element.sticker), at: 0)

        before = (shot, who, Set(bodies.map(\.asset)))
        if direction.keeps, p.panel.picture != nil || p.panel.backdrop != .blank { return }

        let plain = [.noir, .manga].contains(comic.style.look)
        var here = direction.setting ?? now
        if let night = direction.night { here.night = night }
        // Close up, what somebody feels matters more than where they are.
        let bare =
            direction.setting == nil && (direction.backdrop != nil || !bodies.isEmpty && shot == .close && (shouting || dice.next() < 0.6))
        let backdrop =
            !bare
            ? Backdrop.blank
            : direction.backdrop
                ?? Self.backdrop(
                    shouting: shouting, night: here.night, tone: tone, plain: plain,
                    focus: figures.first.map { f in
                        let c = store.faces(of: f).first?.box.center ?? f.center
                        return CGPoint(x: (c.x - r.minX) / r.width, y: (c.y - r.minY) / r.height)
                    }, &dice)
        let picture = bare ? nil : scenery(here, r, shot, &dice)
        comic.pages[i].root.updatePanel(p.id) {
            $0.backdrop = backdrop
            $0.picture = picture
            $0.popsOut = false
            $0.look = picture == nil || !Self.keepsDrawings(comic.style.look) ? nil : .original
        }
    }

    /// Looks that go well with the colors drawn art already has. The others are laid over it, so it all looks printed alike.
    static func keepsDrawings(_ look: Look) -> Bool { [.original, .ink, .bold, .cartoon].contains(look) }

    // MARK: Who and how close

    private func present(_ words: Script.Panel, _ comic: Comic) -> [String] {
        let off = Set(words.lines.filter(\.offPanel).map(\.speaker))
        var names: [String] = []
        for l in words.lines where comic.member(l.speaker) != nil && !off.contains(l.speaker) && !names.contains(l.speaker) {
            names.append(l.speaker)
        }
        for n in comic.named(in: words.description) where !off.contains(n) && !names.contains(n) { names.append(n) }
        if Self.says(words.description, Self.everybody) {
            for m in comic.cast where !off.contains(m.name) && !names.contains(m.name) { names.append(m.name) }
        }
        // “They run for it”: the ones we just saw.
        if names.isEmpty, words.lines.allSatisfy({ $0.speaker.isEmpty }), Self.says(words.description, ["they", "both", "them"]) {
            names = before?.who ?? []
        }
        return names
    }

    private func shot(_ words: Script.Panel, _ n: Int, _ shouting: Bool, _ first: Bool, _ last: Bool, _ dice: inout Dice) -> Shot {
        // Whoever is wide awake can be right in front of us, and people face to face needn’t be.
        let d = words.description.replacingOccurrences(
            of: #"\bwide[ -](awake|eyed|open|smile|grin)|\bface to face"#, with: "$1", options: [.regularExpression, .caseInsensitive])
        if n == 0 || Self.says(d, Self.faraway) { return .wide }
        if n < 3, Self.says(d, Self.nearby) { return .close }
        if n > 2 || first || Self.says(d, Self.moving) { return .full }
        if n == 1, shouting || last { return .close }
        // Never twice the same in a row, or it looks like a passport photo machine.
        switch before?.shot {
        case .medium: return n == 1 && dice.next() < 0.6 ? .close : .full
        case .close, .full, .wide, nil: return .medium
        }
    }

    /// How somebody feels, from what they say and what is said about them.
    static func mood(of name: String, _ words: Script.Panel) -> Player.Mood {
        // Of several sentences, the ones about them.
        let about = words.description.split { ".;!?\n".contains($0) }.map(String.init).filter { $0.names(name) }.joined(separator: ". ")
        let mine = words.lines.filter { $0.speaker == name }
        let said = mine.map(\.text).joined(separator: " ")
        let all = about + " " + said
        if says(about, asleep) || says(said, ["zzz", "zz", "goodnight", "yawn"]) { return .sleepy }
        if says(about, unhappy) || says(said, ["sorry", "sniff", "sob"]) { return .sad }
        if says(about, startled) || said.contains("?!") || said.contains("!?") { return .surprised }
        if mine.contains(where: { $0.kind == .balloon(.shout) }) { return .shouting }
        if says(all, cheerful) { return .happy }
        if mine.contains(where: { $0.kind == .balloon(.thought) })
            || says(about, ["thinks", "thinking", "wonders", "wondering", "ponders", "puzzled", "studies"])
        {
            return .thinking
        }
        return said.hasSuffix("!") ? .happy : .calm
    }

    static func says(_ text: String, _ any: Set<String>) -> Bool {
        text.lowercased().split { !$0.isLetter }.contains { any.contains(String($0)) }
    }
    private static let nearby: Set<String> = ["close", "closeup", "face", "eyes", "eye", "nose", "smile", "grin", "frown", "whispers"]
    private static let faraway: Set<String> = ["wide", "far", "distance", "distant", "tiny", "whole", "outside", "aerial"]
    private static let moving: Set<String> = [
        "run", "runs", "running", "jump", "jumps", "jumping", "walk", "walks", "walking", "dance", "dances", "dancing", "stand", "stands",
        "standing", "fly", "flies", "flying", "chase", "chases", "enters", "arrives", "climbs", "leaps",
    ]
    static let everybody: Set<String> = ["everyone", "everybody", "family", "gang", "group", "crowd"]
    private static let asleep: Set<String> = [
        "asleep", "sleep", "sleeps", "sleeping", "sleepy", "snores", "snoring", "yawns", "yawning", "tired", "dozes", "nap",
    ]
    private static let unhappy: Set<String> = [
        "sad", "sadly", "cry", "cries", "crying", "tears", "sorry", "gloomy", "lonely", "disappointed", "worried", "miserable", "hurt",
    ]
    private static let startled: Set<String> = [
        "surprised", "startled", "shocked", "amazed", "astonished", "scared", "afraid", "terrified", "stares", "gasps", "stunned", "gapes",
        "frozen", "freezes",
    ]
    private static let cheerful: Set<String> = [
        "happy", "happily", "smiles", "smiling", "grins", "grinning", "laughs", "laughing", "cheers", "cheering", "proud", "proudly",
        "delighted", "excited", "hugs", "hugging", "hug", "haha", "yay", "hooray", "hurray", "dances", "beaming", "winks", "love",
    ]
    private static let evening: Set<String> = ["night", "midnight", "evening", "moonlight", "dark", "bedtime"]
    private static let morning: Set<String> = ["morning", "day", "noon", "sunrise", "dawn", "sunny", "afternoon", "breakfast"]

    // MARK: Where they stand

    /// Somebody, measured. `box` and `face` are fractions of their picture.
    private struct Body {
        var name: String, asset: String, drawn: Bool, build: CastMember.Build, cut: AssetStore.Extent, face: CGRect?, gaze: CGFloat,
            size: CGSize, mood: Player.Mood, shouts: Bool
        /// How tall they come out on the page, from top to bottom.
        var tall: CGFloat = 0
        /// Where the top of them is.
        var top: CGFloat = 0
        var x: CGFloat = 0, flipped = false, turn: CGFloat = 0
        var box: CGRect { cut.box }
        var wide: CGFloat { tall / max(box.height * size.height, 1) * box.width * size.width }
        /// How tall their face comes out.
        func head(_ tall: CGFloat) -> CGFloat? { face.map { $0.height / max(box.height, 0.01) * tall } }
        /// The middle of the face, or of everything, across `box`.
        var middle: CGFloat {
            let m = ((face ?? box).midX - box.minX) / max(box.width, 0.01)
            return flipped ? 1 - m : m
        }
    }

    /// Somebody's picture to use this time: their photos in turn, or a drawing of whoever plays them.
    private mutating func body(_ m: CastMember, _ mood: Player.Mood, _ words: Script.Panel) -> Body? {
        let asset: String
        let photos = m.photos.filter { store.data($0) != nil }
        if !photos.isEmpty {
            asset = photos[turns[m.name, default: 0] % photos.count]
            turns[m.name, default: 0] += 1
        } else if let player = m.player, let drawn = store.drawing(of: player, mood) {
            asset = drawn
        } else {
            return nil
        }
        var cut = store.extent(asset)
        // Actors are always there from head to toe.
        if photos.isEmpty {
            cut.cutLeft = false
            cut.cutRight = false
            cut.cutBelow = false
        }
        // Just a head, like a sticker of somebody, looks in from the border. In mid-air it would be a balloon.
        if !photos.isEmpty, let f = store.scene(asset).faces.max(by: { $0.box.area < $1.box.area })?.box, f.height > cut.box.height * 0.52 {
            cut.cutBelow = true
        }
        let scene = store.scene(asset)
        let face = scene.faces.max { $0.box.area < $1.box.area }
        let build = photos.isEmpty ? m.player!.build : m.build
        let gaze = face.map { ($0.mouth.x - $0.box.midX) / max($0.box.width, 0.01) } ?? 0
        return Body(
            name: m.name, asset: asset, drawn: photos.isEmpty, build: build, cut: cut, face: face?.box, gaze: gaze, size: store.size(asset),
            mood: mood,
            shouts: words.lines.contains { $0.speaker == m.name && $0.kind == .balloon(.shout) })
    }

    /// Everybody in their place. If somebody's face ends up behind somebody else, they all step back until it can be seen.
    private func place(
        _ bodies: inout [Body], _ shot: Shot, _ r: CGRect, _ words: Script.Panel, _ style: ComicStyle, _ panel: UUID, _ air: CGFloat?,
        _ dice: inout Dice
    ) -> [Sticker] {
        let start = bodies
        let luck = dice
        var best: (hidden: CGFloat, figures: [Sticker])?
        for step in 0..<7 {
            bodies = start
            dice = luck
            let tried = layered(place(&bodies, shot, r, words, style, panel, air, &dice, back: CGFloat(step)))
            if tried.hidden < (best?.hidden ?? .infinity) - 0.03 { best = tried }
            if best!.hidden < 0.1 { break }
        }
        return best?.figures ?? []
    }

    /// Who is in front of whom, so that the most can be seen of everybody's face. Small ones go in front when it makes no difference.
    private func layered(_ figures: [Sticker]) -> (hidden: CGFloat, figures: [Sticker]) {
        guard figures.count > 1 else { return (0, figures) }
        let faces = figures.map { store.faces(of: $0).first?.box ?? .zero }
        // How much of j's face goes when i stands in front.
        let hides = figures.map { s in
            faces.map { f -> CGFloat in
                f.isEmpty
                    ? 0
                    : CGFloat(
                        (0..<49).filter {
                            store.covers(
                                s,
                                CGPoint(
                                    x: f.minX + f.width * (CGFloat($0 % 7) + 0.5) / 7, y: f.minY + f.height * (CGFloat($0 / 7) + 0.5) / 7))
                        }.count) / 49
            }
        }
        func orders(_ left: [Int]) -> [[Int]] {
            left.isEmpty ? [[]] : left.flatMap { i in orders(left.filter { $0 != i }).map { [i] + $0 } }
        }
        func cost(_ o: [Int]) -> (worst: CGFloat, swaps: CGFloat) {
            var worst: CGFloat = 0
            var swaps: CGFloat = 0
            for a in o.indices {
                var gone: CGFloat = 0
                for b in o.indices where b > a {
                    gone += hides[o[b]][o[a]]
                    if o[b] < o[a] { swaps += 1 }
                }
                worst = max(worst, gone)
            }
            return (worst, swaps)
        }
        let order =
            figures.count > 5
            ? Array(figures.indices)
            : orders(Array(figures.indices)).min {
                let a = cost($0)
                let b = cost($1)
                return a.worst + a.swaps * 0.02 < b.worst + b.swaps * 0.02
            }!
        return (cost(order).worst, order.map { figures[$0] })
    }

    /// `back`: how many steps back everybody has taken already.
    private func place(
        _ bodies: inout [Body], _ shot: Shot, _ r: CGRect, _ words: Script.Panel, _ style: ComicStyle, _ panel: UUID, _ headroom: CGFloat?,
        _ dice: inout Dice, back: CGFloat
    ) -> [Sticker] {
        let W = r.width
        let H = r.height
        let n = bodies.count
        let ltr: CGFloat = style.rightToLeft ? -1 : 1
        // What the words need, spread over the width of the panel. Beside one person in a wide panel there is room anyway.
        let balloons = words.lines.compactMap { l -> CGSize? in
            if case .balloon(let k) = l.kind { BalloonText(Balloon(kind: k, text: l.text, center: .zero), style: style).body } else { nil }
        }
        let need = max(balloons.reduce(0) { $0 + $1.width * $1.height * 1.5 } / max(W, 1), (balloons.map(\.height).max() ?? 0) * 1.12)
        let beside = n == 1 && W > H * 1.15 && shot != .full
        let air = headroom.map { $0 * H } ?? min(max(need * (beside ? 0.3 : 1), H * 0.05), H * (shot == .close ? 0.33 : 0.42))

        // How big: by the face where there is one, so everybody is as close to us as the next.
        let crowd: CGFloat = n < 3 ? 1 : n == 3 ? 0.86 : 0.74
        let face: CGFloat = H * crowd * (shot == .close ? (n == 1 ? 0.40 : 0.32) : shot == .medium ? 0.25 : shot == .full ? 0.155 : 0.095)
        for k in bodies.indices {
            let b = bodies[k]
            let size: CGFloat = b.build == .grown ? 1 : b.build == .child ? 0.8 : 0.5
            let whole: CGFloat = H * size * (shot == .close ? 1.3 : shot == .medium ? 1.0 : shot == .full ? 0.78 : 0.5)
            var tall = b.head(1).map { face * (b.build == .child ? 0.94 : 1) / max($0, 0.02) } ?? whole
            if b.build == .pet { tall = min(whole, tall) }
            // Room for the balloons, and the feet on the floor.
            if shot == .full || shot == .wide { tall = min(tall, (H * 0.94 - air) * (b.build == .grown ? 1 : 0.95)) }
            bodies[k].tall = tall * pow(0.93, back)
        }
        // Too many to fit side by side: everybody a bit smaller.
        func spread() -> CGFloat { bodies.reduce(0) { $0 + $1.wide } }
        if n > 1 {
            let most = W * (shot == .full || shot == .wide ? 1.02 : 1.3)
            if spread() > most {
                let k = max(0.6, most / spread())
                for i in bodies.indices { bodies[i].tall *= k }
            }
        }

        // How high: heads side by side, children a head lower, animals lower still.
        for k in bodies.indices {
            var b = bodies[k]
            let head = b.head(b.tall) ?? b.tall * 0.3
            if shot == .full || shot == .wide, !b.cut.cutBelow {
                b.top = H * 0.94 - b.tall
            } else {
                b.top = air + (n > 1 ? head * (b.build == .grown ? 0 : b.build == .child ? 0.55 : 1.1) : 0)
                let short = H + under - b.top - b.tall
                if short > 0 {
                    if b.cut.cutBelow {
                        // The photo ends before they do, so it has to end under the border.
                        let k = min(max(1, 1.3 - back * 0.15), (H + under - b.top) / max(b.tall, 1))
                        b.tall *= k
                        b.top = H + under - b.tall
                    } else {
                        b.top = max(b.top, H * 0.95 - b.tall)
                    }
                }
            }
            bodies[k] = b
        }

        // Where: whoever speaks first comes first. A side the photo cuts off goes against the border.
        var order = Array(bodies.indices)
        if n > 1 {
            if let k = order.firstIndex(where: {
                bodies[$0].cut.cutLeft != bodies[$0].cut.cutRight && !(order.first == $0 || order.last == $0)
            }) {
                order.insert(order.remove(at: k), at: order.count)
            }
            if ltr < 0 { order.reverse() }
        }
        let total = spread()
        let free = W - total
        var x: CGFloat = 0
        for (slot, k) in order.enumerated() {
            var b = bodies[k]
            if n == 1 {
                let side: CGFloat =
                    beside ? (dice.next() < 0.7 ? 0.67 : 0.33) : 0.5 + CGFloat(dice.signed()) * (shot == .full ? 0.12 : 0.05)
                b.x = W * (ltr > 0 ? side : 1 - side)
            } else if free > 0 {
                x += free / CGFloat(n + 1)
                b.x = x + b.wide / 2
                x += b.wide
            } else {
                // They overlap a little, from border to border.
                let first = bodies[order[0]].wide * 0.46
                let last = W - bodies[order[n - 1]].wide * 0.46
                b.x = first + (last - first) * CGFloat(slot) / CGFloat(n - 1)
            }
            // Everybody looks into the panel, at the others or at the words.
            let left = b.x < W / 2
            let way: CGFloat = abs(b.x - W / 2) < W * 0.08 ? 0 : left ? 1 : -1
            if b.cut.cutLeft != b.cut.cutRight {
                b.flipped = left == b.cut.cutRight
            } else if abs(b.gaze) > 0.04 {
                b.flipped = b.gaze * way < 0
            } else {
                b.flipped = before?.assets.contains(b.asset) == true && dice.next() < 0.5
            }
            if n == 1 || shot == .close { b.x += (0.5 - b.middle) * b.wide * (n == 1 ? 1 : 0.4) }
            if b.cut.cutLeft != b.cut.cutRight { b.x = left ? min(b.x, b.wide / 2 - 2) : max(b.x, W - b.wide / 2 + 2) }
            b.turn =
                b.shouts && shot != .wide ? 0.05 * (left ? -1 : 1) : shot == .full || shot == .wide ? 0 : CGFloat(dice.signed()) * 0.015
            // Leaning lifts a corner; nobody may see where the photo ends.
            if b.cut.cutBelow { b.top += abs(b.turn) * b.wide / 2 }
            bodies[k] = b
        }

        // The tall ones at the back.
        return bodies.sorted {
            ($0.build == .pet ? 2 : $0.build == .child ? 1 : 0, $0.top) < ($1.build == .pet ? 2 : $1.build == .child ? 1 : 0, $1.top)
        }.map { b in
            let k = b.tall / max(b.box.height * b.size.height, 1)
            let w = b.size.width * k
            let h = b.size.height * k
            let mid = b.flipped ? 1 - b.box.midX : b.box.midX
            let middle = CGPoint(x: r.minX + b.x + (0.5 - mid) * w, y: r.minY + b.top - b.box.minY * h + h / 2)
            return Sticker(
                asset: b.asset, center: middle, width: w, rotation: b.turn, flipped: b.flipped,
                look: b.drawn && Self.keepsDrawings(style.look) ? .original : nil, within: panel, who: b.name)
        }
    }

    /// One more person in a panel, let go of at `at`: as big as the others there, down to the border if their photo ends early.
    public mutating func enter(_ m: CastMember, _ p: PageLayout.PlacedPanel, with others: [Sticker], at: CGPoint, _ style: ComicStyle)
        -> Sticker?
    {
        guard var b = body(m, .calm, Script.Panel()) else { return nil }
        let r = PageRenderer.pictureRect(p)
        let heads = others.compactMap { s in store.knownScene(s.asset)?.faces.isEmpty == false ? store.faces(of: s).first?.box.height : nil
        }
        let head = heads.isEmpty ? r.height * 0.25 : heads.reduce(0, +) / CGFloat(heads.count)
        b.tall = b.build == .pet ? r.height * 0.5 : b.head(1).map { head / max($0, 0.02) } ?? r.height * (b.build == .child ? 0.7 : 0.9)
        b.tall = min(b.tall, r.height * 1.6)
        let k = b.tall / max(b.box.height * b.size.height, 1)
        let w = b.size.width * k
        let h = b.size.height * k
        if abs(b.gaze) > 0.04 { b.flipped = b.gaze * (at.x < r.midX ? 1 : -1) < 0 }
        var top = min(max(at.y - (b.head(b.tall) ?? b.tall * 0.3), r.minY + r.height * 0.04), r.maxY - b.tall * 0.3)
        if b.cut.cutBelow, top + b.tall < r.maxY + Self.under(p.panel) { top = r.maxY + Self.under(p.panel) - b.tall }
        let mid = b.flipped ? 1 - b.box.midX : b.box.midX
        return Sticker(
            asset: b.asset, center: CGPoint(x: at.x + (0.5 - mid) * w, y: top - b.box.minY * h + h / 2), width: w, flipped: b.flipped,
            look: b.drawn && Self.keepsDrawings(style.look) ? .original : nil, within: p.id, who: m.name)
    }

    // MARK: What is behind them

    /// A drawn place, framed for the shot. The same kitchen comes back every time the story does.
    private mutating func scenery(_ s: Setting, _ r: CGRect, _ shot: Shot, _ dice: inout Dice) -> Picture? {
        let shape = r.width / max(r.height, 1)
        let sheet =
            shape > 1.8 ? CGSize(width: 440, height: 190) : shape > 0.95 ? CGSize(width: 330, height: 244) : CGSize(width: 230, height: 316)
        guard
            let asset = store.drawing(
                "\(s.place.rawValue) \(s.night) \(sheet.width)", { s.place.picture(sheet, night: s.night, scale: 4.4) })
        else { return nil }
        let zoom = shot == .wide ? 1 : shot == .full ? 1.04 : shot == .medium ? 1.35 : 1.8
        return Picture(
            asset: asset, center: CGPoint(x: 0.5 + dice.signed() * 0.35 * (1 - 1 / zoom), y: shot == .wide || shot == .full ? 0.5 : 0.45),
            zoom: zoom, flipped: false)
    }

    private static func backdrop(shouting: Bool, night: Bool, tone: String, plain: Bool, focus: CGPoint?, _ dice: inout Dice) -> Backdrop {
        let at = focus ?? CGPoint(x: 0.5, y: 0.5)
        if plain {
            return shouting
                ? Backdrop(kind: .burst, front: Ink(hex: 0x1B1A22), back: .white, focus: at)
                : Backdrop(kind: .dots, front: Ink(hex: 0xB9B9C2), back: Ink(hex: 0xF4F4F6), focus: at)
        }
        if shouting {
            return Backdrop(
                kind: .burst, front: dice.next() < 0.5 ? Ink(hex: 0xF0482F) : Ink(hex: 0xFF8A1F), back: Ink(hex: 0xFFD62E), focus: at)
        }
        let pairs: [(UInt32, UInt32)]
        let kinds: [Backdrop.Kind]
        switch tone {
        case "Spooky":
            pairs = [(0x4E8C57, 0x17261F), (0x6A44A3, 0x1E1433)]
            kinds = [.fade, .dots]
        case "Mysterious":
            pairs = [(0x5C55A8, 0x262350), (0x2F7391, 0x15344C)]
            kinds = [.fade]
        case "Dramatic":
            pairs = night ? [(0x2C3E8F, 0x101B45), (0x8C2438, 0x35101F)] : [(0xE5562F, 0x8F2318), (0xF2A51E, 0xB9551B)]
            kinds = [.speed, .fade]
        case "Tender":
            pairs =
                night ? [(0x6B62B8, 0x3B3577), (0x4C6FB5, 0x2B3F78)] : [(0xF8C3A9, 0xFDEADF), (0xE3C5EF, 0xF6EBFA), (0xF6D59B, 0xFCF1DC)]
            kinds = [.fade]
        case "For small children":
            pairs =
                night
                ? [(0x5B6FC9, 0x35458F), (0x7A62BD, 0x463A85)]
                : [(0xFFDE80, 0xFFF4CF), (0x9FDDF0, 0xDDF4FA), (0xBFE59F, 0xEBF8DD), (0xFBBAD3, 0xFEE7F0)]
            kinds = [.dots]
        default:
            pairs =
                night
                ? [(0x3E53B5, 0x25306E), (0x5A4AA8, 0x33296B)]
                : [(0xFFC93C, 0xFFE589), (0x6FCBF0, 0xC9ECFA), (0xF7A3B7, 0xFDDCE3), (0x93D6A4, 0xDCF3E0)]
            kinds = [.dots, .dots, .fade]
        }
        let c = pairs[min(pairs.count - 1, Int(dice.next() * Double(pairs.count)))]
        let kind = kinds[min(kinds.count - 1, Int(dice.next() * Double(kinds.count)))]
        return Backdrop(kind: kind, front: Ink(hex: c.0), back: Ink(hex: c.1), focus: at)
    }
}

extension AssetStore {
    /// A drawn actor, who comes with a face the balloons know how to find.
    public func drawing(of player: Player, _ mood: Player.Mood) -> String? {
        guard let id = drawing("\(player.rawValue) \(mood.rawValue)", { player.picture(mood) }) else { return nil }
        if !knownFaces(id) { setScene(player.scene(mood, mask(id)), for: id) }
        return id
    }
}

extension Player {
    public var build: CastMember.Build {
        switch self {
        case .boy, .girl, .baby: .child
        case .dog, .cat: .pet
        case .man, .woman, .grandpa, .grandma, .hero, .robot: .grown
        }
    }

    private static let parts: [(player: Player, words: Set<String>)] = [
        (.dog, ["dog", "puppy", "cao", "cachorro", "perro", "chien", "hund"]),
        (.cat, ["cat", "kitten", "kitty", "gato", "gata", "chat", "katze", "pet"]),
        (.baby, ["baby", "toddler", "bebe"]), (.hero, ["hero", "superhero", "heroine", "heroi", "heroe"]),
        (.robot, ["robot", "machine", "robo"]),
        (.grandma, ["grandma", "grandmother", "granny", "nana", "avo", "abuela"]),
        (.grandpa, ["grandpa", "grandfather", "grandad", "granddad", "avo", "abuelo"]),
        (.girl, ["girl", "daughter", "niece", "sister", "filha", "menina", "hija", "nina", "fille"]),
        (.boy, ["boy", "son", "nephew", "brother", "kid", "child", "student", "pupil", "filho", "menino", "hijo", "nino", "fils"]),
        (.woman, ["woman", "mom", "mum", "mother", "wife", "aunt", "lady", "teacher", "mae", "madre", "mere"]),
        (.man, ["man", "dad", "father", "husband", "uncle", "friend", "pai", "padre", "pere"]),
    ]
    /// These could still be anybody: the hero of a book is hardly ever one with a cape.
    private static let vague: Set<String> = [
        "pet", "hero", "heroine", "heroi", "heroe", "kid", "child", "student", "pupil", "teacher", "friend",
    ]

    /// Whoever some words about somebody could mean, the likeliest first. What they are comes before what they look like: a girl can walk a
    /// dog, and wear her grandfather’s coat. Where that says little, it is whoever comes up first in the description.
    internal static func named(in role: String, looking look: String = "") -> [Player] {
        /// “Grandfather’s” is nobody, but something of his.
        func words(_ s: String) -> [String] {
            s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).split { !$0.isLetter && !"'’".contains($0) }.map {
                $0.trimmingCharacters(in: CharacterSet(charactersIn: "'’"))
            }
        }
        func played(_ some: [String]) -> [Player] { parts.filter { !$0.words.isDisjoint(with: some) }.map(\.player) }
        let (who, like) = (words(role), words(look))
        guard played(who.filter { !vague.contains($0) }).isEmpty else { return played(who) }
        let first = like.lazy.filter { !vague.contains($0) }.map { played([$0]) }.first { !$0.isEmpty }
        return first ?? played(who + like)
    }

    /// Who could play somebody, going by who they are. Whoever is `taken` already only gets the part when nobody else fits.
    public static func suited(to role: String, looking look: String = "", but taken: [Player] = []) -> Player {
        let fits = named(in: role, looking: look)
        if let free = fits.first(where: { !taken.contains($0) }) { return free }
        let build = fits.first?.build ?? CastMember.build(role) ?? CastMember.build(look) ?? .grown
        let others: [Player] =
            build == .pet
            ? [.dog, .cat]
            : build == .child
                ? [.girl, .boy, .baby]
                : fits.first == .woman
                    ? [.grandma, .man, .grandpa, .robot]
                    : fits.first == .man ? [.grandpa, .woman, .grandma, .robot] : [.man, .woman, .grandpa, .grandma, .robot]
        return others.first { !taken.contains($0) } ?? fits.first ?? others[0]
    }

    /// What there is to know about a drawing of them.
    internal func scene(_ mood: Mood, _ mask: CGImage?) -> SceneInfo {
        let f = face(mood)
        var s = SceneInfo(faces: [.init(box: f.box, mouth: f.mouth, name: rawValue)], subject: CGRect(x: 0, y: 0, width: 1, height: 1))
        s.addSubject(mask)
        return s
    }
}

extension Comic {
    /// The pages its script asks for, laid out and lettered from scratch: with the cast in the panels, or with notes of what goes there.
    public func laidOut(staged: Bool, usual: Staging.Setting = Staging.Setting(.home), tone: String = "", store: AssetStore) -> Comic {
        var c = self
        c.pages = []
        c.follow(Script(parsing: script), store: store)
        if staged { c.stage(usual: usual, tone: tone, store: store) }
        return c
    }

    /// Puts the cast into every panel the script describes, on all pages.
    public mutating func stage(usual: Staging.Setting, tone: String = "", store: AssetStore) {
        fillParts()
        var staging = Staging(store, usual: usual, tone: tone)
        let script = Script(parsing: script)
        for i in pages.indices where written(i, in: script) != nil { staging.stage(&self, page: i) }
    }

    /// Puts the cast into some of the panels, on whatever pages they are. What `direction` leaves open comes from the script,
    /// and where that says nothing about a panel, everybody is in it.
    public mutating func stage(
        _ panels: Set<UUID>, _ direction: Staging.Direction = .init(), usual: Staging.Setting = .init(.home), tone: String = "",
        store: AssetStore
    ) {
        fillParts()
        var staging = Staging(store, usual: usual, tone: tone)
        var everybody = direction
        let script = Script(parsing: script)
        everybody.who = cast.map(\.name)
        // Every page goes by, so the story is where it should be when a panel comes up.
        for i in pages.indices {
            let written = written(i, in: script)?.panels.count ?? 0
            let silent =
                direction.who != nil
                ? []
                : Set(
                    layout(pages[i]).panels.enumerated().filter {
                        $0.offset >= written && $0.element.panel.note.isEmpty && panels.contains($0.element.id)
                    }.map(\.element.id))
            staging.stage(&self, page: i, panels: panels.subtracting(silent), direction)
            if !silent.isEmpty { staging.stage(&self, page: i, panels: silent, everybody) }
        }
    }

    /// Whose picture stands for whom: their own photo, or the actor who plays them.
    public var faces: [String: String] {
        var c = self
        c.fillParts()
        return Dictionary(c.cast.map { ($0.name, $0.photos.first ?? $0.player?.rawValue ?? "") }) { a, _ in a }
    }

    /// Some of the cast look different now, so they do wherever they stand. Who is with them and what is behind them stays.
    public mutating func redress(_ names: Set<String>, store: AssetStore) {
        fillParts()
        var staging = Staging(store)
        for i in pages.indices {
            for p in layout(pages[i]).panels {
                let there = pages[i].figures(in: p.id)
                let who = pages[i].who(in: p.id)
                guard !names.isDisjoint(with: who) else { continue }
                if Set(who).count == there.count, who.allSatisfy({ member($0) != nil }) {
                    staging.stage(&self, page: i, panels: [p.id], .init(who: who, keeps: true))
                    continue
                }
                // Somebody is in it twice, or stands for nobody: the others stay just where they are.
                for old in there {
                    guard let m = old.who.flatMap(member), names.contains(m.name),
                        let k = pages[i].elements.firstIndex(where: { $0.id == old.id }),
                        var new = staging.enter(m, p, with: there.filter { $0.id != old.id }, at: old.center, style)
                    else { continue }
                    new.id = old.id
                    pages[i].elements[k] = .sticker(new)
                }
            }
        }
    }
}
