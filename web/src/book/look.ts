import type { Binding, Book, CoverArt, Finish, Layout, Look, Point } from '../lib/types'

export const INKS = [
  '#ffd62e',
  '#f7892b',
  '#ee3524',
  '#e5247f',
  '#5b3fa0',
  '#1c2b5e',
  '#17a9e1',
  '#3daf4a',
  '#f3ebdc',
  '#ffffff',
  '#14121a',
]
export const BINDINGS: { id: Binding; name: string; words: string }[] = [
  { id: 'floppy', name: 'Floppy', words: 'Stapled, like a monthly' },
  { id: 'paperback', name: 'Paperback', words: 'A spine with your title on it' },
  { id: 'hardcover', name: 'Hardcover', words: 'Cloth back, boards that overhang' },
  { id: 'zine', name: 'Zine', words: 'Copied, folded, a bit crooked' },
  { id: 'spiral', name: 'Spiral', words: 'A sketchbook with rings' },
]
export const FINISHES: { id: Finish; name: string }[] = [
  { id: 'matte', name: 'Matte' },
  { id: 'gloss', name: 'Gloss' },
  { id: 'worn', name: 'Well read' },
]
export const LAYOUTS: { id: Layout; name: string }[] = [
  { id: 'page', name: 'First page' },
  { id: 'poster', name: 'Poster' },
  { id: 'masthead', name: 'Masthead' },
  { id: 'window', name: 'Window' },
  { id: 'round', name: 'Spotlight' },
  { id: 'cutout', name: 'Ransom note' },
]

