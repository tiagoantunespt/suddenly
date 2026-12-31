// One photo, five looks. Point at a slice and it opens; the picture underneath never moves.
import gsap from 'gsap'
import { ScrollTrigger } from 'gsap/ScrollTrigger'
import { all, near, one, pictures, quiet } from '../ui/env'

const LEAN = 3.4,
  rest = [-10, 30, 43, 57, 70, 110]

export const five = () => {
  const el = one('.five'),
    strip = one('.strip', el),
    cuts = all('.cut', strip),
    names = all<HTMLButtonElement>('.names button', el),
    now = [...rest]
  let open = -1
  const show = () => {
    cuts.forEach((c, i) => {
      c.style.setProperty('--e0', `${now[i]}`)
      c.style.setProperty('--e1', `${now[i + 1]}`)
    })
    names.forEach((n, i) => {
      const a = Math.max(0, now[i]),
        b = Math.min(100, now[i + 1])
      n.style.setProperty('--x', `${(a + b) / 2 - LEAN * 0.82}`)
    })
  }
  const to = (i: number) => {
    if (i === open) return
    open = i
    names.forEach((n, k) => n.setAttribute('aria-pressed', `${k === i}`))
    const wide = innerWidth < 760 ? 52 : 48,
      thin = (100 - wide) / 4,
      goal = i < 0 ? rest : [-10, ...cuts.slice(0, -1).map((_, k) => (k + 1) * thin + (k >= i ? wide - thin : 0)), 110]
    gsap.to(now, {
      endArray: goal,
      duration: quiet.matches ? 0 : 0.85,
      ease: 'power4.out',
      onUpdate: show,
      overwrite: true,
    })
  }
  const under = (e: PointerEvent) => {
    const r = strip.getBoundingClientRect(),
      v = (e.clientY - r.y) / r.height,
      x = ((e.clientX - r.x) / r.width) * 100 - LEAN * (1 - v * 2)
    return now.findIndex((n, i) => i < 5 && x >= n && x < now[i + 1])
  }
  strip.addEventListener('pointermove', (e) => {
    if (e.pointerType === 'mouse') to(under(e))
  })
  el.addEventListener('pointerleave', (e) => {
    if (e.pointerType === 'mouse' && !names.includes(document.activeElement as HTMLButtonElement)) to(-1)
  })
  strip.addEventListener('click', (e) => to(under(e as PointerEvent)))
  names.forEach((n, i) => {
    n.addEventListener('click', () => to(i))
    n.addEventListener('focus', () => {
      if (n.matches(':focus-visible')) to(i)
    })
    n.addEventListener('pointerenter', (e) => {
      if (e.pointerType === 'mouse') to(i)
    })
  })
  show()
  if (quiet.matches) return
  const t = gsap.timeline({ paused: true })
  let ready: Promise<unknown> = Promise.resolve()
  near(el, () => {
    ready = pictures(strip)
  })
  ScrollTrigger.create({ trigger: el, start: 'top 62%', once: true, onEnter: () => void ready.then(() => t.play()) })
  t.from(cuts, { yPercent: (i) => (i % 2 ? -104 : 104), duration: 1.15, ease: 'expo.out', stagger: 0.075 })
    .from(
      all('.signs span', el),
      { scale: 0, rotate: (i) => (i ? 16 : -18), duration: 0.75, ease: 'back.out(1.9)', stagger: 0.12 },
      0.5,
    )
    .from(names, { scale: 0, duration: 0.6, ease: 'back.out(2.2)', stagger: 0.05, clearProps: 'transform' }, 0.75)
    .from(one('.before', el), { scale: 0.2, rotate: 60, opacity: 0, duration: 0.9, ease: 'back.out(1.7)' }, 0.8)
}
