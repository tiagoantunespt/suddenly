// Things to make, on cards that can be thrown.
import gsap from 'gsap'
import { Draggable } from 'gsap/Draggable'
import { InertiaPlugin } from 'gsap/InertiaPlugin'
import { all, one, pointing, quiet, sized } from '../ui/env'

export const ideas = () => {
  gsap.registerPlugin(Draggable, InertiaPlugin)
  const el = one('.ideas'),
    rail = one('.rail', el),
    track = one('.cards', el),
    cards = all('.card', el),
    grip = one('.grip', el),
    D = quiet.matches ? 0 : 1
  let min = 0,
    stops: number[] = []
  const measure = () => {
    const pad = parseFloat(getComputedStyle(track).paddingLeft)
    min = Math.min(0, rail.clientWidth - track.scrollWidth)
    stops = [...new Set(cards.map((c) => Math.max(min, pad - c.offsetLeft)))]
  }
  measure()
  const tilt = gsap.quickTo(cards, 'rotation', { duration: 0.5, ease: 'power3' })
  let before = 0
  const lean = () => {
    const x = gsap.getProperty(track, 'x') as number
    if (D) tilt(gsap.utils.clamp(-5, 5, (x - before) * 0.16))
    before = x
  }
  const near = (v: number) => stops.reduce((a, b) => (Math.abs(b - v) < Math.abs(a - v) ? b : a), 0)
  const [drag] = Draggable.create(track, {
    type: 'x',
    inertia: !quiet.matches,
    edgeResistance: 0.78,
    bounds: { minX: min, maxX: 0 },
    snap: { x: near },
    dragClickables: true,
    allowNativeTouchScrolling: true,
    zIndexBoost: false,
    cursor: 'grab',
    activeCursor: 'grabbing',
    onDrag: lean,
    onThrowUpdate: lean,
    onRelease: () => {
      if (D) tilt(0)
    },
    onThrowComplete: () => {
      if (D) tilt(0)
    },
    onPress: () => {
      if (grip) gsap.to(grip, { scale: 0.8, duration: 0.15, overwrite: 'auto' })
    },
  })
  sized(rail, () => {
    measure()
    drag.applyBounds({ minX: min, maxX: 0 })
    const x = gsap.getProperty(track, 'x') as number
    gsap.set(track, { x: near(x) })
  })
  const go = (by: number) => {
    const x = near(gsap.getProperty(track, 'x') as number),
      i = stops.indexOf(x),
      to = stops[Math.max(0, Math.min(stops.length - 1, i + by))]
    gsap.to(track, {
      x: to,
      duration: 0.85 * D,
      ease: 'power3.out',
      overwrite: true,
      onUpdate: lean,
      onComplete: () => {
        if (D) tilt(0)
        drag.update()
      },
    })
  }
  one('.on', el).addEventListener('click', () => go(1))
  one('.back', el).addEventListener('click', () => go(-1))
  rail.addEventListener('keydown', (e) => {
    if (e.key === 'ArrowRight') {
      go(1)
      e.preventDefault()
    } else if (e.key === 'ArrowLeft') {
      go(-1)
      e.preventDefault()
    }
  })
  // Two fingers sideways on a trackpad work as well.
  rail.addEventListener(
    'wheel',
    (e) => {
      if (Math.abs(e.deltaX) <= Math.abs(e.deltaY)) return
      e.preventDefault()
      const x = gsap.utils.clamp(min, 0, (gsap.getProperty(track, 'x') as number) - e.deltaX)
      gsap.set(track, { x })
      lean()
      drag.update()
      clearTimeout(calm)
      calm = window.setTimeout(() => {
        if (D) tilt(0)
      }, 90)
    },
    { passive: false },
  )
  let calm = 0

  if (quiet.matches) return
  gsap.from(cards, {
    yPercent: 46,
    scale: 0.72,
    rotation: (i) => (i % 2 ? 11 : -13),
    duration: 1.2,
    ease: 'back.out(1.25)',
    stagger: 0.085,
    scrollTrigger: { trigger: rail, start: 'top 82%', once: true },
  })
  if (!pointing.matches) return
  const gx = gsap.quickTo(grip, 'x', { duration: 0.35, ease: 'power3' }),
    gy = gsap.quickTo(grip, 'y', { duration: 0.35, ease: 'power3' })
  rail.addEventListener('pointermove', (e) => {
    const r = rail.getBoundingClientRect()
    gx(e.clientX - r.x + 16)
    gy(e.clientY - r.y + 18)
  })
  rail.addEventListener('pointerenter', (e) => {
    const r = rail.getBoundingClientRect()
    gsap.set(grip, { x: e.clientX - r.x + 16, y: e.clientY - r.y + 18 })
    gsap.to(grip, { scale: 1, opacity: 1, duration: 0.45, ease: 'back.out(2.4)', overwrite: 'auto' })
  })
  rail.addEventListener('pointerleave', () => {
    gsap.to(grip, { scale: 0, opacity: 0, duration: 0.2, overwrite: 'auto' })
  })
}
