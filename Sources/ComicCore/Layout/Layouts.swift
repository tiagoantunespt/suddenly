import CoreGraphics
import Foundation

/// A starting arrangement of panels.
public struct LayoutTemplate: Identifiable, Sendable {
    public var name: String
    public var count: Int
    var build: @Sendable (Builder) -> PanelNode
    public var id: String { name }

    public func make(size: CGSize, gutter: CGFloat) -> PanelNode { build(Builder(size: size, gutter: gutter)) }

    /// Splits space so panels come out exactly even once the gutters are taken away.
    public struct Builder: Sendable {
        var size: CGSize, gutter: CGFloat

        func rows(_ weights: [Double], slant: [Double] = [], _ cells: [(Builder) -> PanelNode]) -> PanelNode {
            stack(.across, weights, slant, cells)
        }
        func columns(_ weights: [Double], slant: [Double] = [], _ cells: [(Builder) -> PanelNode]) -> PanelNode {
            stack(.down, weights, slant, cells)
        }

        private func stack(_ axis: Cut.Axis, _ weights: [Double], _ slant: [Double], _ cells: [(Builder) -> PanelNode]) -> PanelNode {
            guard weights.count > 1 else { return cells[0](self) }
            let length = axis == .across ? size.height : size.width
            let first = CGFloat(weights[0] / weights.reduce(0, +)) * (length - gutter * CGFloat(weights.count - 1))
            var a = self
            var b = self
            if axis == .across {
                a.size.height = first
                b.size.height = length - first - gutter
            } else {
                a.size.width = first
                b.size.width = length - first - gutter
            }
            let at = Double((first + gutter / 2) / max(length, 1))
            let lean = slant.first ?? 0
            return .cut(
                Cut(axis, at - lean, at + lean), cells[0](a),
                b.stack(axis, Array(weights.dropFirst()), Array(slant.dropFirst()), Array(cells.dropFirst())))
        }
    }

    private static let one: @Sendable (Builder) -> PanelNode = { _ in .panel(Panel()) }
    private static func across(_ n: Int, _ slant: Double = 0) -> @Sendable (Builder) -> PanelNode {
        { $0.columns(Array(repeating: 1, count: n), slant: Array(repeating: slant, count: n - 1), Array(repeating: one, count: n)) }
    }
    private static func down(_ n: Int) -> @Sendable (Builder) -> PanelNode {
        { $0.rows(Array(repeating: 1, count: n), Array(repeating: one, count: n)) }
    }

    public static let all: [LayoutTemplate] = [
        .init(name: "Splash", count: 1, build: one),
        .init(name: "Two tiers", count: 2) { $0.rows([1, 1], [one, one]) },
        .init(name: "Slash", count: 2) { $0.rows([1, 1], slant: [0.12], [one, one]) },
        .init(name: "Three tiers", count: 3) { $0.rows([1, 1, 1], [one, one, one]) },
        .init(name: "Big opening", count: 3) { $0.rows([1.6, 1], [one, across(2)]) },
        .init(name: "Lightning", count: 3) { $0.rows([1, 1, 1], slant: [0.06, -0.10], [one, one, one]) },
        .init(name: "Four square", count: 4) { $0.rows([1, 1], [across(2), across(2)]) },
        .init(name: "Conversation", count: 4) { $0.rows([1.25, 1, 1.25], [one, across(2), one]) },
        .init(name: "Off balance", count: 4) {
            $0.rows(
                [1.2, 1], slant: [0.045],
                [{ $0.columns([1.5, 1], slant: [0.07], [one, one]) }, { $0.columns([1, 1.5], slant: [0.07], [one, one]) }])
        },
        .init(name: "Classic", count: 5) { $0.rows([1, 1.15, 1], [across(2), one, across(2)]) },
        .init(name: "Tall left", count: 4) { $0.columns([1.1, 1], [one, down(3)]) },
        .init(name: "Chase", count: 5) { $0.rows([1, 1.1, 1], slant: [0.05, -0.05], [across(2, 0.06), one, across(2, -0.06)]) },
        .init(name: "Six panel", count: 6) { $0.rows([1, 1, 1], [across(2), across(2), across(2)]) },
        .init(name: "Banner and five", count: 6) { $0.rows([1.3, 1, 1], [one, across(3), across(2)]) },
        .init(name: "Seven beats", count: 7) { $0.rows([1.1, 1, 1], [across(2), across(3), across(2)]) },
        .init(name: "Eight panel", count: 8) { $0.rows([1, 1, 1, 1], [across(2), across(2), across(2), across(2)]) },
        .init(name: "Nine panel", count: 9) { $0.rows([1, 1, 1], [across(3), across(3), across(3)]) },
    ]

    private static let wide: [LayoutTemplate] = [
        .init(name: "Single", count: 1, build: one),
        .init(name: "Two up", count: 2, build: across(2)),
        .init(name: "Two up, slashed", count: 2, build: across(2, 0.06)),
        .init(name: "Gag strip", count: 3, build: across(3)),
        .init(name: "Wide finish", count: 3) { $0.columns([1, 1, 1.6], [one, one, one]) },
        .init(name: "Slashed strip", count: 3, build: across(3, 0.04)),
        .init(name: "Daily strip", count: 4, build: across(4)),
        .init(name: "Quick cuts", count: 4) { $0.columns([1, 0.7, 0.7, 1.4], [one, one, one, one]) },
        .init(name: "Stacked middle", count: 4) { $0.columns([1.2, 1, 1.2], [one, down(2), one]) },
        .init(name: "Four square", count: 4) { $0.rows([1, 1], [across(2), across(2)]) },
        .init(name: "Six panel", count: 6) { $0.rows([1, 1], [across(3), across(3)]) },
    ]

