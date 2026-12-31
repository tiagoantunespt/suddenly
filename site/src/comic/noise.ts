// Sound effects: ported from the app’s Render/EffectArt.swift and Script/EffectPreset.swift.
import font from './letters.json'
import { Dice, type Box, type P } from './shapes'
import { capitals } from './words'

type Shape = 'arch' | 'bulge' | 'rise' | 'wave' | 'rattle'
export type Effect = {
  text: string
  size: number
  turn: number
  shape: Shape
  amount: number
  top: string
  bottom: string
  outline: string
  line: number
  halo: string | null
  depth: number
  burst: string | null
  seed: number
}

const ink = '#14121a',
  white = '#ffffff',
  yellow = '#ffd62e',
  red = '#ee3524',
  cyan = '#17a9e1',
  orange = '#f7892b',
  violet = '#5b3fa0',
  navy = '#1c2b5e'
const base = {
  text: '',
  size: 64,
  turn: -0.12,
  amount: 0.5,
  top: yellow,
  bottom: orange,
  outline: ink,
  line: 3,
  halo: white,
  depth: 5,
  burst: null,
  seed: 7,
}
export const presets: { sample: string; words: string[]; make: Effect }[] = [
  {
    sample: 'KAPOW!',
    words: ['pow', 'wham', 'bam', 'biff', 'sock', 'punch', 'smack', 'whack', 'thwack', 'slam'],
    make: { ...base, turn: -0.1, shape: 'bulge', amount: 0.45, burst: red },
  },
  {
    sample: 'BOOM!',
    words: ['boom', 'blam', 'crash', 'bang', 'kablam', 'blast', 'explo', 'kaboom', 'rumble', 'thud', 'doom'],
    make: { ...base, turn: -0.06, shape: 'rattle', amount: 0.8, top: orange, bottom: red, halo: yellow, depth: 7 },
  },
  {
    sample: 'WHOOSH',
    words: ['whoosh', 'fwoosh', 'swoosh', 'zoom', 'vroom', 'swish', 'fwip', 'thwip', 'zip', 'whiz', 'roar'],
    make: { ...base, turn: -0.16, shape: 'rise', amount: 0.8, top: white, bottom: cyan, halo: null, depth: 4 },
  },
  {
    sample: 'SPLASH',
    words: ['splash', 'splosh', 'drip', 'plop', 'glug', 'gurgle', 'squelch', 'slurp', 'bloop'],
    make: { ...base, turn: 0.05, shape: 'wave', amount: 0.7, top: cyan, bottom: navy, depth: 3 },
  },
  {
    sample: 'ZZZAP',
    words: ['zap', 'zzap', 'bzz', 'buzz', 'crackle', 'fzz', 'spark', 'tzz', 'electr'],
    make: { ...base, turn: -0.08, shape: 'rattle', amount: 1, top: white, bottom: yellow, halo: violet, depth: 0 },
  },
  {
    sample: 'RING',
    words: ['ring', 'beep', 'click', 'ding', 'ping', 'tick', 'knock', 'tap', 'buzzer', 'honk', 'clang'],
    make: { ...base, size: 44, turn: 0.08, shape: 'arch', amount: 0.5, bottom: yellow, halo: null, depth: 2 },
  },
  {
    sample: 'zzz',
    words: ['zzz', 'snore', 'yawn', 'sigh', 'hum', 'sniff', 'purr'],
    make: { ...base, size: 38, turn: -0.2, shape: 'rise', amount: 0.9, top: '#bfd7ff', bottom: violet, depth: 0 },
  },
  {
    sample: 'THOOM',
    words: ['thoom', 'stomp', 'clomp', 'quake', 'growl', 'grr', 'rrr'],
    make: {
      ...base,
      turn: 0,
      shape: 'arch',
      amount: 0.35,
      top: '#3a3646',
      bottom: ink,
      outline: white,
      line: 2.5,
      halo: ink,
      depth: 0,
    },
  },
]
/** The kind of noise a word makes, from the way it is spelled. */
export const effect = (text: string): Effect => {
  const t = text.toLowerCase()
  return { ...(presets.find((p) => p.words.some((w) => t.includes(w))) ?? presets[0]).make, text }
}

const glyphs = font.glyphs as unknown as Record<string, [number, string]>,
  pairs = font.pairs as Record<string, number>

