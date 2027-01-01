// Books: a comic page that turns over into a storybook page, and a cover that folds around as many pages as there are.
import gsap from 'gsap'
import { ScrollTrigger } from 'gsap/ScrollTrigger'
import { either } from '../ui/either'
import { one, pictures, quiet } from '../ui/env'

/** How thick a page is on cream paper, in inches. The measure is Amazon's. */
const PAGE = 0.0025
/** How far the book is turned when nobody has touched it: its front, and enough of its spine. */
const REST = -56

/** The app's rule for the words on a spine, in points: no larger than the height of the book allows, and never around the corner. */
const words = (pages: number) => {
  const spine = pages * PAGE * 72
  return pages < 79 ? 0 : Math.min(1, (spine * 0.44) / 9.6, (spine - 9) / 9.9)
}

export const books = () => {
  const el = one('.books'),
    tale = one('.tale', el),
    tome = one('.tome', el),
    plinth = tome.parentElement!,
    slider = one<HTMLInputElement>('input', el),
    says = one('output', el),
    D = quiet.matches ? 0 : 1
  const now = { fold: 1, turn: REST, pages: Number(slider.value) }

  const draw = () => {
    const k = words(now.pages)
    tome.style.setProperty('--fold', now.fold.toFixed(4))
    tome.style.setProperty('--turn', now.turn.toFixed(2))
    tome.style.setProperty('--spine', (now.pages * PAGE).toFixed(4))
    tome.style.setProperty('--title', k.toFixed(3))
    // Whoever wrote it is never smaller than five points.
    tome.style.setProperty('--name', (k && Math.max(k, 0.72)).toFixed(3))
  }
  const tell = (pages: number) => {
    const spine = `${Number((pages * PAGE).toFixed(3))} inches`
    says.innerHTML = `<b>${pages} pages</b> make a spine of ${spine}${pages < 79 ? ', too thin for words' : ''}.`
    slider.setAttribute('aria-valuetext', `${pages} pages, a spine of ${spine}`)
  }
  const go = (to: gsap.TweenVars, time: number, more: gsap.TweenVars = {}) =>
    gsap.to(now, { ...to, duration: time * D, ease: 'power3.inOut', onUpdate: draw, ...more })

  const turn = either(one('.every', tale), (b) => tale.classList.toggle('as-comic', b.dataset.as === 'comic'))
  either(one('.every', plinth.parentElement!), (b) => {
    const isFlat = b.dataset.as === 'file'
    plinth.classList.toggle('flat', isFlat)
    gsap.killTweensOf(now, 'fold,turn')
    go(isFlat ? { fold: 0, turn: 0 } : { fold: 1, turn: REST }, 1.2)
  })
  slider.addEventListener('input', () => {
    const pages = Number(slider.value)
    tell(pages)
    gsap.killTweensOf(now, 'pages')
    go({ pages }, 0.35, { ease: 'power3.out' })
  })

  // MARK: By hand
  let from: { x: number; turn: number } | null = null
  plinth.addEventListener('pointerdown', (e) => {
    if (plinth.classList.contains('flat') || e.button) return
    gsap.killTweensOf(now, 'turn')
    from = { x: e.clientX, turn: now.turn }
    plinth.setPointerCapture(e.pointerId)
  })
  plinth.addEventListener('pointermove', (e) => {
    if (!from) return
    now.turn = from.turn + (e.clientX - from.x) * 0.45
    draw()
  })
  for (const over of ['pointerup', 'pointercancel']) plinth.addEventListener(over, () => (from = null))

  // Once, for whoever comes by: the page turns over, and the cover folds itself around a book that gets thicker.
  if (!D) return draw()
  const there = pictures(el, 4)
  const button = (box: Element, as: string) => one<HTMLButtonElement>(`[data-as=${as}]`, box)
  turn(button(tale, 'comic'))
  Object.assign(now, { fold: 0, turn: 0, pages: 24 })
  draw()
  const seen = (trigger: Element, go: () => void) =>
    ScrollTrigger.create({ trigger, start: 'top 62%', once: true, onEnter: () => void there.then(go) })
  seen(one('.flip', tale), () => gsap.delayedCall(0.6, () => turn(button(tale, 'story'))))
  seen(plinth, () => {
    // Unless somebody was faster and wants to see it flat.
    const isFlat = plinth.classList.contains('flat')
    if (!isFlat) go({ fold: 1, turn: REST }, 1.5, { delay: 0.7 })
    go({ pages: () => Number(slider.value) }, 1.4, { delay: isFlat ? 0 : 1.7, ease: 'power2.inOut' })
  })
}
