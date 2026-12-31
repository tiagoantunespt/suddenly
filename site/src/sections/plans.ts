// Prices, by the month or by the year.
import gsap from 'gsap'
import { all, one, quiet } from '../ui/env'

export const plans = () => {
  const el = one('.plans'),
    buttons = all<HTMLButtonElement>('.every button', el),
    slide = one('.every .slide', el),
    D = quiet.matches ? 0 : 1
  const mark = (b: HTMLElement, now = false) =>
    gsap.to(slide, {
      x: b.offsetLeft,
      width: b.offsetWidth,
      duration: now ? 0 : 0.45 * D,
      ease: 'back.out(1.5)',
      overwrite: true,
    })
  const pick = (b: HTMLButtonElement) => {
    if (b.getAttribute('aria-pressed') === 'true') return
    buttons.forEach((x) => x.setAttribute('aria-pressed', `${x === b}`))
    mark(b)
    all('[data-month]', el).forEach((n) => {
      n.textContent = n.dataset[b.dataset.every!]!
      if (D && n.tagName === 'B')
        gsap.fromTo(n, { scale: 0.7, rotate: -8 }, { scale: 1, rotate: 0, duration: 0.5, ease: 'back.out(2.4)' })
    })
  }
  buttons.forEach((b) => b.addEventListener('click', () => pick(b)))
  const on = () => mark(buttons.find((b) => b.getAttribute('aria-pressed') === 'true')!, true)
  document.fonts.ready.then(on)
  new ResizeObserver(on).observe(one('.every', el))
}
