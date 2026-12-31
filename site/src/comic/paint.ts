// Draws a page: pictures, borders, balloons and noises, back to front, as the app’s Render/PageRenderer.swift does.
import type { Balloon, Element } from './letterer'
import { drawNoise } from './noise'
import type { Style } from './page'
import { body, type P, type Poly, tail, trace } from './shapes'

export const INK = '#14121a'

export const drawBorder = (ctx: CanvasRenderingContext2D, polygon: Poly, width: number) => {
  ctx.strokeStyle = INK
  ctx.lineWidth = width
  ctx.lineJoin = 'miter'
  ctx.stroke(new Path2D(trace(polygon, 2)))
}

/** The neck between two joined balloons. */
const neck = (a: P, b: P, unit: number) => {
  const d = Math.max(Math.hypot(b.x - a.x, b.y - a.y), 0.01),
    n = { x: (-(b.y - a.y) / d) * unit * 0.55, y: ((b.x - a.x) / d) * unit * 0.55 }
  return trace(
    [
      { x: a.x + n.x, y: a.y + n.y },
      { x: b.x + n.x, y: b.y + n.y },
      { x: b.x - n.x, y: b.y - n.y },
      { x: a.x - n.x, y: a.y - n.y },
    ],
    2,
  )
}

const words = (ctx: CanvasRenderingContext2D, b: Balloon) => {
  ctx.fillStyle = b.kind === 'whisper' ? '#5a5a66' : INK
  ctx.textBaseline = 'alphabetic'
  ctx.textAlign = 'left'
  for (const l of b.text.lines) {
    let x = b.kind === 'caption' ? b.at.x - b.text.w / 2 + b.text.size * 0.75 : b.at.x - l.w / 2
    for (const r of l.runs) {
      ctx.font = r.strong ? b.text.strong : b.text.font
      ctx.fillText(r.text, x, b.at.y + l.y + b.text.cap / 2)
      x += r.w
    }
  }
}

/** A balloon and the ones joined to it. */
export const drawBalloons = (ctx: CanvasRenderingContext2D, family: Balloon[], style: Style) => {
  const lead = family[family.length - 1],
    w = style.stroke * (lead.kind === 'shout' ? 1.7 : 1),
    fill = lead.kind === 'caption' ? '#ffd62e' : '#fff'
  const pieces: Path2D[] = [],
    shape = new Path2D(),
    puffs: { c: P; rx: number; ry: number }[] = []
  family.forEach((b, i) => {
    pieces.push(new Path2D(body(b.kind, b.at, b.text.w, b.text.h, b.seed, b.text.size)))
    if (b.tip) {
      const t = tail(b.kind, b.at, b.text.w, b.text.h, b.tip, b.text.size, b.bend)
      if (t.joined) pieces.push(new Path2D(t.joined))
      puffs.push(...t.loose)
    }
    if (i) pieces.push(new Path2D(neck(family[i - 1].at, b.at, b.text.size)))
  })
  pieces.forEach((d) => shape.addPath(d))
  ctx.save()
  ctx.lineJoin = lead.kind === 'shout' || lead.kind === 'radio' || lead.kind === 'caption' ? 'miter' : 'round'
  ctx.miterLimit = 6
  ctx.strokeStyle = INK
  for (const p of puffs) {
    ctx.beginPath()
    ctx.ellipse(p.c.x, p.c.y, p.rx, p.ry, 0, 0, 7)
    ctx.fillStyle = fill
    ctx.lineWidth = w
    ctx.fill()
    ctx.stroke()
  }
  if (lead.kind === 'whisper') {
    ctx.setLineDash([w * 3.2, w * 2.4])
    ctx.lineCap = 'round'
    ctx.lineWidth = w * 2
    ctx.stroke(shape)
    ctx.setLineDash([])
  } else {
    // A touch more ink on the lower right, as if a nib had been pressed there.
    ctx.save()
    ctx.translate(w * 0.42, w * 0.5)
    ctx.lineWidth = w * 1.5
    ctx.stroke(shape)
    ctx.restore()
    ctx.lineWidth = w * 1.5
    ctx.stroke(shape)
  }
  // Filled piece by piece over one shared outline, so the pieces read as a single shape.
  ctx.fillStyle = fill
  pieces.forEach((d) => ctx.fill(d))
  ctx.restore()
  for (const b of family) words(ctx, b)
}

/** Joined balloons are drawn together. */
export const families = (elements: Element[]): Element[][] => {
  const out: Element[][] = []
  for (const e of elements)
    if (e.type === 'balloon' && e.joined && out.length) out[out.length - 1].push(e)
    else out.push([e])
  return out
}

export const drawElements = (ctx: CanvasRenderingContext2D, elements: Element[], style: Style) => {
  for (const f of families(elements)) {
    const e = f[0]
    if (e.type === 'noise') {
      ctx.save()
      ctx.translate(e.at.x, e.at.y)
      ctx.rotate(e.effect.turn)
      drawNoise(ctx, e.effect)
      ctx.restore()
    } else drawBalloons(ctx, f as Balloon[], style)
  }
}
