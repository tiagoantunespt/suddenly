// Straight cuts, hand-drawn wobble and balloons: ported from the app’s Geometry/Polygon.swift and Render/BalloonShape.swift.
export type P = { x: number; y: number }
export type Box = { x: number; y: number; w: number; h: number }

/** Small repeatable random numbers, so a wobble stays the same however often it is drawn. */
export class Dice {
  #s: number
  constructor(seed: number) {
    this.#s = (seed * 2654435761 + 1831565813) >>> 0
  }
  next() {
    let t = (this.#s = (this.#s + 0x6d2b79f5) >>> 0)
    t = Math.imul(t ^ (t >>> 15), t | 1)
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61)
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296
  }
  signed() {
    return this.next() * 2 - 1
  }
  range(a: number, b: number) {
    return a + this.next() * (b - a)
  }
}

export const dist = (a: P, b: P) => Math.hypot(a.x - b.x, a.y - b.y)
export const lerp = (a: number, b: number, t: number) => a + (b - a) * t
export const mix = (a: P, b: P, t: number): P => ({ x: lerp(a.x, b.x, t), y: lerp(a.y, b.y, t) })
export const clamp = (v: number, lo = 0, hi = 1) => Math.min(hi, Math.max(lo, v))

// MARK: Panels. They start as a rectangle and are only ever cut by straight lines, so they stay convex.

export type Poly = P[]
export const rect = (b: Box): Poly => [
  { x: b.x, y: b.y },
  { x: b.x + b.w, y: b.y },
  { x: b.x + b.w, y: b.y + b.h },
  { x: b.x, y: b.y + b.h },
]

export const bounds = (p: Poly): Box => {
  const x = p.map((q) => q.x),
    y = p.map((q) => q.y),
    a = Math.min(...x),
    b = Math.min(...y)
  return { x: a, y: b, w: Math.max(...x) - a, h: Math.max(...y) - b }
}

export const area = (p: Poly) =>
  Math.abs(
    p.reduce((s, a, i) => {
      const b = p[(i + 1) % p.length]
      return s + a.x * b.y - b.x * a.y
    }, 0),
  ) / 2

export const centroid = (p: Poly): P => {
  let x = 0,
    y = 0,
    sum = 0
  p.forEach((a, i) => {
    const b = p[(i + 1) % p.length],
      c = a.x * b.y - b.x * a.y
    x += (a.x + b.x) * c
    y += (a.y + b.y) * c
    sum += c
  })
  return Math.abs(sum) < 1e-4 ? p[0] : { x: x / (3 * sum), y: y / (3 * sum) }
}

export const contains = (p: Poly, q: P) => {
  let sign = 0
  for (let i = 0; i < p.length; i++) {
    const a = p[i],
      b = p[(i + 1) % p.length],
      c = (b.x - a.x) * (q.y - a.y) - (b.y - a.y) * (q.x - a.x)
    if (c) {
      if (!sign) sign = c
      else if (c > 0 !== sign > 0) return false
    }
  }
  return p.length > 2
}

const toSegment = (p: P, a: P, b: P) => {
  const l = (b.x - a.x) ** 2 + (b.y - a.y) ** 2,
    t = l ? clamp(((p.x - a.x) * (b.x - a.x) + (p.y - a.y) * (b.y - a.y)) / l) : 0
  return dist(p, mix(a, b, t))
}
/** Distance from an inside point to the nearest edge; negative outside. */
export const clearance = (p: Poly, q: P) => {
  const d = Math.min(...p.map((a, i) => toSegment(q, a, p[(i + 1) % p.length])))
  return contains(p, q) ? d : -d
}

/** The part of a polygon on the side of a line that the normal points away from. */
export const clip = (p: Poly, at: P, nx: number, ny: number): Poly => {
  const side = (q: P) => (q.x - at.x) * nx + (q.y - at.y) * ny,
    out: Poly = []
  p.forEach((a, i) => {
    const b = p[(i + 1) % p.length],
      da = side(a),
      db = side(b)
    if (da <= 0) out.push(a)
    if ((da < 0 && db > 0) || (da > 0 && db < 0)) out.push(mix(a, b, da / (da - db)))
  })
  return out
}

