// The bar folds into its icon on the way down, and unfolds on the way back up.
import gsap from 'gsap'
import { all, one, quiet } from './env'

export const bar = () => {
  const el = one('.bar'),
    menu = one('nav', el),
    links = all('nav a', el),
    more = one<HTMLButtonElement>('.more', el),
    small = matchMedia('(max-width: 1140px)')
  let open = !small.matches,
    last = 0
  const d = () => (quiet.matches ? 0 : 1)
  const put = (to: boolean, now = false) => {
    if (to === open && !now) return
    open = to
    more.setAttribute('aria-expanded', `${to}`)
    one('.away', more).textContent = to ? 'Hide the menu' : 'Show the menu'
    const k = now ? 0 : d()
    // Whoever scrolls right away catches them still dropping in. That is why both ways below also bring them to their own height.
    gsap.killTweensOf([...links, more, menu])
    if (small.matches) {
      gsap.set(more, { scale: 1, y: 0, visibility: 'visible' })
      if (to)
        gsap
          .timeline()
          .set(menu, { visibility: 'visible' })
          .fromTo(
            links,
            { scale: 0.4, y: -26, opacity: 0 },
            { scale: 1, x: 0, y: 0, opacity: 1, duration: 0.45 * k, ease: 'back.out(2)', stagger: 0.045 * k },
          )
      else
        gsap
          .timeline()
          .to(links, { scale: 0.4, y: -26, opacity: 0, duration: 0.2 * k, ease: 'power2.in', stagger: -0.03 * k })
          .set(menu, { visibility: 'hidden' })
      return
    }
    const home = (i: number) => -links[i].offsetLeft - 10
    if (to)
      gsap
        .timeline()
        .to(more, { scale: 0, duration: 0.2 * k, ease: 'power2.in' })
        .set(more, { visibility: 'hidden' })
        .set(menu, { visibility: 'visible' }, 0)
        .to(
          links,
          { x: 0, y: 0, scale: 1, opacity: 1, duration: 0.7 * k, ease: 'back.out(1.4)', stagger: 0.05 * k },
          0.05 * k,
        )
    else
      gsap
        .timeline()
        .to(links, { x: home, scale: 0.5, opacity: 0, duration: 0.42 * k, ease: 'power3.in', stagger: -0.035 * k })
        .set(menu, { visibility: 'hidden' })
        .set(more, { visibility: 'visible' }, 0.3 * k)
        .to(more, { scale: 1, duration: 0.5 * k, ease: 'back.out(2.2)' }, 0.3 * k)
  }
  put(open, true)
  small.addEventListener('change', () => {
    gsap.set(links, { clearProps: 'all' })
    put(!small.matches, true)
  })
  more.addEventListener('click', () => {
    put(!open)
    if (open) links[0].focus({ preventScroll: true })
  })
  el.addEventListener('keydown', (e) => {
    if (e.key === 'Escape' && open && (small.matches || scrollY > 300)) {
      put(false)
      more.focus()
    }
  })
  links.forEach((a) =>
    a.addEventListener('click', () => {
      if (small.matches) put(false)
    }),
  )
  addEventListener(
    'scroll',
    () => {
      const y = scrollY,
        by = y - last
      last = y
      if (small.matches) {
        if (open && Math.abs(by) > 12) put(false)
        return
      }
      if (y < innerHeight * 0.5) put(true)
      else if (by > 3 && !el.matches(':hover') && !menu.contains(document.activeElement)) put(false)
      else if (by < -9) put(true)
    },
    { passive: true },
  )
  return {
    arrive: () => {
      if (d())
        gsap.fromTo(
          [one('.home', el), ...(small.matches ? [more] : links), one('.in', el), one('.get', el)],
          { y: -110 },
          { y: 0, duration: 0.8, ease: 'back.out(1.5)', stagger: 0.05, clearProps: 'transform' },
        )
    },
  }
}
