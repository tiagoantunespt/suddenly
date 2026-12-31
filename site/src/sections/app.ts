// The real app, tab by tab. Each window wipes over the last one like a turned page, and a close-up lifts out of the place it shows.
import gsap from 'gsap'
import { all, one, quiet, soon } from '../ui/env'

export const app = () => {
  const el = one('.desk'),
    bar = one('.tabs', el),
    track = one('.track', el),
    tabs = all<HTMLButtonElement>('[role=tab]', track),
    views = all('.view', el),
    slide = one('.slide', track),
    D = quiet.matches ? 0 : 1
  let on = 0,
    play: gsap.core.Timeline | undefined
  const mark = (now = false) => {
    const t = tabs[on]
    gsap.to(slide, {
      x: t.offsetLeft,
      width: t.offsetWidth,
      duration: now ? 0 : 0.5 * D,
      ease: 'back.out(1.6)',
      overwrite: true,
    })
    if (bar.scrollWidth > bar.clientWidth && !now)
      bar.scrollTo({ left: t.offsetLeft - (bar.clientWidth - t.offsetWidth) / 2, behavior: D ? 'smooth' : 'auto' })
  }
  const extra = (v: HTMLElement) => one('.close, .keys', v),
    tells = (v: HTMLElement) => [...one('.tells', v).children] as HTMLElement[]
  /** From the size and place a detail has in the window to those of its close-up. */
  const lift = (v: HTMLElement) => {
    const c = extra(v),
      from = c.dataset.from
    if (!from) return { scale: 0, transformOrigin: '50% 50%' }
    const [x, y, w] = from.split(' ').map(Number),
      s = one('.window', v)
    return {
      x: x * s.offsetWidth - c.offsetLeft,
      y: y * s.offsetHeight - c.offsetTop,
      scale: (w * s.offsetWidth) / c.offsetWidth,
    }
  }
  const show = (v: HTMLElement, t: gsap.core.Timeline, at: number) =>
    t
      .from(extra(v), { ...lift(v), duration: 0.8, ease: 'back.out(1.3)', clearProps: 'transform' }, at)
      .from(
        tells(v),
        {
          scale: 0,
          rotate: (i) => (i ? 9 : -14),
          duration: 0.6,
          ease: 'back.out(1.7)',
          stagger: 0.09,
          clearProps: 'transform',
        },
        at + 0.1,
      )

  const go = async (i: number) => {
    if (i === on) return
    const from = views[on],
      to = views[i],
      way = i > on ? 1 : -1
    on = i
    tabs.forEach((t, k) => {
      t.setAttribute('aria-selected', `${k === i}`)
      t.tabIndex = k === i ? 0 : -1
    })
    mark()
    stop()
    await Promise.race([
      Promise.all(all<HTMLImageElement>('.window picture:first-child img, .close img', to).map(soon)),
      new Promise((r) => setTimeout(r, 700)),
    ])
    if (on !== i) return
    play?.progress(1)
    play = undefined
    views.forEach((v) => v.classList.toggle('on', v === to || v === from))
    if (to.classList.contains('is-reader')) rewind()
    const done = () => {
      views.forEach((v) => v.classList.toggle('on', v === to))
      gsap.set([to, from, one('.window', to), extra(from), ...tells(from)], { clearProps: 'all' })
      gut.remove()
      if (to.classList.contains('is-reader')) run()
    }
    const gut = document.createElement('i')
    gut.className = 'gut'
    if (!D) {
      done()
      return
    }
    gsap.set(from, { zIndex: 1 })
    gsap.set(to, { zIndex: 2 })
    to.append(gut)
    const w = to.offsetWidth,
      edge = (x: number) => `${x}% -5%, `,
      full = 'polygon(-9% -5%, 121% -5%, 109% 107%, -20% 107%)'
    // The edge runs slanted across the window; the gutter runs along with it.
    play = gsap
      .timeline({ onComplete: done })
      .to(
        [extra(from), ...tells(from)],
        { scale: 0, rotate: way * -7, duration: 0.2, ease: 'power2.in', stagger: 0.03 },
        0,
      )
      .fromTo(
        one('.window', to),
        {
          clipPath:
            way > 0
              ? `polygon(${edge(121)}${edge(121)}109% 107%, 109% 107%)`
              : `polygon(${edge(-9)}${edge(-9)}-20% 107%, -20% 107%)`,
        },
        { clipPath: full, duration: 0.72, ease: 'expo.inOut' },
        0.06,
      )
      .fromTo(
        gut,
        { x: way > 0 ? w * 1.1 : w * -0.2 },
        { x: way > 0 ? w * -0.2 : w * 1.1, duration: 0.72, ease: 'expo.inOut' },
        0.06,
      )
      .to(
        one('.window', from),
        { xPercent: way * -3, duration: 0.72, ease: 'expo.inOut', clearProps: 'transform' },
        0.06,
      )
    show(to, play, 0.5)
  }
  tabs.forEach((t, i) => {
    t.tabIndex = i ? -1 : 0
    t.addEventListener('click', () => void go(i))
    t.addEventListener(
      'pointerenter',
      () => {
        all<HTMLImageElement>('.window picture:first-child img, .close img', views[i]).forEach(soon)
      },
      { once: true },
    )
    t.addEventListener('keydown', (e) => {
      const k = {
        ArrowRight: (i + 1) % tabs.length,
        ArrowLeft: (i + tabs.length - 1) % tabs.length,
        Home: 0,
        End: tabs.length - 1,
      }[e.key]
      if (k === undefined) return
      e.preventDefault()
      tabs[k].focus({ preventScroll: true })
      void go(k)
    })
  })
  document.fonts.ready.then(() => mark(true))
  new ResizeObserver(() => mark(true)).observe(track)

  // MARK: Reading, one panel after the other
  const reader = one('.view.is-reader', el),
    panels = all('.screen picture', reader),
    keys = all<HTMLButtonElement>('.keycap', reader)
  let at = 0,
    next: gsap.core.Tween | undefined
  const stop = () => {
    next?.kill()
    next = undefined
  }
  const put = (i: number, by: number) => {
    const old = panels[at]
    at = i
    keys[0].setAttribute('aria-disabled', `${at === 0}`)
    keys[1].setAttribute('aria-disabled', `${at === panels.length - 1}`)
    panels.forEach((p, k) => {
      p.classList.toggle('on', k === at)
      one('img', p).toggleAttribute('inert', k !== at)
    })
    if (!D || !by || old === panels[at]) return
    gsap.fromTo(
      old,
      { opacity: 1, xPercent: 0 },
      { opacity: 0, xPercent: -16 * by, duration: 0.5, ease: 'power3.out', clearProps: 'all', overwrite: true },
    )
    gsap.fromTo(
      panels[at],
      { opacity: 0, xPercent: 16 * by, scale: 0.92 },
      { opacity: 1, xPercent: 0, scale: 1, duration: 0.5, ease: 'power3.out', clearProps: 'all', overwrite: true },
    )
  }
  const turn = async (by: number) => {
    const i = at + by
    if (i < 0 || i >= panels.length) return
    const k = keys[by > 0 ? 1 : 0]
    k.classList.add('down')
    setTimeout(() => k.classList.remove('down'), 140)
    await soon(one<HTMLImageElement>('img', panels[i]))
    if (i === at + by) put(i, by)
  }
  const rewind = () => put(0, 0),
    run = () => {
      panels.forEach((p) => void soon(one<HTMLImageElement>('img', p)))
      if (D)
        next = gsap.delayedCall(1.5, () => {
          void turn(1)
          if (at < panels.length - 2)
            next = gsap.delayedCall(1.7, function again() {
              void turn(1)
              if (at < panels.length - 2) next = gsap.delayedCall(1.7, again)
            })
        })
    }
  keys.forEach((k) => {
    k.addEventListener('click', () => {
      stop()
      void turn(Number(k.dataset.by))
    })
    k.addEventListener('keydown', (e) => {
      const by = { ArrowRight: 1, ArrowLeft: -1 }[e.key]
      if (by) {
        e.preventDefault()
        stop()
        void turn(by)
      }
    })
  })
  put(0, 0)

  // MARK: Arriving
  if (!D) return
  const t = gsap.timeline({ scrollTrigger: { trigger: track, start: 'top 84%', once: true } })
  t.from(track, { scale: 0.6, y: 60, opacity: 0, duration: 0.7, ease: 'back.out(1.7)', clearProps: 'transform' }).from(
    tabs,
    { y: 26, opacity: 0, duration: 0.45, ease: 'back.out(2)', stagger: 0.035, clearProps: 'all' },
    0.12,
  )
  const first = gsap.timeline({ scrollTrigger: { trigger: one('.views', el), start: 'top 70%', once: true } })
  first.from(
    one('.window', views[0]),
    { y: 190, rotate: 5, scale: 0.84, duration: 1.05, ease: 'back.out(1.2)', clearProps: 'transform' },
    0,
  )
  show(views[0], first, 0.55)
}