export const trace = (p: Poly, digits = 1) =>
  p.length > 2 ? `M${p.map((q) => `${q.x.toFixed(digits)} ${q.y.toFixed(digits)}`).join('L')}Z` : ''

// MARK: Balloons

export type Kind = 'speech' | 'thought' | 'shout' | 'whisper' | 'radio' | 'caption'
/** 2 is an ellipse, higher is boxier. Hand-drawn balloons sit a little above 2. */
export const SQUARENESS = 2.3
const TAU = Math.PI * 2

export const edge = (t: number, a: number, b: number, c: P, square = SQUARENESS): P => {
  const k = 2 / square,
    ct = Math.cos(t),
    st = Math.sin(t)
  return { x: c.x + a * Math.abs(ct) ** k * Math.sign(ct), y: c.y + b * Math.abs(st) ** k * Math.sign(st) }
}

const n1 = (v: number) => v.toFixed(1)
/** A closed smooth curve through points. */
export const smooth = (p: P[]) => {
  const n = p.length
  let d = `M${n1(p[0].x)} ${n1(p[0].y)}`
  for (let i = 0; i < n; i++) {
    const a = p[(i + n - 1) % n],
      b = p[i],
      c = p[(i + 1) % n],
      e = p[(i + 2) % n]
    d += `C${n1(b.x + (c.x - a.x) / 6)} ${n1(b.y + (c.y - a.y) / 6)} ${n1(c.x - (e.x - b.x) / 6)} ${n1(c.y - (e.y - b.y) / 6)} ${n1(c.x)} ${n1(c.y)}`
  }
  return d + 'Z'
}
const oval = (c: P, rx: number, ry: number) =>
  `M${n1(c.x - rx)} ${n1(c.y)}a${n1(rx)} ${n1(ry)} 0 1 1 ${n1(rx * 2)} 0a${n1(rx)} ${n1(ry)} 0 1 1 ${n1(-rx * 2)} 0Z`

/** The outline of a balloon. Pieces may overlap: draw them all as one line first, then fill. `unit` is the size of its letters. */
export const body = (
  kind: Kind,
  c: P,
  w: number,
  h: number,
  seed: number,
  unit: number,
  square = SQUARENESS,
): string => {
  const dice = new Dice(seed),
    a = w / 2,
    b = h / 2
  if (kind === 'speech' || kind === 'whisper') {
    const p1 = dice.next() * TAU,
      p2 = dice.next() * TAU
    return smooth(
      Array.from({ length: 44 }, (_, i) => {
        const t = (i / 44) * TAU,
          k = 1 + 0.01 * Math.sin(2 * t + p1) + 0.007 * Math.sin(3 * t + p2)
        return edge(t, a * k, b * k, c, square)
      }),
    )
  }
  if (kind === 'thought') {
    // A ring of overlapping puffs.
    const around = Math.PI * (3 * (a + b) - Math.sqrt((3 * a + b) * (a + 3 * b))),
      n = Math.max(8, Math.floor(around / (unit * 2.5)))
    let d = oval(c, a * 0.93, b * 0.91)
    for (let i = 0; i < n; i++) {
      const e = edge(((i + dice.signed() * 0.12) / n) * TAU, a * 0.88, b * 0.85, c),
        r = (around / n) * dice.range(0.6, 0.72)
      d += oval(e, r, r * 0.95)
    }
    return d
  }
  if (kind === 'shout') {
    const n = Math.max(13, Math.floor((a + b) / (unit * 0.92)))
    return trace(
      Array.from({ length: n * 2 }, (_, i) => {
        const t = ((i + dice.signed() * 0.22) / (n * 2)) * TAU,
          reach = i % 2 ? 0 : unit * dice.range(0.75, 1.9),
          e = edge(t, a, b, c),
          l = Math.max(dist(e, c), 1)
        return { x: e.x + ((e.x - c.x) / l) * reach, y: e.y + ((e.y - c.y) / l) * reach }
      }),
    )
  }
  if (kind === 'radio') {
    // A box with nervous edges.
    const step = unit * 1.15,
      jag = unit * 0.34,
      out: P[] = [],
      r = rect({ x: c.x - a, y: c.y - b, w, h })
    ;[
      [0, -1],
      [1, 0],
      [0, 1],
      [-1, 0],
    ].forEach(([nx, ny], s) => {
      const p = r[s],
        q = r[(s + 1) % 4],
        n = Math.max(4, Math.floor(dist(p, q) / step) * 2)
      for (let i = 0; i < n; i++) {
        const e = mix(p, q, i / n),
          k = i % 2 ? jag * dice.range(0.7, 1.3) : 0
        out.push({ x: e.x + nx * k, y: e.y + ny * k })
      }
    })
    return trace(out)
  }
  return trace(rect({ x: c.x - a, y: c.y - b, w, h }))
}

