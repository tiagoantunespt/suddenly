// The word that rides on the light: the app’s display letters, bent into a wedge that starts at the lamp.

import type { P } from './shapes'
import font from './title.json'

type Glyph = [number, string]
const glyphs = font.glyphs as unknown as Record<string, Glyph>,
  pairs = font.pairs as Record<string, number>

/** An outline as straight pieces short enough to bend. */
const pieces = (d: string, step = 26): P[][] => {
  const out: P[][] = [],
    num = d.matchAll(/([MLQCZ])([^MLQCZ]*)/g)
  let at: P = { x: 0, y: 0 },
    line: P[] = []
  for (const [, op, rest] of num) {
    const v = rest.trim().split(/\s+/).map(Number)
    if (op === 'M') {
      if (line.length) out.push(line)
      at = { x: v[0], y: v[1] }
      line = [at]
      continue
    }
    if (op === 'Z') {
      if (line.length) out.push(line)
      line = []
      continue
    }
    const to = { x: v[v.length - 2], y: v[v.length - 1] },
      from = at,
      n = Math.max(1, Math.ceil(Math.hypot(to.x - from.x, to.y - from.y) / step))
    for (let i = 1; i <= n; i++) {
      const t = i / n,
        u = 1 - t
      if (op === 'L') line.push({ x: from.x * u + to.x * t, y: from.y * u + to.y * t })
      else if (op === 'Q')
        line.push({
          x: u * u * from.x + 2 * u * t * v[0] + t * t * to.x,
          y: u * u * from.y + 2 * u * t * v[1] + t * t * to.y,
        })
      else
        line.push({
          x: u ** 3 * from.x + 3 * u * u * t * v[0] + 3 * u * t * t * v[2] + t ** 3 * to.x,
          y: u ** 3 * from.y + 3 * u * u * t * v[1] + 3 * u * t * t * v[3] + t ** 3 * to.y,
        })
    }
    at = to
  }
  if (line.length) out.push(line)
  return out
}

export type Wedge = {
  /** Where the lamp is, in pixels. */
  lamp: P
  /** How far the first letter’s left edge is from the lamp. */
  far: number
  /** How much the light climbs and falls for each pixel it travels to the left. */
  top: number
  bottom: number
  /** Share of the light’s height left empty above and below the letters. */
  air: number
  /** Letters wider (above 1) or narrower than they were drawn. */
  stretch: number
}

export type Letter = {
  face: string
  depth: string
  dots: string
  box: { x: number; y: number; w: number; h: number }
  size: number
}

const path = (rings: P[][]) =>
  rings.map((r) => `M${r.map((p) => `${p.x.toFixed(1)} ${p.y.toFixed(1)}`).join('L')}Z`).join('')

/** The word as drawn letters. Everything scales toward the lamp, so a letter can fly out of it along the light. */
export const lit = (word: string, w: Wedge): { letters: Letter[]; near: number } => {
  // Set in a line first, in the font’s own units.
  let x = 0
  const set = [...word].map((c, i) => {
    const g = glyphs[c]
    if (i) x += pairs[word[i - 1] + c] ?? 0
    const s = { rings: pieces(g[1]).map((r) => r.map((p) => ({ x: p.x + x, y: p.y }))) }
    x += g[0]
    return s
  })
  const all = set.flatMap((s) => s.rings.flat()),
    x0 = Math.min(...all.map((p) => p.x)),
    x1 = Math.max(...all.map((p) => p.x)),
    y0 = Math.min(...all.map((p) => p.y)),
    y1 = Math.max(...all.map((p) => p.y))
  const opening = w.bottom - w.top,
    tall = opening * (1 - w.air * 2),
    run = ((x1 - x0) / (y1 - y0)) * tall * w.stretch
  const bend = (p: P): P => {
    // Equal steps along the word are equal ratios of distance: every letter keeps its own proportions.
    const d = w.far * Math.exp(-((p.x - x0) / (x1 - x0)) * run),
      v = (p.y - y0) / (y1 - y0)
    return { x: w.lamp.x - d, y: w.lamp.y + d * (w.top + opening * (w.air + v * (1 - w.air * 2))) }
  }
  const toward = (p: P, k: number): P => ({ x: w.lamp.x + (p.x - w.lamp.x) * k, y: w.lamp.y + (p.y - w.lamp.y) * k })
  const letters = set.map((s) => {
    const rings = s.rings.map((r) => r.map(bend)),
      flat = rings.flat()
    const bx = Math.min(...flat.map((p) => p.x)),
      by = Math.min(...flat.map((p) => p.y)),
      ex = Math.max(...flat.map((p) => p.x)),
      ey = Math.max(...flat.map((p) => p.y))
    // Its side: every edge swept back toward the lamp.
    let depth = ''
    for (const r of rings)
      for (let i = 0; i < r.length; i++) {
        const a = r[i],
          b = r[(i + 1) % r.length],
          c = toward(b, 0.945),
          e = toward(a, 0.945)
        const turn = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
        depth += path([turn >= 0 ? [a, b, c, e] : [e, c, b, a]])
      }
    // Printed dots that fade out toward the foot of the letter, in proportion to it.
    const size = ey - by,
      pitch = size * 0.052
    let dots = ''
    for (let row = 0, y = by; y < ey; y += pitch * 0.86, row++) {
      const r = pitch * 0.5 * Math.max(0, 1 - (y - by) / (size * 0.62))
      if (r < pitch * 0.07) break
      for (let q = bx + (row % 2 ? pitch / 2 : 0); q < ex; q += pitch)
        dots += `M${(q - r).toFixed(1)} ${y.toFixed(1)}a${r.toFixed(1)} ${r.toFixed(1)} 0 1 0 ${(r * 2).toFixed(1)} 0a${r.toFixed(1)} ${r.toFixed(1)} 0 1 0 ${(-r * 2).toFixed(1)} 0`
    }
    return { face: path(rings), depth, dots, box: { x: bx, y: by, w: ex - bx, h: ey - by }, size }
  })
  return { letters, near: w.far * Math.exp(-run) }
}
