// Places balloons the way a letterer would: in reading order, clear of faces, close to whoever is talking, with the tail
// aimed at their mouth. Ported from the app’s Script/AutoLetterer.swift.
import { type Effect, effect, reach } from './noise'
import { inset, middle, type Placed, placement, type Style } from './page'
import type { Line } from './script'
import { area, type Box, bounds, contains, dist, type Kind, type P } from './shapes'
import { balloonText, type Text } from './words'

export type Balloon = {
  type: 'balloon'
  kind: Kind
  speaker: string
  at: P
  text: Text
  tip: P | null
  bend: number
  joined: boolean
  seed: number
}
export type Noise = { type: 'noise'; effect: Effect; at: P }
export type Element = Balloon | Noise

type Spot = { tip: P | null; face: Box | null; off: boolean }
const over = (a: Box, b: Box) =>
  Math.max(0, Math.min(a.x + a.w, b.x + b.w) - Math.max(a.x, b.x)) *
  Math.max(0, Math.min(a.y + a.h, b.y + b.h) - Math.max(a.y, b.y))
const shrink = (b: Box, dx: number, dy: number): Box => ({
  x: b.x + dx,
  y: b.y + dy,
  w: Math.max(0, b.w - dx * 2),
  h: Math.max(0, b.h - dy * 2),
})
const inside = (b: Box, p: P) => p.x >= b.x && p.x < b.x + b.w && p.y >= b.y && p.y < b.y + b.h
const hits = (a: P, b: P, r: Box) => {
  for (let i = 0; i <= 14; i++)
    if (inside(r, { x: a.x + ((b.x - a.x) * i) / 14, y: a.y + ((b.y - a.y) * i) / 14 })) return true
  return false
}
const spread = (lo: number, hi: number, n: number) =>
  hi <= lo ? [(lo + hi) / 2] : Array.from({ length: n }, (_, i) => lo + ((hi - lo) * i) / (n - 1))
const GRID = 24

/** What to keep clear in a panel, in page coordinates. */
const scenery = (p: Placed) => {
  const picture = p.panel.picture
  if (!picture) return { faces: [], subject: null, attention: () => 0 }
  const placed = placement(picture, p.bounds),
    { faces, subject, attention: map } = picture.asset.scene
  const put = (b: Box): Box => ({
    x: placed.x + b.x * placed.w,
    y: placed.y + b.y * placed.h,
    w: b.w * placed.w,
    h: b.h * placed.h,
  })
  let s = subject && put(subject)
  if (s) {
    const x = Math.max(s.x, p.bounds.x),
      y = Math.max(s.y, p.bounds.y),
      w = Math.min(s.x + s.w, p.bounds.x + p.bounds.w) - x,
      h = Math.min(s.y + s.h, p.bounds.y + p.bounds.h) - y
    s = w > 0 && h > 0 ? { x, y, w, h } : null
  }
  return {
    faces: faces
      .map((f) => ({
        box: put(f.box),
        mouth: { x: placed.x + f.mouth.x * placed.w, y: placed.y + f.mouth.y * placed.h },
      }))
      .filter((f) => contains(p.polygon, middle(f.box)))
      .sort((a, b) => middle(a.box).x - middle(b.box).x),
    subject: s,
    attention: (r: Box) => {
      if (map.length !== GRID * GRID) return 0
      const u = (v: number) => Math.trunc(v * GRID),
        x0 = Math.max(0, u((r.x - placed.x) / placed.w)),
        x1 = Math.min(GRID - 1, u((r.x + r.w - placed.x) / placed.w)),
        y0 = Math.max(0, u((r.y - placed.y) / placed.h)),
        y1 = Math.min(GRID - 1, u((r.y + r.h - placed.y) / placed.h))
      if (x0 > x1 || y0 > y1) return 0
      let sum = 0
      for (let y = y0; y <= y1; y++) for (let x = x0; x <= x1; x++) sum += map[y * GRID + x]
      return sum / ((x1 - x0 + 1) * (y1 - y0 + 1))
    },
  }
}