/** The curve’s parameter for the point that lies in the direction `angle` from the center. */
const parameter = (angle: number, w: number, h: number, square: number) => {
  const p = square / 2,
    t = Math.atan2((Math.abs(Math.sin(angle)) / Math.max(h, 1)) ** p, (Math.abs(Math.cos(angle)) / Math.max(w, 1)) ** p)
  return Math.cos(angle) >= 0 ? (Math.sin(angle) >= 0 ? t : -t) : Math.sin(angle) >= 0 ? Math.PI - t : Math.PI + t
}

/** The tail toward whoever is talking, or the bubbles of a thought. */
export const tail = (
  kind: Kind,
  c: P,
  w: number,
  h: number,
  tip: P,
  unit: number,
  bend = 0.35,
  width = 1,
  square = SQUARENESS,
): { joined: string; loose: { c: P; rx: number; ry: number }[] } => {
  const none = { joined: '', loose: [] },
    length = dist(c, tip)
  if (length < 1 || kind === 'caption') return none
  const angle = Math.atan2(tip.y - c.y, tip.x - c.x),
    rim = edge(parameter(angle, w, h, square), w / 2, h / 2, c, square),
    reach = dist(c, rim)
  if (length <= reach + unit * 0.25) return none
  const d = { x: (tip.x - c.x) / length, y: (tip.y - c.y) / length },
    n = { x: -d.y, y: d.x },
    out = length - reach
  const at = (p: P, along: number, across: number): P => ({
    x: p.x + d.x * along + n.x * across,
    y: p.y + d.y * along + n.y * across,
  })
  if (kind === 'thought')
    return {
      joined: '',
      loose: [
        [0.24, 0.62],
        [0.58, 0.42],
        [0.9, 0.26],
      ].map(([t, r]) => ({
        c: at(c, reach + out * t, Math.sin(t * Math.PI) * out * bend * 0.3),
        rx: unit * r * 1.05 * width,
        ry: unit * r * 0.9 * width,
      })),
    }
  if (kind === 'radio') {
    const base = at(c, reach * 0.7, 0),
      k = unit * 0.7,
      q = unit * 0.62 * width,
      mid = at(rim, out * 0.45, 0)
    return {
      joined: trace([
        at(base, 0, q),
        at(mid, 0, k),
        at(mid, unit * 0.3, k * 0.2),
        tip,
        at(mid, 0, -k * 0.7),
        at(mid, -unit * 0.3, k * 0.15),
        at(base, 0, -q),
      ]),
      loose: [],
    }
  }
  const base = at(c, reach * 0.62, 0),
    q = Math.min(unit * (kind === 'shout' ? 0.95 : 0.78) * width, Math.min(w, h) * 0.3),
    run = dist(base, tip),
    mid = at(base, run * 0.52, run * bend * 0.42)
  const f = (p: P) => `${n1(p.x)} ${n1(p.y)}`
  return {
    joined: `M${f(at(base, 0, q))}Q${f(at(mid, 0, q * 0.5))} ${f(tip)}Q${f(at(mid, 0, -q * 0.5))} ${f(at(base, 0, -q))}Z`,
    loose: [],
  }
}
