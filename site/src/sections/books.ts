// Books: a cover that folds around as many pages as there are, and gets another picture when somebody picks one. A page that has found its picture, and one that turns over into a storybook.
import gsap from 'gsap'
import { ScrollTrigger } from 'gsap/ScrollTrigger'
import { either } from '../ui/either'
import { all, one, pictures, quiet, soon } from '../ui/env'

/** How thick a page is, in inches, on cream paper and on the paper for color. The measures are Amazon's. */
const CREAM = 0.0025,
  COLOR = 0.002347
interface Cover {
  /** Its front, in inches. */
  w: number
  h: number
  pages: number
  page: number
  /** What the spine is printed in. */
  ink: string
  /** How large the title on the spine gets, in points. */
  title: number
}
/** As the app made them: site/art/covers.mjs. */
const covers: Record<string, Cover> = {
  night: { w: 5.5, h: 8.5, pages: 354, page: CREAM, ink: '#071329', title: 20.8 },
  cat: { w: 5, h: 8, pages: 212, page: CREAM, ink: '#0d0c12', title: 19.6 },
  tom: { w: 4.48, h: 6.719, pages: 290, page: CREAM, ink: '#243f5d', title: 9.6 },
  moon: { w: 8.5, h: 8.5, pages: 32, page: COLOR, ink: '#494b7c', title: 20.8 },
}
/** How far the book is turned when nobody has touched it: its front, and enough of its spine. */
const REST = -56

/** The app's rule for the words on a spine, in points: no larger than the height of the book allows, and never around the corner. */
const words = (c: Cover, pages: number) => {
  const spine = pages * c.page * 72
  return pages < 80 ? 0 : Math.min(1, (spine * 0.44) / c.title, (spine - 9) / (c.title * 1.03))
}