export const letter = (p: Placed, lines: Line[], style: Style): Element[] => {
  if (!lines.length) return []
  const { faces, subject, attention } = scenery(p),
    room = inset(p.polygon, style.border / 2 + 4),
    b = bounds(room),
    whole = p.bounds
  if (room.length < 3 || b.w < 10 || b.h < 10) return []
  const clear = faces.map((f) => shrink(f.box, -f.box.w * 0.06, -f.box.h * 0.06))

  // Whom each speaker’s tail should point at: first to speak, first in reading direction.
  const speakers = [...new Set(lines.map((l) => l.speaker).filter(Boolean))],
    spots = new Map<string, Spot>(),
    free = [...faces]
  speakers.forEach((s, i) => {
    const f = free.shift()
    if (f) spots.set(s, { tip: f.mouth, face: f.box, off: false })
    else if (!faces.length) {
      const t = (i + 0.5) / speakers.length,
        a = subject ?? { x: whole.x + whole.w * 0.12, y: whole.y + whole.h * 0.55, w: whole.w * 0.76, h: whole.h * 0.4 }
      spots.set(s, { tip: { x: a.x + a.w * t, y: a.y + a.h * (subject ? 0.28 : 0.35) }, face: null, off: false })
    } else spots.set(s, { tip: null, face: null, off: true })
  })

  // Smaller lettering only when the words would not fit otherwise.
  const spoken = lines.filter((l) => l.kind !== 'sfx'),
    space = area(p.polygon)
  let scale = 1
  while (scale > 0.72) {
    if (
      spoken.reduce((sum, l) => {
        const t = balloonText(l.kind as Kind, l.text, scale, style)
        return sum + t.w * t.h
      }, 0) <
      space * 0.44
    )
      break
    scale -= 0.07
  }

  /** Whether a balloon this big fits somewhere without covering a face. */
  const roomy = (w: number, h: number) =>
    !clear.length ||
    spread(b.y + h / 2, b.y + b.h - h / 2, 7).some((y) =>
      spread(b.x + w / 2, b.x + b.w - w / 2, 7).some((x) =>
        clear.every((f) => !over(shrink({ x: x - w / 2, y: y - h / 2, w, h }, w * 0.05, h * 0.05), f)),
      ),
    )

  const items = spoken.map((line) => {
    const kind = line.kind as Kind
    let text = balloonText(kind, line.text, scale, style),
      grown = scale
    // A one-word shout fills its balloon.
    if (kind === 'shout' && line.text.replaceAll('*', '').length <= 6) {
      const big = balloonText(kind, line.text, scale * 1.6, style)
      if (
        big.w < b.w * 0.5 &&
        big.h < b.h * 0.3 &&
        roomy(big.w + style.size * scale * 4, big.h + style.size * scale * 4)
      ) {
        text = big
        grown = scale * 1.6
      }
    }
    if (text.w > b.w * 0.94) text = balloonText(kind, line.text, grown, style, b.w * (kind === 'caption' ? 0.94 : 0.9))
    // Spikes and puffs reach past the body.
    const more = style.size * grown * (kind === 'shout' ? 1.25 : kind === 'thought' ? 0.7 : kind === 'radio' ? 0.4 : 0)
    return {
      line,
      kind,
      text,
      w: Math.min(text.w + more * 2, b.w),
      h: Math.min(text.h + more * 2, b.h),
      spot: spots.get(line.speaker),
    }
  })

  // A narrow beam search over a grid of positions, one balloon at a time.
  type State = { rects: Box[]; cost: number }
  let beam: State[] = [{ rects: [], cost: 0 }]
  items.forEach((item, i) => {
    const { w, h, kind, spot } = item,
      caption = kind === 'caption',
      closing = caption && i > 0 && i === items.length - 1,
      tip = spot?.tip
    const xs = spread(b.x + w / 2, b.x + b.w - w / 2, 11),
      ys = spread(b.y + h / 2, b.y + b.h - h / 2, 13),
      next: State[] = []
    for (const y of ys)
      for (const x of xs) {
        const r: Box = { x: x - w / 2, y: y - h / 2, w, h },
          c = { x, y }
        let here = (faces.length ? 130 : 420) * attention(r)
        for (const f of clear) {
          const o = over(shrink(r, w * 0.05, h * 0.05), f)
          if (o > 0) here += 500 + (1600 * o) / Math.max(f.w * f.h, 1)
        }
        // Corners must stay inside slanted panels.
        for (const q of [
          [0.12, 0.12],
          [0.88, 0.12],
          [0.12, 0.88],
          [0.88, 0.88],
        ])
          if (!contains(room, { x: r.x + w * q[0], y: r.y + h * q[1] })) here += 420
        if (caption) {
          const corner = closing ? { x: b.x + b.w, y: b.y + b.h } : { x: b.x, y: b.y }
          here += (240 * (Math.abs(x - corner.x) - w / 2)) / b.w + (300 * (Math.abs(y - corner.y) - h / 2)) / b.h
        } else {
          here += (95 * (r.y - b.y)) / b.h
          if (tip) {
            here += (85 * Math.abs(x - tip.x)) / b.w + (45 * dist(c, tip)) / Math.hypot(b.w, b.h)
            // Tails read best going down, and need somewhere to go.
            if (y > tip.y) here += 60
            if (dist(c, tip) < h * 0.7) here += 120
            // Thoughts need room for their bubbles.
            if (kind === 'thought' && spot.face) {
              const f = spot.face,
                gap = Math.hypot(
                  Math.max(0, f.x - r.x - w, r.x - f.x - f.w),
                  Math.max(0, f.y - r.y - h, r.y - f.y - f.h),
                )
              here += 90 * Math.max(0, 1 - gap / (style.size * 1.9))
            }
            for (const f of clear) if (!inside(f, tip) && hits(c, tip, f)) here += 260
          }
        }
        for (const state of beam) {
          let cost = state.cost + here
          state.rects.forEach((old, j) => {
            const related = items[j].line.speaker === item.line.speaker && !!item.line.speaker,
              o = over(shrink(r, related ? 3 : -3, related ? 3 : -2), old)
            if (o > 0) cost += 700 + (4000 * o) / Math.max(w * h, 1)
          })
          const last = state.rects[state.rects.length - 1]
          if (last) {
            const m = middle(last)
            if (items[i - 1].line.speaker === item.line.speaker && item.line.speaker) {
              // Two balloons from one speaker belong together, slightly staggered.
              const gap = Math.hypot(
                Math.max(0, Math.abs(x - m.x) - (w + last.w) / 2),
                Math.max(0, Math.abs(y - m.y) - (h + last.h) / 2),
              )
              cost += (520 * gap) / Math.min(b.w, b.h) + (Math.abs(x - m.x) < w * 0.08 ? 25 : 0)
              for (const f of clear) if (hits(c, m, f)) cost += 500
            }
            // Reading order: each balloon comes after the last, down the page or along it.
            cost +=
              900 * Math.max(0, m.y / b.h + (m.x / b.w) * 0.42 + 0.07 - (y / b.h + (x / b.w) * 0.42)) +
              400 * Math.max(0, (last.y - r.y) / b.h)
          }
          next.push({ rects: [...state.rects, r], cost })
        }
      }
    beam = next.sort((a, c) => a.cost - c.cost).slice(0, 10)
  })

  const chosen = beam[0].rects,
    tailTo = (r: Box, spot: Spot, kind: Kind): { tip: P; bend: number } => {
      const c = middle(r)
      if (spot.off || !spot.tip) {
        const right = c.x > whole.x + whole.w / 2
        return {
          tip: {
            x: right ? whole.x + whole.w - 2 : whole.x + 2,
            y: Math.min(whole.y + whole.h - 10, r.y + r.h + whole.h * 0.16),
          },
          bend: right ? -0.2 : 0.2,
        }
      }
      let mouth = spot.tip
      if (!spot.face) {
        // With no mouth to aim for, make sure the tail is long enough to be seen, but not so long that it wanders off.
        const dx = mouth.x - c.x,
          dy = mouth.y - c.y,
          l = Math.hypot(dx, dy),
          way = l < 1 ? { x: 0, y: 1 } : { x: dx / l, y: dy / l }
        const rim = Math.min(
            Math.abs(way.x) < 0.01 ? Infinity : r.w / 2 / Math.abs(way.x),
            Math.abs(way.y) < 0.01 ? Infinity : r.h / 2 / Math.abs(way.y),
          ),
          far = Math.min(Math.max(l, rim + style.size * 2.6), rim + style.size * (p.panel.picture ? 6 : 3))
        mouth = { x: c.x + way.x * far, y: c.y + way.y * far }
      }
      const d = Math.max(dist(c, mouth), 1),
        way = { x: (c.x - mouth.x) / d, y: (c.y - mouth.y) / d }
      // Stop short of the lips, about half a face away.
      let gap = Math.min((spot.face?.h ?? style.size) * 0.5, d * 0.45)
      if (kind === 'thought' && spot.face) {
        const f = spot.face,
          across = Math.abs(way.x) < 0.01 ? Infinity : ((way.x > 0 ? f.x + f.w : f.x) - mouth.x) / way.x,
          down = Math.abs(way.y) < 0.01 ? Infinity : ((way.y > 0 ? f.y + f.h : f.y) - mouth.y) / way.y
        gap = Math.max(gap, Math.min(Math.min(across, down) + style.size * 0.3, d * 0.8))
      }
      const tip = { x: mouth.x + way.x * gap, y: mouth.y + way.y * gap }
      return { tip, bend: tip.x > c.x ? -0.28 : 0.28 }
    }

  const out: Balloon[] = items.map((item, i) => {
    const before = items[i - 1],
      joined =
        !!before &&
        item.kind === 'speech' &&
        before.kind === 'speech' &&
        !!item.line.speaker &&
        before.line.speaker === item.line.speaker
    const t = item.kind !== 'caption' && !joined && item.spot ? tailTo(chosen[i], item.spot, item.kind) : null
    return {
      type: 'balloon',
      kind: item.kind,
      speaker: item.line.speaker,
      at: middle(chosen[i]),
      text: item.text,
      tip: t?.tip ?? null,
      bend: t?.bend ?? 0,
      joined,
      seed: p.panel.id * 31 + i * 7 + 5,
    }
  })
  // In a run of joined balloons the tail belongs on the one with the clearest way to the speaker.
  for (let i = 0; i < out.length; ) {
    let j = i + 1
    while (j < out.length && out[j].joined) j++
    const spot = items[i].spot
    if (j - i > 1 && spot?.tip) {
      const group = Array.from({ length: j - i }, (_, k) => i + k),
        cost = (k: number) =>
          group.reduce(
            (s, m) => s + (m !== k && hits(middle(chosen[k]), spot.tip!, chosen[m]) ? 1000 : 0),
            dist(middle(chosen[k]), spot.tip!),
          ) + (inside(chosen[k], spot.tip!) ? 5000 : 0)
      const best = group.reduce((a, k) => (cost(k) < cost(a) ? k : a))
      for (const k of group) {
        const t = k === best ? tailTo(chosen[k], spot, 'speech') : null
        out[k].tip = t?.tip ?? null
        out[k].bend = t?.bend ?? 0
      }
    }
    i = j
  }

  const taken = out.flatMap((e, i) => [
    ...(e.tip ? [[e.at, e.tip]] : []),
    ...(e.joined ? [[out[i - 1].at, e.at]] : []),
  ]) as [P, P][]
  const noises: Noise[] = lines
    .filter((l) => l.kind === 'sfx')
    .map((l) => {
      const e = effect(l.text),
        probe = reach(e),
        k = Math.min(
          (b.w * (e.burst ? 0.86 : 0.66)) / Math.max(probe.w, 1),
          (b.h * (e.burst ? 0.42 : 0.3)) / Math.max(probe.h, 1),
        )
      e.size = Math.max(12, Math.min(e.size * 1.5, e.size * k))
      const g = e.size / 64
      e.line *= Math.max(0.45, Math.min(g, 1.2))
      e.depth *= Math.max(0.4, Math.min(g, 1.3))
      let best = { cost: Infinity, at: middle(b), k: 1 }
      // Smaller if that is what it takes to keep off the faces.
      for (const s of [1, 0.82, 0.66]) {
        const size = reach({ ...e, size: e.size * s }),
          w = size.w,
          h = size.h + w * Math.abs(Math.sin(e.turn)) * 0.7
        for (const y of spread(b.y + h / 2, b.y + b.h - h / 2, 11))
          for (const x of spread(b.x + w / 2, b.x + b.w - w / 2, 9)) {
            const r = { x: x - w / 2, y: y - h / 2, w, h }
            let cost = (1 - s) * 130 + 160 * attention(r) + 24 * (1 - (y - b.y) / b.h)
            for (const f of clear) cost += (900 * over(r, f)) / Math.max(f.w * f.h, 1)
            for (const o of chosen) cost += (700 * over(r, o)) / Math.max(o.w * o.h, 1)
            for (const [q, z] of taken) if (hits(q, z, r)) cost += 260
            if (cost < best.cost) best = { cost, at: { x, y }, k: s }
          }
      }
      e.size *= best.k
      e.line *= best.k
      e.depth *= best.k
      e.seed = 7 + l.text.length
      return { type: 'noise', effect: e, at: best.at }
    })
  // Noises sit behind the balloons so speech is never covered.
  return [...noises, ...out]
}