export const seed = (s: string) => {
  let h = 2166136261
  for (const c of s) h = Math.imul(h ^ c.charCodeAt(0), 16777619)
  return h >>> 0
}
export const dice = (n: number) => () => {
  n = (n + 0x6d2b79f5) | 0
  let t = Math.imul(n ^ (n >>> 15), 1 | n)
  t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t
  return ((t ^ (t >>> 14)) >>> 0) / 4294967296
}
export const hex = (v: unknown, usual: string) => (typeof v === 'string' && /^#[0-9a-f]{6}$/i.test(v) ? v : usual)
export const light = (c: string) => {
  const n = parseInt(c.slice(1), 16)
  return (0.2126 * ((n >> 16) & 255) + 0.7152 * ((n >> 8) & 255) + 0.0722 * (n & 255)) / 255
}
/** Ink or white, whichever can be read on it. */
export const over = (c: string) => (light(c) > 0.42 ? '#14121a' : '#ffffff')
/** The outline of letters in a color: ink, unless the letters are nearly ink themselves. */
export const rimOf = (c: string) => (light(c) < 0.2 ? '#ffffff' : '#14121a')

const area = (p: Point[] | null) =>
  p
    ? Math.abs(
        p.reduce((a, [x, y], i) => {
          const [u, v] = p[(i + 1) % p.length]
          return a + x * v - u * y
        }, 0) / 2,
      )
    : 1

export type Dressed = {
  binding: Binding
  finish: Finish
  spine: string
  layout: Layout
  zoom: number
  x: number
  y: number
  title: string
  author: string
  corner: string
  font: string
  color: string
  ink: string
  accent: string
  burst: string
  burstAt: number
  aspect: number
}

/** Every book looks like something before anybody touches it. */
export function dress(
  b: Pick<Book, 'id' | 'title' | 'look' | 'cover'> & { pages: number | unknown[] },
  author = '',
): Dressed {
  const c = b.look.cover ?? {},
    n = seed(b.id),
    count = typeof b.pages === 'number' ? b.pages : b.pages.length
  // A page that is one big picture already is a cover.
  const whole = area(b.cover.points) > 0.72,
    layout = c.layout ?? (whole ? 'page' : (['poster', 'masthead', 'window'] as const)[n % 3])
  const color = hex(c.color, ['#ee3524', '#1c2b5e', '#17a9e1', '#ffd62e', '#5b3fa0', '#e5247f'][(n >>> 4) % 6])
  return {
    binding: b.look.binding ?? (count > 47 ? 'paperback' : 'floppy'),
    finish: b.look.finish ?? 'gloss',
    spine: hex(b.look.spine, layout === 'page' ? '#14121a' : color),
    layout,
    zoom: Math.min(4, Math.max(1, c.zoom ?? 1)),
    x: c.x ?? 0,
    y: c.y ?? 0,
    title: c.title ?? b.title,
    author: c.author ?? author,
    corner: c.corner ?? 'No. 1',
    font: c.font ?? 'boom',
    color,
    ink: hex(c.ink, light(color) > 0.6 && layout !== 'masthead' ? '#ee3524' : '#ffd62e'),
    accent: hex(c.accent, color === '#17a9e1' ? '#ffd62e' : '#17a9e1'),
    burst: c.burst ?? '',
    burstAt: c.burstAt ?? 1,
    aspect: Math.min(1.7, Math.max(0.6, b.cover.w / b.cover.h)),
  }
}

export type Crop = [number, number, number, number]

/** The largest piece of a panel with the shape of a cover that has none of its border in it. Slanted panels make this interesting. */
function fit(art: CoverArt, aspect: number) {
  const p = (
      art.points ?? [
        [0, 0],
        [1, 0],
        [1, 1],
        [0, 1],
      ]
    ).map(([x, y]) => [x * art.w, y * art.h] as Point),
    rim = art.points ? Math.min(art.w, art.h) * 0.009 : 0
  const xs = p.map((q) => q[0]),
    ys = p.map((q) => q[1]),
    x0 = Math.min(...xs),
    x1 = Math.max(...xs),
    y0 = Math.min(...ys),
    y1 = Math.max(...ys)
  const turn =
    p.reduce((a, [x, y], i) => {
      const [u, v] = p[(i + 1) % p.length]
      return a + x * v - u * y
    }, 0) > 0
      ? 1
      : -1
  const inside = (x: number, y: number) =>
    p.every(([a, b], i) => {
      const [c, d] = p[(i + 1) % p.length],
        l = Math.hypot(c - a, d - b)
      return l < 1e-6 || (turn * ((c - a) * (y - b) - (d - b) * (x - a))) / l >= rim
    })
  const holds = (x: number, y: number, h: number) => {
    const a = (h * aspect) / 2,
      b = h / 2
    return inside(x - a, y - b) && inside(x + a, y - b) && inside(x + a, y + b) && inside(x - a, y + b)
  }
  let best = { x: (x0 + x1) / 2, y: (y0 + y1) / 2, h: 0 }
  const try_ = (x: number, y: number) => {
    let lo = best.h,
      hi = Math.min(y1 - y0, (x1 - x0) / aspect)
    if (!holds(x, y, lo + 1e-3)) return
    for (let i = 0; i < 14; i++) {
      const m = (lo + hi) / 2
      if (holds(x, y, m)) lo = m
      else hi = m
    }
    if (lo > best.h) best = { x, y, h: lo }
  }
  for (let i = 1; i < 16; i++) for (let j = 1; j < 16; j++) try_(x0 + ((x1 - x0) * i) / 16, y0 + ((y1 - y0) * j) / 16)
  try_((x0 + x1) / 2, (y0 + y1) / 2)
  return { best, holds, x0, x1, y0, y1 }
}

/** The part of a panel that shows on a cover. `dx` and `dy` move it from where it fits best, -1 and 1 being the panel's edges. */
export function crop(art: CoverArt, aspect: number, zoom = 1, dx = 0, dy = 0): Crop {
  const { best, holds, x0, x1, y0, y1 } = fit(art, aspect),
    h = best.h / zoom,
    to = [best.x + dx * (dx > 0 ? x1 - best.x : best.x - x0), best.y + dy * (dy > 0 ? y1 - best.y : best.y - y0)]
  let { x, y } = best
  // As far that way as the panel goes. Each way on its own, so a piece as tall as its panel still goes sideways.
  const slide = (u: number, v: number) => {
    let lo = 0,
      hi = 1
    if (holds(u, v, h)) lo = 1
    else
      for (let i = 0; i < 14; i++) {
        const m = (lo + hi) / 2
        if (holds(x + (u - x) * m, y + (v - y) * m, h)) lo = m
        else hi = m
      }
    x += (u - x) * lo
    y += (v - y) * lo
  }
  // Twice, because in a slanted panel going one way can make room for the other.
  for (let i = 0; i < 2; i++) {
    slide(to[0], y)
    slide(x, to[1])
  }
  return [x - (h * aspect) / 2, y - h / 2, h * aspect, h]
}

/** The other way round: the `dx` and `dy` that bring the middle of the crop to a point. */
export function aim(art: CoverArt, aspect: number, x: number, y: number): Point {
  const { best, x0, x1, y0, y1 } = fit(art, aspect),
    part = (d: number, back: number, on: number) => Math.max(-1, Math.min(1, d / (d > 0 ? on : back)))
  return [part(x - best.x, best.x - x0, x1 - best.x), part(y - best.y, best.y - y0, y1 - best.y)]
}

export const picks = (look: Look, cover: Partial<NonNullable<Look['cover']>>): Look => ({
  ...look,
  cover: { ...look.cover, ...cover },
})
