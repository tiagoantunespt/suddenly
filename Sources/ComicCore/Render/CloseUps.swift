import CoreGraphics
import Foundation

/// One stop when a comic is read panel by panel.
public struct CloseUp: Sendable {
    public var panel: PageLayout.PlacedPanel
    /// What to show: the panel, and any balloons that hang over its border.
    public var rect: CGRect
    public var words: String
}

extension Comic {
    public func closeUps(of page: Page) -> [CloseUp] {
        let layout = layout(page)
        return layout.panels.map { p in
            let mine = page.elements.filter { layout.panel(near: $0.center)?.id == p.id }
            let r = mine.reduce(p.bounds) { r, e in
                switch e {
                case .balloon(let b): r.union(BalloonArt(b, style: style).bounds)
                case .effect(let x): r.union(EffectArt(x).bounds.offsetBy(dx: x.center.x, dy: x.center.y))
                case .sticker: r
                }
            }
            let words = mine.compactMap {
                if case .balloon(let b) = $0 { return b.text.replacingOccurrences(of: "*", with: "") }
                return nil
            }
            return CloseUp(panel: p, rect: r.insetBy(dx: -6, dy: -6).intersection(bounds), words: words.joined(separator: " "))
        }
    }
}