export const books = () => {
  const el = one('.books'),
    tale = one('.tale', el),
    spread = one('.spread', el),
    tome = one('.tome', el),
    plinth = tome.parentElement!,
    slider = one<HTMLInputElement>('input', el),
    says = one('output', el),
    D = quiet.matches ? 0 : 1
  let cover = covers.night
  const now = { fold: 1, turn: REST, pages: cover.pages }

  const draw = () => {
    const k = words(cover, now.pages),
      set = (name: string, v: number) => tome.style.setProperty(name, v.toFixed(4))
    set('--fold', now.fold)
    set('--turn', now.turn)
    set('--spine', now.pages * cover.page)
    set('--title', k)
    // Whoever wrote it is never smaller than five points.
    set('--name', k && Math.max(k, 5 / (0.72 * cover.title)))
  }
  const tell = (pages: number, c: Cover) => {
    const spine = `${Number((pages * c.page).toFixed(3))} inches`
    says.innerHTML = `<b>${pages} pages</b> make a spine of ${spine}${words(c, pages) ? '' : ', too thin for words'}.`
    slider.setAttribute('aria-valuetext', `${pages} pages, a spine of ${spine}`)
  }
  const go = (to: gsap.TweenVars, time: number, more: gsap.TweenVars = {}) =>
    gsap.to(now, { ...to, duration: time * D, ease: 'power3.inOut', onUpdate: draw, ...more })
  const isFlat = () => plinth.classList.contains('flat')
  // Somebody has touched it, so it doesn't have to show what it can do anymore.
  let touched = false
  /** A cover that has been picked and isn't on the book yet. */
  let waiting: (() => void) | undefined

  const turn = either(one('.every', tale), (b) => tale.classList.toggle('as-comic', b.dataset.as === 'comic'))
  either(one('.dials .every', el), (b) => {
    const flat = b.dataset.as === 'file'
    touched = true
    plinth.classList.toggle('flat', flat)
    gsap.killTweensOf(now, 'fold,turn')
    waiting?.()
    go(flat ? { fold: 0, turn: 0 } : { fold: 1, turn: REST }, 1.2)
  })
  slider.addEventListener('input', () => {
    const pages = Number(slider.value)
    tell(pages, cover)
    gsap.killTweensOf(now, 'pages')
    go({ pages }, 0.35, { ease: 'power3.out' })
  })

  // MARK: Another picture on it
  /** The pictures of a cover, ready to be shown. */
  const ready = async (name: string) => {
    const next = all('picture', tome).map((p) => p.cloneNode(true) as HTMLElement)
    for (const e of next.flatMap((p) => all('source, img', p)))
      for (const a of ['srcset', 'src']) {
        const was = e.getAttribute(a)
        // Without what comes before the folder: a build writes that in its own way.
        if (was) e.setAttribute(a, was.replace(/books\/[a-z]+-/g, `books/${name}-`))
      }
    await Promise.all(next.map((p) => soon(one<HTMLImageElement>('img', p))))
    return next
  }
  const choices = all<HTMLButtonElement>('[data-cover]', el),
    about = all('[data-of]', el)
  let picked = 'night'
  const pick = async (b: HTMLButtonElement) => {
    const name = b.dataset.cover!,
      c = covers[name]
    if (name === picked) return
    picked = name
    for (const x of choices) x.setAttribute('aria-pressed', `${x === b}`)
    for (const p of about) p.classList.toggle('on', p.dataset.of === name)
    const next = await ready(name)
    // Somebody was faster, and wants yet another one.
    if (picked !== name) return
    touched = true
    waiting = () => {
      waiting = undefined
      all('picture', tome).forEach((p, i) => p.replaceWith(next[i]))
      cover = c
      tome.style.setProperty('--w', `${c.w}`)
      tome.style.setProperty('--h', `${c.h}`)
      tome.style.setProperty('--ink-of-it', c.ink)
      tome.setAttribute('aria-label', `A paperback. ${one<HTMLImageElement>('img', b).alt}`)
      draw()
    }
    slider.value = `${c.pages}`
    tell(c.pages, c)
    gsap.killTweensOf(now)
    if (!D || isFlat()) {
      waiting()
      go({ pages: c.pages }, 0.5)
      return
    }
    // Once around. The cover changes while nothing but the edges of the pages faces us.
    now.turn -= 360 * Math.round(now.turn / 360)
    go({ fold: 1, pages: c.pages }, 1.2)
    go({ turn: REST - 360 }, 1.25, {
      ease: 'power2.inOut',
      onUpdate: () => {
        if (now.turn < -180) waiting?.()
        draw()
      },
      onComplete: () => {
        now.turn = REST
      },
    })
  }
  for (const b of choices) b.addEventListener('click', () => void pick(b))

  // MARK: By hand
  let from: { x: number; turn: number } | null = null
  plinth.addEventListener('pointerdown', (e) => {
    if (isFlat() || e.button) return
    touched = true
    gsap.killTweensOf(now, 'turn')
    waiting?.()
    from = { x: e.clientX, turn: now.turn }
    plinth.setPointerCapture(e.pointerId)
  })
  plinth.addEventListener('pointermove', (e) => {
    if (!from) return
    now.turn = from.turn + (e.clientX - from.x) * 0.45
    draw()
  })
  for (const over of ['pointerup', 'pointercancel']) plinth.addEventListener(over, () => (from = null))

  // Once, for whoever comes by: the cover folds itself around a book that gets thicker, a sentence becomes a picture, and a page turns over.
  if (!D) return draw()
  const there = pictures(el, 4)
  const button = (box: Element, as: string) => one<HTMLButtonElement>(`[data-as=${as}]`, box)
  turn(button(tale, 'comic'))
  spread.classList.add('unread')
  Object.assign(now, { fold: 0, turn: 0, pages: 24 })
  draw()
  const seen = (trigger: Element, go: () => void) =>
    ScrollTrigger.create({ trigger, start: 'top 62%', once: true, onEnter: () => void there.then(go) })
  seen(one('.flip', tale), () => gsap.delayedCall(0.6, () => turn(button(tale, 'story'))))
  seen(spread, () => spread.classList.remove('unread'))
  seen(plinth, () => {
    if (touched) return
    go({ fold: 1, turn: REST }, 1.5, { delay: 0.7 })
    go({ pages: () => Number(slider.value) }, 1.4, { delay: 1.7, ease: 'power2.inOut' })
  })
}