/** An outline as straight pieces short enough to bend. */
const pieces = (d: string, step: number): P[][] => {
  const out: P[][] = []
  let at: P = { x: 0, y: 0 },
    line: P[] = []
  for (const [, op, rest] of d.matchAll(/([MLQCZ])([^MLQCZ]*)/g)) {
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
      a = at,
      n = Math.max(1, Math.min(24, Math.ceil(Math.hypot(to.x - a.x, to.y - a.y) / step)))
    for (let i = 1; i <= n; i++) {
      const t = i / n,
        u = 1 - t
      line.push(
        op === 'L'
          ? { x: a.x * u + to.x * t, y: a.y * u + to.y * t }
          : op === 'Q'
            ? { x: u * u * a.x + 2 * u * t * v[0] + t * t * to.x, y: u * u * a.y + 2 * u * t * v[1] + t * t * to.y }
            : {
                x: u ** 3 * a.x + 3 * u * u * t * v[0] + 3 * u * t * t * v[2] + t ** 3 * to.x,
                y: u ** 3 * a.y + 3 * u * u * t * v[1] + 3 * u * t * t * v[3] + t ** 3 * to.y,
              },
      )
    }
    at = to
  }
  if (line.length) out.push(line)
  return out
}
const box = (rings: P[][]): Box => {
  let x0 = Infinity,
    y0 = Infinity,
    x1 = -Infinity,
    y1 = -Infinity
  for (const r of rings)
    for (const p of r) {
      x0 = Math.min(x0, p.x)
      x1 = Math.max(x1, p.x)
      y0 = Math.min(y0, p.y)
      y1 = Math.max(y1, p.y)
    }
  return x0 > x1 ? { x: -20, y: -20, w: 40, h: 40 } : { x: x0, y: y0, w: x1 - x0, h: y1 - y0 }
}

const bend =
  (b: Box, shape: Shape, amount: number) =>
  (p: P): P => {
    const w = Math.max(b.w, 1),
      h = Math.max(b.h, 1),
      u = (p.x - b.x) / w,
      my = b.y + b.h / 2,
      y = p.y - my
    if (shape === 'rise') {
      const k = amount * 1.1,
        grow = 1 - k * 0.42 + k * u,
        x = u * (1 - k * 0.32) + u * u * k * 0.32
      return { x: b.x + w * x, y: my + y * grow - h * k * 0.1 * u }
    }
    if (shape === 'arch') {
      const sweep = Math.max(amount, 0.02) * 1.9,
        r = w / sweep,
        a = (u - 0.5) * sweep
      return { x: b.x + b.w / 2 + Math.sin(a) * (r - y), y: my + r - Math.cos(a) * (r - y) }
    }
    if (shape === 'bulge') return { x: p.x, y: my + y * (1 - amount * 0.3 + amount * 1.05 * Math.sin(u * Math.PI)) }
    if (shape === 'wave') return { x: p.x, y: p.y + Math.sin(u * 2 * Math.PI) * h * 0.32 * amount }
    return p
  }

/** The drawn letters, bent into shape and centered on zero. */
export const letters = (
  e: Effect,
): { rings: P[][]; box: Box /** Where each letter’s rings end. */; ends: number[] } => {
  const k = e.size / font.cap,
    dice = new Dice(e.seed),
    all: P[][] = [],
    ends: number[] = []
  let x = 0,
    before = '',
    count = 0
  for (const c of capitals(e.text)) {
    const g = glyphs[c] ?? glyphs[c.toUpperCase()]
    if (!g) {
      x += 220 * k
      before = ''
      continue
    }
    x += (pairs[before + c] ?? 0) * k
    let rings = pieces(g[1], 50).map((r) => r.map((p) => ({ x: p.x * k + x, y: p.y * k })))
    if (e.shape === 'rattle' && rings.length) {
      const b = box(rings),
        a = e.amount,
        sign = count % 2 ? -1 : 1,
        turn = (sign * 0.1 + dice.signed() * 0.1) * a,
        grow = 1 + (sign * 0.07 + dice.signed() * 0.08) * a,
        cx = b.x + b.w / 2,
        cy = b.y + b.h / 2,
        dy = dice.signed() * b.h * 0.1 * a
      rings = rings.map((r) =>
        r.map((p) => {
          const u = (p.x - cx) * grow,
            v = (p.y - cy) * grow
          return {
            x: cx + u * Math.cos(turn) - v * Math.sin(turn),
            y: cy + dy + u * Math.sin(turn) + v * Math.cos(turn),
          }
        }),
      )
    }
    if (rings.length) {
      all.push(...rings)
      ends.push(all.length)
      count++
    }
    x += g[0] * k
    before = c
  }
  const flat = box(all),
    bent = all.map((r) => r.map(bend(flat, e.shape, e.amount))),
    b = box(bent),
    mx = b.x + b.w / 2,
    my = b.y + b.h / 2
  return {
    rings: bent.map((r) => r.map((p) => ({ x: p.x - mx, y: p.y - my }))),
    box: { x: -b.w / 2, y: -b.h / 2, w: b.w, h: b.h },
    ends,
  }
}

