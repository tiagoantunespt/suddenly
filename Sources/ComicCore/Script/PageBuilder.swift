import CoreGraphics
import Foundation

/// Makes pages to fit a script.
public enum PageBuilder {
    /// A layout with one panel for each panel in the script. Busy panels get more room.
    public static func page(for script: Script.Page, comic: Comic) -> Page {
        let n = max(1, script.panels.count)
        let wide = comic.size.width > comic.size.height * 1.25
        let weights = script.panels.map { p -> Double in
            let words = p.lines.reduce(0) { $0 + $1.text.split(separator: " ").count }
            return 1 + min(0.8, Double(words) / 45)
        }
        // Rows of one to three, chosen so each row holds a similar amount.
        let b = LayoutTemplate.Builder(size: comic.frame.size, gutter: comic.style.gutter)
        let blank: (LayoutTemplate.Builder) -> PanelNode = { _ in .panel(Panel(backdrop: .blank)) }
        let rows: [Int] =
            wide
            ? (n <= 4 ? [n] : [n / 2, n - n / 2])
            : [1: [1], 2: [1, 1], 3: [1, 2], 4: [1, 2, 1], 5: [2, 1, 2], 6: [2, 2, 2], 7: [2, 3, 2], 8: [2, 3, 3], 9: [3, 3, 3]][n]
                ?? Array(repeating: 3, count: n / 3) + (n % 3 == 0 ? [] : [n % 3])
        var at = 0
        let groups = rows.map { r -> [Double] in
            defer { at += r }
            return Array(weights.dropFirst(at).prefix(r)) + Array(repeating: 1, count: max(0, r - max(0, weights.count - at)))
        }
        let heights = groups.map { g in g.count == 1 ? 1.05 : 1.0 }
        var page = Page(
            root: b.rows(heights, groups.map { g in { $0.columns(g.isEmpty ? [1] : g, Array(repeating: blank, count: max(1, g.count))) } }))
        for (p, s) in zip(comic.layout(page).panels, script.panels) { page.root.updatePanel(p.id) { $0.note = s.description } }
        return page
    }
}
