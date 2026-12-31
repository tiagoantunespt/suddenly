// Noises on the move: the page’s own scrolling pushes them along, and they roll to a stop by themselves.
import gsap from 'gsap'
import { effect, noisePicture } from '../comic/noise'
import { all, quiet, sized } from '../ui/env'

const lanes = [
  ['WHOOSH', 'KLANG!', 'ZZZAP', 'SPLASH', 'BOOM!', 'DING', 'THOOM', 'KAPOW!', 'zzz'],
  ['CRASH!', 'PLOP', 'GRRR', 'VROOM', 'SMACK!', 'CRACKLE', 'HONK', 'FWIP', 'KABOOM!'],
]
/** Paper and dots behind each noise, picked so its own colors stand out. */
const papers = [
  ['#ffd62e', '#f7a52b'],
  ['#17a9e1', '#0f7fc0'],
  ['#e5247f', '#b3125f'],
  ['#fffbe0', '#ffdf7e'],
  ['#3daf4a', '#2a8a3a'],
  ['#5b3fa0', '#40297d'],
  ['#f7892b', '#ee3524'],
  ['#1c2b5e', '#14121a'],
]
const wants: Record<string, number> = {
  WHOOSH: 6,
  'KLANG!': 1,
  ZZZAP: 5,
  SPLASH: 0,
  'BOOM!': 3,
  DING: 2,
  THOOM: 4,
  'KAPOW!': 7,
  zzz: 3,
  'CRASH!': 1,
  PLOP: 6,
  GRRR: 0,
  VROOM: 2,
  'SMACK!': 4,
  CRACKLE: 7,
  HONK: 5,
  FWIP: 1,
  'KABOOM!': 3,
}

export const loud = (el: HTMLElement) => {
  type Bang = { el: HTMLElement; x: number; w: number }
  const rows: { bangs: Bang[]; run: number; way: number; at: number }[] = []
  const build = () => {
    rows.length = 0
    all('.lane', el).forEach((lane, r) => {
      const tall = lane.clientHeight,
        k = Math.min(52, Math.max(26, innerWidth * 0.032)),
        gap = Math.min(18, Math.max(9, innerWidth * 0.0115)),
        dpr = Math.min(devicePixelRatio, 2)
      const bangs: Bang[] = []
      let x = 0
      lane.replaceChildren()
      for (const word of lanes[r]) {
        const e = effect(word),
          n0 = noisePicture({ ...e, size: 40 }, 0.1),
          size = Math.min(62, (40 * tall * 0.7) / n0.h) * (tall / 236) ** 0.15,
          f = size / 64,
          n = noisePicture({ ...e, size, line: e.line * Math.max(0.6, f), depth: e.depth * f }, dpr)
        const tile = document.createElement('div'),
          paper = document.createElement('i'),
          w = Math.round(n.w + k * 2 + tall * 0.24),
          [c, t] = papers[wants[word] ?? 0]
        tile.className = 'bang'
        tile.style.width = `${w}px`
        paper.style.setProperty('--c', c)
        paper.style.setProperty('--t', t)
        n.canvas.style.width = `${n.w}px`
        n.canvas.style.height = `${n.h}px`
        tile.append(paper, n.canvas)
        lane.append(tile)
        bangs.push({ el: tile, x, w })
        x += w - k + gap
        if (!quiet.matches)
          tile.addEventListener('pointerenter', () => {
            gsap.fromTo(
              n.canvas,
              { scale: 1.32, rotate: Math.random() * 20 - 10 },
              { scale: 1, rotate: 0, duration: 0.9, ease: 'elastic.out(1.1, 0.4)', overwrite: true },
            )
          })
      }
      rows.push({ bangs, run: x, way: r ? 1 : -1, at: r ? 300 : 90 })
    })
    place()
  }
  const place = () => {
    for (const r of rows)
      for (const b of r.bangs) {
        let x = (((b.x + r.at) % r.run) + r.run) % r.run
        if (x > r.run - b.w) x -= r.run
        b.el.style.transform = `translate3d(${x.toFixed(1)}px,0,0)`
      }
  }
  build()
  let width = el.clientWidth
  sized(el, () => {
    if (el.clientWidth !== width) {
      width = el.clientWidth
      build()
    }
  })
  if (quiet.matches) return
  let push = 3.4,
    last = scrollY,
    seen = false
  new IntersectionObserver((e) => {
    seen = e[0].isIntersecting
    if (seen) push = Math.max(push, 3.4)
  }).observe(el)
  gsap.ticker.add((_, dt) => {
    const by = scrollY - last
    last = scrollY
    if (!seen) return
    push = Math.min(60, push + Math.abs(by) * 0.055)
    push *= Math.exp(-dt / 1050)
    if (push < 0.02) return
    const down = by === 0 ? 0 : Math.sign(by)
    if (down) for (const [i, r] of rows.entries()) r.way = (i ? 1 : -1) * down
    for (const r of rows) r.at += (r.way * push * dt) / 16.7
    place()
  })
}
