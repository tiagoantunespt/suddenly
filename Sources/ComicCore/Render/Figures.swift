import CoreGraphics
import Foundation

// People who stand in a panel: where they are, where their mouths are, and how they come along when panels move.

extension Sticker {
    /// Where the whole picture lands on the page, before it is turned.
    public func placed(_ picture: CGSize) -> CGRect {
        CGRect(center: center, size: CGSize(width: width, height: width * picture.height / max(picture.width, 1)))
    }

    /// Page position of a point given in picture coordinates (0...1, from the top left).
    public func pagePoint(_ u: CGPoint, of picture: CGSize) -> CGPoint {
        let r = placed(picture)
        return CGPoint(x: r.minX + (flipped ? 1 - u.x : u.x) * r.width, y: r.minY + u.y * r.height).rotated(around: center, by: rotation)
    }

    /// Where a point of the page is in the picture.
    public func picturePoint(_ p: CGPoint, of picture: CGSize) -> CGPoint {
        let r = placed(picture)
        let q = p.rotated(around: center, by: -rotation)
        let x = (q.x - r.minX) / max(r.width, 0.001)
        return CGPoint(x: flipped ? 1 - x : x, y: (q.y - r.minY) / max(r.height, 0.001))
    }

    /// The box around a part of the picture, on the page.
    public func pageRect(_ r: CGRect, of picture: CGSize) -> CGRect {
        Polygon(
            [r.origin, CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)].map {
                pagePoint($0, of: picture)
            }
        ).bounds
    }
}

extension CGPoint {
    /// The same place in another rectangle.
    func carried(from a: CGRect, to b: CGRect) -> CGPoint {
        CGPoint(x: b.minX + (x - a.minX) / max(a.width, 1) * b.width, y: b.minY + (y - a.minY) / max(a.height, 1) * b.height)
    }
}

extension Sticker {
    /// Somebody in a panel that has changed shape. They grow with its height, so their feet stay where they were.
    func carried(from a: CGRect, to b: CGRect) -> Sticker {
        var s = self
        s.center = center.carried(from: a, to: b)
        s.width = min(max(width * b.height / max(a.height, 1), 4), 6000)
        return s
    }
}

extension AssetStore {
    /// The faces of somebody standing in a panel. Where nobody can find a face, on a toy or a drawing, the top of it has to do.
    public func faces(of s: Sticker, known only: Bool = false) -> [SceneInfo.Face] {
        guard let scene = only ? knownScene(s.asset) : scene(s.asset) else { return [] }
        var faces = scene.faces
        if s.who != nil {
            if let main = faces.max(by: { $0.box.area < $1.box.area }) {
                faces = [main]
            } else {
                let b = extent(s.asset).box
                let h = min(b.height * 0.4, b.width * size(s.asset).width / max(size(s.asset).height, 1))
                faces = [
                    .init(
                        box: CGRect(x: b.minX + b.width * 0.15, y: b.minY, width: b.width * 0.7, height: h),
                        mouth: CGPoint(x: b.midX, y: b.minY + h * 0.7))
                ]
            }
        }
        let size = size(s.asset)
        return faces.map { .init(box: s.pageRect($0.box, of: size), mouth: s.pagePoint($0.mouth, of: size), name: s.who ?? $0.name) }
    }
}

extension PageLayout {
    /// The panel something belongs to: the one somebody stands in, or the one under it. None, for the words below them.
    public func home(of e: Element) -> PlacedPanel? {
        if case .sticker(let s) = e, let p = s.within.flatMap(placed) { return p }
        if let words, words.contains(e.center) { return nil }
        return panel(near: e.center)
    }
}

extension Page {
    /// Whether there is nothing to see in a panel yet: no picture, and nobody standing in it.
    public func isEmpty(_ p: Panel) -> Bool { p.picture == nil && figures(in: p.id).isEmpty }
    public var isEmpty: Bool { root.panels.allSatisfy(isEmpty) }

    /// Puts somebody somewhere else. The tails of what they say stay on their mouth.
    public mutating func move(_ new: Sticker, picture: CGSize) {
        guard let k = elements.firstIndex(where: { $0.id == new.id }), case .sticker(let old) = elements[k] else { return }
        elements[k] = .sticker(new)
        guard let who = old.who, old.within != nil, old.within == new.within else { return }
        let reach = max(old.width, old.placed(picture).height) * 0.75
        for i in elements.indices {
            guard case .balloon(var b) = elements[i], b.speaker == who else { continue }
            for t in b.tails.indices where b.tails[t].tip.distance(to: old.center) < reach {
                b.tails[t].tip = new.pagePoint(old.picturePoint(b.tails[t].tip, of: picture), of: picture)
            }
            elements[i] = .balloon(b)
        }
    }

    /// Everybody goes where their panel went, for when panels are swapped for others. Whoever has nowhere to go leaves.
    public mutating func rehouse(_ panels: [UUID: UUID]) {
        elements = elements.compactMap { e in
            guard case .sticker(var s) = e, let was = s.within else { return e }
            guard let now = panels[was] else { return nil }
            s.within = now
            return .sticker(s)
        }
    }

    /// The same page with new identities. A copy of a cover is a page like any other, since there is only one of each.
    public func copied() -> Page {
        var copy = self
        copy.id = UUID()
        copy.role = nil
        copy.root = root.copied()
        copy.rehouse(Dictionary(uniqueKeysWithValues: zip(root.panels.map(\.id), copy.root.panels.map(\.id))))
        // Joined balloons have to point at their copies.
        let ids = Dictionary(uniqueKeysWithValues: copy.elements.map { ($0.id, UUID()) })
        copy.elements = copy.elements.map { e in
            switch e {
            case .balloon(var b):
                b.id = ids[b.id]!
                b.joinedTo = b.joinedTo.flatMap { ids[$0] }
                return .balloon(b)
            case .effect(var x):
                x.id = ids[x.id]!
                return .effect(x)
            case .sticker(var s):
                s.id = ids[s.id]!
                return .sticker(s)
            }
        }
        return copy
    }
}
