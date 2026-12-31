// Pages, cuts and pictures: ported from the app’s Geometry/PanelTree.swift, Model/Panel.swift and Layout/Layouts.swift.
import { type Box, bounds, centroid, clip, contains, dist, type P, type Poly, rect } from './shapes'

export type Look = 'original' | 'ink' | 'newsprint' | 'pop' | 'noir' | 'manga'
/** What is in a picture. Positions run from 0 to 1. */
export type Scene = { faces: { box: Box; mouth: P }[]; subject: Box | null; attention: number[] }
export type Asset = {
  id: string
  image: HTMLImageElement | ImageBitmap
  w: number
  h: number
  scene: Scene
  name: string
}
export type Picture = { asset: Asset; center: P; zoom: number }
/** One straight cut, like a knife through paper. `start` and `end` are shares of the panel it goes through. */
export type Cut = { across: boolean; start: number; end: number }
export type Panel = { id: number; picture: Picture | null }
/** `open` runs from 0 to 1 while the two halves move apart. */
export type Tree = { panel: Panel } | { cut: Cut; a: Tree; b: Tree; open: number }
export type Placed = { panel: Panel; polygon: Poly; bounds: Box }
export type Style = { size: number; gutter: number; margin: number; border: number; stroke: number }

let ids = 0
export const blank = (): Panel => ({ id: ++ids, picture: null })

const ends = (c: Cut, r: Box): [P, P] =>
  c.across
    ? [
        { x: r.x, y: r.y + r.h * c.start },
        { x: r.x + r.w, y: r.y + r.h * c.end },
      ]
    : [
        { x: r.x + r.w * c.start, y: r.y },
        { x: r.x + r.w * c.end, y: r.y + r.h },
      ]

/** The cut that a line drawn between two points makes in `r`. */
export const through = (a: P, b: P, r: Box): Cut | null => {
  const dx = b.x - a.x,
    dy = b.y - a.y
  if (r.w < 1 || r.h < 1 || Math.hypot(dx, dy) < 1) return null
  if (Math.abs(dx) * r.h >= Math.abs(dy) * r.w) {
    const y = (x: number) => a.y + ((x - a.x) / dx) * dy
    return { across: true, start: (y(r.x) - r.y) / r.h, end: (y(r.x + r.w) - r.y) / r.h }
  }
  const x = (y: number) => a.x + ((y - a.y) / dy) * dx
  return { across: false, start: (x(r.y) - r.x) / r.w, end: (x(r.y + r.h) - r.x) / r.w }
}

const split = (c: Cut, polygon: Poly, gutter: number): [Poly, Poly] => {
  const [a, b] = ends(c, bounds(polygon)),
    l = Math.max(dist(a, b), 0.001),
    h = gutter / 2
  let n = { x: -(b.y - a.y) / l, y: (b.x - a.x) / l }
  if (c.across ? n.y < 0 : n.x < 0) n = { x: -n.x, y: -n.y }
  return [
    clip(polygon, { x: a.x - n.x * h, y: a.y - n.y * h }, n.x, n.y),
    clip(polygon, { x: a.x + n.x * h, y: a.y + n.y * h }, -n.x, -n.y),
  ]
}

/** Where every panel lands, in reading order. */
export const layout = (tree: Tree, frame: Box, gutter: number): Placed[] => {
  const out: Placed[] = []
  const walk = (t: Tree, polygon: Poly) => {
    if ('panel' in t) {
      if (polygon.length > 2) out.push({ panel: t.panel, polygon, bounds: bounds(polygon) })
      return
    }
    const [a, b] = split(t.cut, polygon, gutter * t.open)
    walk(t.a, a)
    walk(t.b, b)
  }
  walk(tree, rect(frame))
  return out
}

/** Cuts a panel in two. Its picture stays in the first half. */
export const cutPanel = (
  tree: Tree,
  id: number,
  cut: Cut,
): { tree: Tree; at: { cut: Cut; a: Tree; b: Tree; open: number } | null } => {
  let at: { cut: Cut; a: Tree; b: Tree; open: number } | null = null
  const walk = (t: Tree): Tree => {
    if ('panel' in t) {
      if (t.panel.id !== id) return t
      at = { cut, a: t, b: { panel: blank() }, open: 0 }
      return at
    }
    t.a = walk(t.a)
    t.b = walk(t.b)
    return t
  }
  const next = walk(tree)
  return { tree: next, at }
}

/** The panel a stroke runs through the most, wherever it begins and ends. */
export const crossed = (panels: Placed[], a: P, b: P): Placed | null => {
  let best: Placed | null = null,
    most = 0
  for (const p of panels) {
    let n = 0
    for (let i = 0; i <= 60; i++)
      if (contains(p.polygon, { x: a.x + ((b.x - a.x) * i) / 60, y: a.y + ((b.y - a.y) * i) / 60 })) n++
    if (n > most) {
      most = n
      best = p
    }
  }
  return best
}

/** Where a whole picture lands on the page when it fills a panel. */
export const placement = (p: Picture, r: Box): Box => {
  const { w: pw, h: ph } = p.asset,
    k = Math.max(r.w / pw, r.h / ph) * Math.max(p.zoom, 1),
    w = pw * k,
    h = ph * k
  return {
    x: Math.min(r.x, Math.max(r.x + r.w - w, r.x + r.w / 2 - p.center.x * w)),
    y: Math.min(r.y, Math.max(r.y + r.h - h, r.y + r.h / 2 - p.center.y * h)),
    w,
    h,
  }
}

export const union = (a: Box, b: Box): Box => {
  const x = Math.min(a.x, b.x),
    y = Math.min(a.y, b.y)
  return { x, y, w: Math.max(a.x + a.w, b.x + b.w) - x, h: Math.max(a.y + a.h, b.y + b.h) - y }
}
export const middle = (b: Box): P => ({ x: b.x + b.w / 2, y: b.y + b.h / 2 })

/** Crops a picture around its faces or subject, moving in when that is small. */
export const framed = (asset: Asset, r: Box): Picture => {
  const { faces, subject } = asset.scene,
    heads = faces.length ? faces.slice(1).reduce((b, f) => union(b, f.box), faces[0].box) : null
  const picture: Picture = {
    asset,
    zoom: 1,
    center: heads ? middle(heads) : subject ? middle(subject) : { x: 0.5, y: 0.45 },
  }
  const s = heads ? { x: heads.x - 0.08, y: heads.y - 0.1, w: heads.w + 0.16, h: heads.h + 0.2 } : subject
  if (s) {
    const placed = placement(picture, r),
      share = Math.max((s.w * placed.w) / r.w, (s.h * placed.h) / r.h)
    if (share < 0.42) picture.zoom = Math.min(1.45, 0.42 / Math.max(share, 0.1))
    if (heads) picture.center.y += (r.h * 0.08) / Math.max(placed.h * picture.zoom, 1)
  }
  return picture
}

/** The room inside a border. */
export const inset = (p: Poly, d: number): Poly => {
  const c = centroid(p)
  return p.reduce((out, a, i) => {
    const b = p[(i + 1) % p.length],
      l = dist(a, b)
    if (l < 0.001) return out
    let n = { x: (b.y - a.y) / l, y: -(b.x - a.x) / l }
    if ((a.x - c.x) * n.x + (a.y - c.y) * n.y < 0) n = { x: -n.x, y: -n.y }
    return clip(out, { x: a.x - n.x * d, y: a.y - n.y * d }, n.x, n.y)
  }, p)
}
