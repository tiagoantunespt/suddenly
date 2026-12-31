import type { Box, Page, Point } from '../lib/types'

const N = 72
const FULL: Point[] = [
  [0, 0],
  [1, 0],
  [1, 1],
  [0, 1],
]

/** The same number of points for every outline, corners kept, starting top left, so one panel can turn into the next. */
export function outline(points: Point[] | null, w: number, h: number): Float64Array {
  let p = (points ?? FULL).map(([x, y]) => [x * w, y * h] as Point)
  if (
    p.reduce((a, [x, y], i) => {
      const [u, v] = p[(i + 1) % p.length]
      return a + x * v - u * y
    }, 0) < 0
  )
    p = p.reverse()
  const from = p.reduce((b, q, i) => (q[0] + q[1] < p[b][0] + p[b][1] ? i : b), 0)
  p = [...p.slice(from), ...p.slice(0, from)]
  if (p.length > N) {
    const all = p
    p = Array.from({ length: N }, (_, i) => all[Math.floor((i * all.length) / N)])
  }
  const edges = p.map((q, i) => Math.hypot(p[(i + 1) % p.length][0] - q[0], p[(i + 1) % p.length][1] - q[1])),
    total = edges.reduce((a, b) => a + b, 0) || 1,
    spare = N - p.length
  const share = edges.map((e) => (e / total) * spare),
    whole = share.map(Math.floor)
  let left = spare - whole.reduce((a, b) => a + b, 0)
  for (const i of share
    .map((s, i) => [s - whole[i], i])
    .sort((a, b) => b[0] - a[0])
    .map((x) => x[1]))
    if (left > 0) {
      whole[i]++
      left--
    }
  const out = new Float64Array(N * 2)
  let k = 0
  p.forEach(([x, y], i) => {
    const [u, v] = p[(i + 1) % p.length],
      n = whole[i] + 1
    for (let j = 0; j < n; j++) {
      out[k++] = x + ((u - x) * j) / n
      out[k++] = y + ((v - y) * j) / n
    }
  })
  return out
}

/** A page is laid out this large and only ever made smaller from there, so panels stay sharp up close. */
export const LONG = 1700
export const base = (p: Page) => {
  const k = LONG / Math.max(p.w, p.h)
  return { w: p.w * k, h: p.h * k }
}

export type View = { width: number; height: number; top: number; bottom: number; side: number }
export type Shot = { x: number; y: number; k: number; dim: number; hole: Float64Array }

/** Where to stand to see a piece of a page. */
export function shot(page: Page, box: Box | null, points: Point[] | null, v: View): Shot {
  const b = base(page),
    [x, y, w, h] = box ?? [0, 0, 1, 1],
    pad = box ? 0.012 : 0,
    rw = (w + pad * 2) * b.w,
    rh = (h + pad * 2) * b.h
  const roomW = v.width - v.side * 2,
    roomH = v.height - v.top - v.bottom,
    all = Math.min(roomW / b.w, roomH / b.h)
  // Small panels don’t need to fill a wall.
  const k = Math.min(roomW / rw, roomH / rh, all * 4.5, 1.35)
  return {
    k,
    x: v.width / 2 - (x + w / 2) * b.w * k,
    y: v.top + roomH / 2 - (y + h / 2) * b.h * k,
    dim: box ? 1 : 0,
    hole: outline(points, b.w, b.h),
  }
}

/** Moves everything towards where it should be, smoothly, and can be sent elsewhere at any moment. */
export class Camera {
  now: Shot | null = null
  private to: Shot | null = null
  private speed = { x: 0, y: 0, k: 0, dim: 0 }
  private hole = new Float64Array(N * 2)
  private frame = 0
  private last = 0
  constructor(
    private paint: (s: Shot) => void,
    private calm: boolean,
  ) {}

  send(to: Shot, cut = false) {
    this.to = to
    if (!this.now || cut || this.calm) {
      this.now = { ...to, hole: to.hole.slice() }
      this.speed = { x: 0, y: 0, k: 0, dim: 0 }
      this.hole.fill(0)
      this.paint(this.now)
      return
    }
    if (!this.frame) {
      this.last = performance.now()
      this.frame = requestAnimationFrame(this.step)
    }
  }
  stop() {
    cancelAnimationFrame(this.frame)
    this.frame = 0
  }

  private step = (t: number) => {
    const dt = Math.min(0.04, (t - this.last) / 1000),
      a = this.now!,
      b = this.to!,
      T = 0.25
    this.last = t
    // A spring that never overshoots.
    const w = 2 / T,
      e = Math.exp(-w * dt),
      go = (from: number, to: number, v: number): [number, number] => {
        const d = from - to,
          m = (v + w * d) * dt
        return [to + (d + m) * e, (v - w * m) * e]
      }
    // The middle of the screen moves in a straight line while the size changes.
    ;[a.k, this.speed.k] = go(Math.log(a.k), Math.log(b.k), this.speed.k)
    a.k = Math.exp(a.k)
    ;[a.x, this.speed.x] = go(a.x, b.x, this.speed.x)
    ;[a.y, this.speed.y] = go(a.y, b.y, this.speed.y)
    ;[a.dim, this.speed.dim] = go(a.dim, b.dim, this.speed.dim)
    let far =
      Math.abs(a.x - b.x) + Math.abs(a.y - b.y) + Math.abs(Math.log(a.k / b.k)) * 600 + Math.abs(a.dim - b.dim) * 200
    for (let i = 0; i < N * 2; i++) {
      ;[a.hole[i], this.hole[i]] = go(a.hole[i], b.hole[i], this.hole[i])
      far += Math.abs(a.hole[i] - b.hole[i]) * 0.02
    }
    if (far < 0.6) {
      this.now = { ...b, hole: b.hole.slice() }
      this.speed = { x: 0, y: 0, k: 0, dim: 0 }
      this.hole.fill(0)
      this.frame = 0
      this.paint(this.now)
      return
    }
    this.paint(a)
    this.frame = requestAnimationFrame(this.step)
  }
}

export type Stop = { page: number; panel: number | null; letters: number[] }

/** Every stop on the way through a book. Lettering that hangs over several panels is there from the start of its page. */
export function stops(pages: Page[], rtl: boolean): Stop[] {
  return pages.flatMap((p, page): Stop[] => {
    const order = (l: number[]) => {
      const mid = (i: number) => p.letters[i].box[1] + p.letters[i].box[3] / 2,
        rows: number[][] = []
      for (const i of [...l].sort((a, b) => mid(a) - mid(b))) {
        const row = rows.at(-1),
          a = p.letters[i].box,
          b = row && p.letters[row[0]].box,
          shared = b ? Math.min(a[1] + a[3], b[1] + b[3]) - Math.max(a[1], b[1]) : 0
        if (row && b && shared > Math.min(a[3], b[3]) * 0.45) row.push(i)
        else rows.push([i])
      }
      return rows.flatMap((r) => r.sort((a, b) => (p.letters[a].box[0] - p.letters[b].box[0]) * (rtl ? -1 : 1)))
    }
    const of = (n: number | null) => p.letters.map((_, i) => i).filter((i) => p.letters[i].panel === n)
    if (!p.panels.length) return [{ page, panel: null, letters: order(of(null)) }]
    return p.panels.map((_, panel) => ({ page, panel, letters: order(of(panel)) }))
  })
}
export const loose = (p: Page) => p.letters.map((_, i) => i).filter((i) => p.letters[i].panel === null)