/** A ragged star that sits behind the letters. */
const star = (b: Box, seed: number): P[] => {
  const dice = new Dice(seed + 1),
    n = 15
  return Array.from({ length: n * 2 }, (_, i) => {
    const t = ((i + dice.signed() * 0.25) / (n * 2)) * 2 * Math.PI,
      k = i % 2 ? dice.range(0.74, 0.86) : dice.range(1.04, 1.42)
    return { x: Math.cos(t) * b.w * 0.7 * k, y: Math.sin(t) * b.h * 0.98 * k }
  })
}

/** Everything that gets drawn, including the star, before turning. */
export const reach = (e: Effect, art = letters(e)): Box => {
  const r = e.burst ? box([star(art.box, e.seed)]) : art.box,
    edge = e.line + (e.halo ? Math.max(4, e.size * 0.09) / 2 : 0) + e.depth
  return { x: r.x - edge, y: r.y - edge, w: r.w + edge * 2, h: r.h + edge * 2 }
}

const line = (rings: P[][]) => {
  const p = new Path2D()
  for (const r of rings) {
    r.forEach((q, i) => (i ? p.lineTo(q.x, q.y) : p.moveTo(q.x, q.y)))
    p.closePath()
  }
  return p
}

/** Draws an effect around zero, not turned yet. */
export const drawNoise = (ctx: CanvasRenderingContext2D, e: Effect, art = letters(e)) => {
  const path = line(art.rings),
    r = art.box
  ctx.save()
  ctx.lineJoin = 'round'
  if (e.burst) {
    const s = line([star(r, e.seed)])
    ctx.fillStyle = e.burst
    ctx.strokeStyle = e.outline
    ctx.lineWidth = Math.max(1.5, e.line * 0.8)
    ctx.fill(s)
    ctx.stroke(s)
  }
  // The depth runs down and to the right on the page, whatever the angle of the letters.
  const c = Math.cos(-e.turn),
    s = Math.sin(-e.turn),
    away = { x: c * 0.8 - s * 0.75, y: s * 0.8 + c * 0.75 },
    steps = Math.max(1, Math.floor(e.depth / 0.8))
  const block = (width: number, color: string) => {
    ctx.strokeStyle = ctx.fillStyle = color
    ctx.lineWidth = width
    for (let i = e.depth > 0 ? steps : 0; i >= 0; i--) {
      const t = (e.depth * i) / steps
      ctx.save()
      ctx.translate(away.x * t, away.y * t)
      ctx.stroke(path)
      ctx.fill(path)
      ctx.restore()
    }
  }
  if (e.halo) block(e.line * 2 + Math.max(4, e.size * 0.09), e.halo)
  block(e.line * 2, e.outline)
  ctx.clip(path)
  const g = ctx.createLinearGradient(0, r.y, 0, r.y + r.h)
  g.addColorStop(0.12, e.top)
  g.addColorStop(0.88, e.bottom)
  ctx.fillStyle = g
  ctx.fillRect(r.x, r.y, r.w, r.h)
  if (e.top !== e.bottom) {
    // Dots carry the top color down into the bottom one.
    const pitch = Math.max(3, e.size * 0.085),
      from = -r.h * 0.05
    ctx.fillStyle = e.top
    ctx.beginPath()
    for (let y = from, row = 0; y <= r.y + r.h; y += pitch * 0.86, row++) {
      const d = pitch * 0.78 * Math.max(0, 1 - (y - from) / (r.h * 0.5))
      if (d <= 0.4) continue
      for (let x = r.x + (row % 2 ? pitch / 2 : 0); x <= r.x + r.w; x += pitch) {
        ctx.moveTo(x + d / 2, y)
        ctx.arc(x, y, d / 2, 0, 7)
      }
    }
    ctx.fill()
  }
  ctx.restore()
}

/** An effect as a picture of its own, turned the way it will be on the page. `scale` is pixels per point. */
export const noisePicture = (e: Effect, scale: number) => {
  const art = letters(e),
    r = reach(e, art),
    c = Math.abs(Math.cos(e.turn)),
    s = Math.abs(Math.sin(e.turn))
  const w = 2 * (Math.max(-r.x, r.x + r.w) * c + Math.max(-r.y, r.y + r.h) * s) + 2,
    h = 2 * (Math.max(-r.x, r.x + r.w) * s + Math.max(-r.y, r.y + r.h) * c) + 2
  const canvas = document.createElement('canvas')
  canvas.width = Math.ceil(w * scale)
  canvas.height = Math.ceil(h * scale)
  const ctx = canvas.getContext('2d')!
  ctx.scale(scale, scale)
  ctx.translate(w / 2, h / 2)
  ctx.rotate(e.turn)
  drawNoise(ctx, e, art)
  return { canvas, w, h }
}
