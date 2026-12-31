// Text broken into lines that suit the balloon around it: ported from the app’s Lettering/BalloonText.swift and LetteringFonts.swift.

import type { Style } from './page'
import { type Kind, SQUARENESS } from './shapes'

type Run = { text: string; strong: boolean; w: number }
type Word = { runs: Run[]; w: number }
export type Line = { runs: Run[]; w: number; y: number }
export type Text = { lines: Line[]; w: number; h: number; cap: number; size: number; font: string; strong: string }

const CAP = 0.7
const pen = document.createElement('canvas').getContext('2d')!

/** Loads the four cuts of the lettering font before anything is measured. */
export const lettersReady = () =>
  Promise.all(
    ['400 20px Letters', '700 20px Letters', 'italic 400 20px Letters', 'italic 700 20px Letters'].map((f) =>
      document.fonts.load(f, 'AaIi?!'),
    ),
  )

const isLetter = (c: string) => /\p{L}/u.test(c)
/** Capitals that alternate between the font’s two drawings, with the crossed I kept for the word "I", as letterers do. */
export const capitals = (text: string) => {
  let out = '',
    word = '',
    at = 0
  const recent = new Map<string, number>()
  const flush = () => {
    if (!word) return
    const bare = word.replace(/^\P{L}+|\P{L}+$/gu, ''),
      pronoun = bare === 'I' || /^I['’-]/.test(bare)
    let started = false
    for (const c of word) {
      at++
      if (c === 'I') out += pronoun && !started ? 'I' : 'i'
      else if (isLetter(c)) {
        const r = recent.get(c),
          small = r !== undefined && r > 0 && at - r < 9
        recent.set(c, small ? -at : at)
        out += small ? c.toLowerCase() : c
      } else out += c
      if (isLetter(c)) started = true
    }
    word = ''
  }
  for (const c of text.toUpperCase()) {
    if (/\s/.test(c)) {
      flush()
      out += c
      at++
    } else word += c
  }
  flush()
  return out
}

/** Splits text into plain and *stressed* runs. */
const runs = (text: string) => {
  const c = [...text],
    out: { text: string; strong: boolean }[] = []
  let now = '',
    strong = false
  c.forEach((x, i) => {
    if (x === '*' && (strong || (i + 1 < c.length && !/\s/.test(c[i + 1]) && c.slice(i + 2).includes('*')))) {
      if (now) out.push({ text: now, strong })
      now = ''
      strong = !strong
    } else now += x
  })
  if (now) out.push({ text: now, strong })
  return out
}

const width = (text: string, font: string) => {
  pen.font = font
  return pen.measureText(text).width
}

const words = (text: string, font: string, strong: string): Word[] => {
  const parts = runs(text),
    whole = capitals(parts.map((r) => r.text).join('')),
    out: Word[] = []
  let at = 0,
    fresh = true
  for (const r of parts) {
    const piece = whole.slice(at, (at += r.text.length))
    for (const bit of piece.split(/(\s+)/)) {
      if (!bit) continue
      if (/^\s+$/.test(bit)) {
        fresh = true
        continue
      }
      const w = width(bit, r.strong ? strong : font)
      if (fresh || !out.length) out.push({ runs: [], w: 0 })
      const last = out[out.length - 1]
      last.runs.push({ text: bit, strong: r.strong, w })
      last.w += w
      fresh = false
    }
  }
  return out
}

const greedy = (ws: Word[], space: number, limit: number): [number, number][] => {
  const out: [number, number][] = []
  let start = 0,
    used = 0
  ws.forEach((w, i) => {
    if (i > start && used + space + w.w > limit) {
      out.push([start, i])
      start = i
      used = w.w
    } else used += (i === start ? 0 : space) + w.w
  })
  if (start < ws.length) out.push([start, ws.length])
  return out
}

/** Breaks words into exactly `n` lines, wide in the middle and narrow at both ends. */
const lens = (ws: Word[], space: number, n: number): [number, number][] | null => {
  const m = ws.length
  if (n > m) return null
  if (n === 1) return [[0, m]]
  const profile = Array.from({ length: n }, (_, i) => {
      const y = (((i + 0.5) / n) * 2 - 1) * 0.86
      return Math.sqrt(1 - y * y)
    }),
    sums = [0]
  for (const w of ws) sums.push(sums[sums.length - 1] + w.w + space)
  const run = (a: number, b: number) => sums[b] - sums[a] - space,
    target = (sums[m] - space * n) / profile.reduce((a, b) => a + b)
  const cost = Array.from({ length: n + 1 }, () => new Array<number>(m + 1).fill(Infinity)),
    from = Array.from({ length: n + 1 }, () => new Array<number>(m + 1).fill(0))
  cost[0][0] = 0
  for (let k = 1; k <= n; k++)
    for (let end = k; end <= m - (n - k); end++)
      for (let s = k - 1; s < end; s++)
        if (cost[k - 1][s] < Infinity) {
          const d = run(s, end) - target * profile[k - 1],
            c = cost[k - 1][s] + d * d * (d > 0 ? 1.4 : 1)
          if (c < cost[k][end]) {
            cost[k][end] = c
            from[k][end] = s
          }
        }
  if (cost[n][m] === Infinity) return null
  const out: [number, number][] = []
  for (let k = n, end = m; k > 0; k--) {
    out.unshift([from[k][end], end])
    end = from[k][end]
  }
  return out
}

/** The smallest balloon of this kind that leaves air around every line. */
const fit = (widths: number[], leading: number, cap: number, size: number, kind: Kind) => {
  const height = (widths.length - 1) * leading + cap,
    widest = Math.max(...widths)
  if (kind === 'radio') return { w: widest + size * 2.1, h: height + size * 1.7 }
  const p = SQUARENESS,
    air = size * 0.62
  let best = { w: 0, h: 0 },
    least = Infinity
  for (let k = 1; k <= 1.7; k += 0.06) {
    const b = (height / 2 + size * 0.66) * k
    let a = 0
    for (let i = 0; i < widths.length; i++) {
      const y = Math.abs(-height / 2 + cap / 2 + i * leading) + cap / 2 + size * 0.1
      if (y >= b) {
        a = Infinity
        break
      }
      a = Math.max(a, (widths[i] / 2 + air) / (1 - (y / b) ** p) ** (1 / p))
    }
    const area = a * b * (1 + Math.max(0, (b * 1.15) / a - 1))
    if (area < least) {
      least = area
      best = { w: a * 2, h: b * 2 }
    }
  }
  return kind === 'shout'
    ? { w: best.w * 1.06, h: best.h * 1.1 }
    : kind === 'thought'
      ? { w: best.w * 1.04, h: best.h * 1.06 }
      : best
}

export const balloonText = (kind: Kind, text: string, scale: number, style: Style, wanted?: number): Text => {
  const size = style.size * scale * (kind === 'shout' ? 1.18 : kind === 'whisper' ? 0.86 : 1),
    slant = kind === 'radio' ? 'italic ' : ''
  const font = `${slant}${kind === 'shout' ? 700 : 400} ${size}px Letters`,
    strong = `italic 700 ${size}px Letters`,
    cap = CAP * size,
    leading = size * 1.1,
    space = 0.25 * size
  const ws = words(text, font, strong)
  if (!ws.length) return { lines: [], w: size * 3.4, h: size * 2.2, cap, size, font, strong }
  const set = (breaks: [number, number][]): Line[] =>
    breaks.map(([a, b], i) => ({
      runs: ws.slice(a, b).flatMap((w, k) => (k ? [{ text: ' ', strong: false, w: space }, ...w.runs] : w.runs)),
      w: ws.slice(a, b).reduce((s, w) => s + w.w, 0) + space * (b - a - 1),
      y: (-(breaks.length - 1) * leading) / 2 + i * leading,
    }))
  if (kind === 'caption') {
    const longest = Math.max(...ws.map((w) => w.w)),
      total = ws.reduce((s, w) => s + w.w + space, 0)
    const lines = set(
      greedy(
        ws,
        space,
        Math.max(
          longest,
          wanted ? wanted - size * 1.5 : Math.min(total, Math.max(size * 14, Math.sqrt(total * leading * 3.6))),
        ),
      ),
    )
    return {
      lines,
      w: Math.max(...lines.map((l) => l.w)) + size * 1.5,
      h: (lines.length - 1) * leading + cap + size * 1.25,
      cap,
      size,
      font,
      strong,
    }
  }
  let best: { score: number; breaks: [number, number][]; w: number; h: number } | null = null
  for (let n = 1; n <= Math.min(ws.length, 11); n++) {
    const breaks = lens(ws, space, n)
    if (!breaks) continue
    const widths = breaks.map(([a, b]) => ws.slice(a, b).reduce((s, w) => s + w.w, 0) + space * (b - a - 1)),
      f = fit(widths, leading, cap, size, kind),
      ratio = f.w / f.h
    let score = wanted
      ? Math.abs(f.w - wanted)
      : f.w * f.h * (1 + Math.max(0, 1.35 / ratio - 1) * 1.3 + Math.max(0, ratio / 2.2 - 1) * 1.1)
    if (breaks.length > 1 && widths[widths.length - 1] < Math.max(...widths) * 0.3) score *= 1.12
    if (!best || score < best.score) best = { score, breaks, ...f }
  }
  return { lines: set(best!.breaks), w: best!.w, h: best!.h, cap, size, font, strong }
}
