// Buttons are speech balloons. Point at one and it starts to shout.
import gsap from 'gsap'
import { Dice, type P } from '../comic/shapes'

const N = 128,
  TAU = Math.PI * 2

/** The same number of points on a calm balloon and on a loud one, so one can turn into the other. */
const outlines = (w: number, h: number, seed: number) => {
  const dice = new Dice(seed),
    a = w / 2,
    b = h / 2,
    k = 2 / 3.4
  const rim = (t: number): P => {
    const c = Math.cos(t),
      s = Math.sin(t)
    return { x: a + a * Math.abs(c) ** k * Math.sign(c), y: b + b * Math.abs(s) ** k * Math.sign(s) }
  }
  // Evenly spaced along the outline: a parameter alone would crowd the corners.
  const fine = Array.from({ length: 1024 }, (_, i) => rim((i / 1024) * TAU)),
    run = [0]
  for (let i = 1; i <= fine.length; i++)
    run.push(run[i - 1] + Math.hypot(fine[i % 1024].x - fine[i - 1].x, fine[i % 1024].y - fine[i - 1].y))
  const at = (u: number) => {
    const goal = u * run[1024]
    let lo = 0,
      hi = 1024
    while (hi - lo > 1) {
      const m = (lo + hi) >> 1
      if (run[m] <= goal) lo = m
      else hi = m
    }
    return fine[lo % 1024]
  }
  const calm = Array.from({ length: N }, (_, i) => at(i / N))
  const spikes = Math.max(9, Math.round((w + h) / 30)),
    tips = Array.from({ length: spikes * 2 }, (_, i) => {
      const u = (i + dice.signed() * 0.2) / (spikes * 2),
        p = at((u + 1) % 1),
        out = i % 2 ? -2.5 : Math.min(h * 0.3, 17) * dice.range(0.62, 1.15),
        l = Math.hypot(p.x - a, (p.y - b) * (w / h) * 0.6) || 1
      return { u, p: { x: p.x + ((p.x - a) / l) * out * 1.15, y: p.y + (((p.y - b) * (w / h) * 0.6) / l) * out } }
    })
  const loud = Array.from({ length: N }, (_, i) => {
    const u = i / N
    let j = tips.findIndex((t) => t.u > u)
    if (j < 0) j = 0
    const q = tips[j],
      p = tips[(j + tips.length - 1) % tips.length],
      from = p.u > q.u ? p.u - 1 : p.u,
      to = q.u,
      v = u > to ? u - 1 : u,
      t = (v - from) / (to - from)
    return { x: p.p.x + (q.p.x - p.p.x) * t, y: p.p.y + (q.p.y - p.p.y) * t }
  })
  return { calm, loud }
}

export const button = (el: HTMLElement, seed = 1) => {
  const ns = 'http://www.w3.org/2000/svg',
    svg = document.createElementNS(ns, 'svg'),
    depth = document.createElementNS(ns, 'path'),
    face = document.createElementNS(ns, 'path')
  svg.setAttribute('class', 'shape')
  svg.setAttribute('aria-hidden', 'true')
  for (const p of [depth, face]) {
    p.setAttribute('stroke', 'var(--ink)')
    p.setAttribute('stroke-width', '3.5')
    p.setAttribute('stroke-linejoin', 'round')
  }
  depth.setAttribute('fill', 'var(--ink)')
  face.setAttribute('fill', 'var(--face)')
  face.style.transition = 'fill .2s'
  svg.append(depth, face)
  el.prepend(svg)
  el.classList.add('drawn')
  const state = { loud: 0, press: 0 },
    words = [...el.children].filter((c) => c !== svg) as HTMLElement[]
  let shapes = outlines(200, 56, seed)
  const draw = () => {
    const t = state.loud,
      d =
        'M' +
        shapes.calm
          .map(
            (p, i) =>
              `${(p.x + (shapes.loud[i].x - p.x) * t).toFixed(1)} ${(p.y + (shapes.loud[i].y - p.y) * t).toFixed(1)}`,
          )
          .join('L') +
        'Z',
      x = 4,
      y = 5,
      k = state.press
    depth.setAttribute('d', d)
    face.setAttribute('d', d)
    depth.setAttribute('transform', `translate(${x} ${y})`)
    face.setAttribute('transform', `translate(${x * k} ${y * k})`)
    for (const w of words) w.style.transform = `translate(${x * k}px, ${y * k}px)`
  }
  new ResizeObserver(() => {
    const { offsetWidth: w, offsetHeight: h } = el
    if (w && h) {
      svg.setAttribute('viewBox', `0 0 ${w} ${h}`)
      shapes = outlines(w, h, seed)
      draw()
    }
  }).observe(el)
  const calm = matchMedia('(prefers-reduced-motion: reduce)').matches
  const to = (loud: number) =>
    gsap.to(state, {
      loud,
      duration: calm ? 0 : loud ? 0.55 : 0.4,
      ease: loud ? 'elastic.out(1.1, 0.42)' : 'power3.out',
      onUpdate: draw,
      overwrite: 'auto',
    })
  const press = (k: number) =>
    gsap.to(state, {
      press: k,
      duration: k ? 0.07 : 0.35,
      ease: k ? 'power2.out' : 'back.out(3)',
      onUpdate: draw,
      overwrite: false,
    })
  el.addEventListener('pointerenter', (e) => {
    if (e.pointerType === 'mouse') to(1)
  })
  el.addEventListener('pointerleave', () => {
    to(0)
    press(0)
  })
  el.addEventListener('focus', () => {
    if (el.matches(':focus-visible')) to(0.7)
  })
  el.addEventListener('blur', () => to(0))
  el.addEventListener('pointerdown', () => press(1))
  addEventListener('pointerup', () => {
    if (state.press) press(0)
  })
}

export const buttons = () => document.querySelectorAll<HTMLElement>('.btn').forEach((b, i) => button(b, i * 7 + 3))