    /// Layouts that make sense for the shape of the page.
    public static func suited(to size: PageSize) -> [LayoutTemplate] { size.width > size.height * 1.25 ? wide : all }
}

/// Lays photos out so that each one is cropped as little as possible.
public enum SmartLayout {
    /// How photos are shared between pages: a comfortable four or five to a page.
    public static func pageSizes(for count: Int, wide: Bool = false) -> [Int] {
        guard count > 0 else { return [] }
        let most = wide ? 4 : 6
        let pages = max(1, Int((Double(count) / (wide ? 3 : 4.5)).rounded(.up)))
        let base = count / pages
        let extra = count % pages
        let sizes = (0..<pages).map { base + ($0 < extra ? 1 : 0) }
        return sizes.allSatisfy { $0 <= most } ? sizes : stride(from: 0, to: count, by: most).map { min(most, count - $0) }
    }

    public static func arrange(_ aspects: [CGFloat], size: CGSize, gutter: CGFloat, dynamic: Bool = false) -> PanelNode {
        let n = aspects.count
        guard n > 1 else { return .panel(Panel()) }
        let safe = aspects.map { max(0.35, min(3, $0)) }
        var best: (cost: CGFloat, rows: [[Int]], heights: [CGFloat])?
        for mask in 0..<(1 << min(n - 1, 12)) {
            var rows = [[0]]
            for i in 1..<n { if mask & (1 << (i - 1)) != 0 { rows.append([i]) } else { rows[rows.count - 1].append(i) } }
            guard rows.allSatisfy({ $0.count <= 4 }) else { continue }
            let natural = rows.map { r in (size.width - gutter * CGFloat(r.count - 1)) / r.reduce(0) { $0 + safe[$1] } }
            let room = size.height - gutter * CGFloat(rows.count - 1)
            let stretch = room / natural.reduce(0, +)
            var cost = abs(log(stretch)) * 2.2
            let mean = natural.reduce(0, +) / CGFloat(rows.count)
            for h in natural { cost += pow(log(h / mean), 2) * 0.5 }
            cost += rows.map { r -> CGFloat in r.count > 3 ? 0.5 : 0 }.reduce(0, +)
            // A page where every row is the same reads flat.
            if rows.count > 2, Set(rows.map(\.count)).count == 1 { cost += 0.12 }
            if best == nil || cost < best!.cost { best = (cost, rows, natural.map { $0 * stretch }) }
        }
        let rows = best!.rows
        let heights = best!.heights
        let b = LayoutTemplate.Builder(size: size, gutter: gutter)
        let lean = dynamic ? 0.04 : 0
        return b.rows(
            heights.map(Double.init), slant: rows.indices.dropLast().map { $0 % 2 == 0 ? lean : -lean },
            rows.enumerated().map { r, row in
                { inner in
                    inner.columns(
                        row.map { Double(safe[$0]) }, slant: row.indices.dropLast().map { ($0 + r) % 2 == 0 ? lean * 1.4 : -lean * 1.4 },
                        row.map { _ in { _ in .panel(Panel()) } })
                }
            })
    }

    /// Finished pages from a pile of photos, in the order given. A storybook has a page for each, with room for what it tells.
    public static func pages(from assets: [String], comic: Comic, store: AssetStore, dynamic: Bool = false) -> [Page] {
        if comic.style.storybook != nil {
            return assets.map { asset in
                var page = comic.blankPage
                if let p = comic.layout(page).panels.first {
                    page.root.updatePanel(p.id) { $0.picture = framed(asset, in: p, store: store) }
                }
                return page
            }
        }
        var rest = assets[...]
        return pageSizes(for: assets.count, wide: comic.size.width > comic.size.height * 1.25).map { n in
            let group = Array(rest.prefix(n))
            rest = rest.dropFirst(n)
            var page = Page(
                root: arrange(
                    group.map {
                        let s = store.size($0)
                        return s.width / max(s.height, 1)
                    }, size: comic.frame.size, gutter: comic.style.gutter, dynamic: dynamic))
            for (p, asset) in zip(comic.layout(page).panels, group) {
                page.root.updatePanel(p.id) { $0.picture = framed(asset, in: p, store: store) }
            }
            return page
        }
    }

    /// Crops a picture around its faces or subject, moving in when the subject is small.
    public static func framed(_ asset: String, in p: PageLayout.PlacedPanel, store: AssetStore) -> Picture {
        let scene = store.scene(asset)
        let size = store.size(asset)
        let rect = PageRenderer.pictureRect(p)
        var picture = Picture(asset: asset, center: scene.focus)
        if let s = scene.faces.isEmpty
            ? scene.subject : scene.faces.dropFirst().reduce(scene.faces[0].box, { $0.union($1.box) }).insetBy(dx: -0.08, dy: -0.1)
        {
            let placed = picture.placement(of: size, in: rect)
            let share = max(s.width * placed.width / rect.width, s.height * placed.height / rect.height)
            if share < 0.42 { picture.zoom = Double(min(1.45, 0.42 / max(share, 0.1))) }
            // Faces sit on the upper third.
            if !scene.faces.isEmpty { picture.center.y += (rect.height * 0.08) / max(placed.height * CGFloat(picture.zoom), 1) }
        }
        return picture
    }
}
