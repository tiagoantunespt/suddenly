// Prices, by the month or by the year.
import gsap from 'gsap'
import { either } from '../ui/either'
import { all, one, quiet } from '../ui/env'

export const plans = () => {
  const el = one('.plans')
  either(one('.every', el), (b) =>
    all('[data-month]', el).forEach((n) => {
      n.textContent = n.dataset[b.dataset.every!]!
      if (!quiet.matches && n.tagName === 'B')
        gsap.fromTo(n, { scale: 0.7, rotate: -8 }, { scale: 1, rotate: 0, duration: 0.5, ease: 'back.out(2.4)' })
    }),
  )
}
