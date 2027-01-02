import gsap from 'gsap'
import { ScrollTrigger } from 'gsap/ScrollTrigger'
import Lenis from 'lenis'
import { downloaded, look } from '../../web/src/lib/pulse'
import { links } from './links'
import { app } from './sections/app'
import { film } from './sections/film'
import { five } from './sections/five'
import { hero } from './sections/hero'
import { ideas } from './sections/ideas'
import { plans } from './sections/plans'
import { share } from './sections/share'
import { what } from './sections/what'
import { bar } from './ui/bar'
import { buttons } from './ui/button'
import { near, one, quiet } from './ui/env'
import { headings } from './ui/letters'
import { phone } from './ui/phone'

gsap.registerPlugin(ScrollTrigger)
if (!quiet.matches) {
  const lenis = new Lenis({ lerp: 0.12, anchors: { offset: 0 } })
  lenis.on('scroll', ScrollTrigger.update)
  gsap.ticker.add((t) => lenis.raf(t * 1000))
  gsap.ticker.lagSmoothing(0)
}
for (const a of document.querySelectorAll<HTMLAnchorElement>('[data-link]')) {
  const to = links[a.dataset.link as keyof typeof links]
  a.hidden = !to
  if (to) a.href = to
}
const getting = document.querySelectorAll<HTMLAnchorElement>('[data-link=download]'),
  onPhone = phone(getting, document.querySelectorAll<HTMLElement>('.grab .fine'))
buttons()
headings()
const top = bar()
document.documentElement.classList.add('arriving')
void hero(() => {
  document.documentElement.classList.remove('arriving')
  top.arrive()
})
what()
five()
ideas()
app()
share()
plans()
film()
near(one('.loud'), async () => (await import('./sections/loud')).loud(one('.loud')))
near(one('.books'), async () => (await import('./sections/books')).books())
near(one('.ask'), async () => (await import('./sections/ask')).ask())
near(one('.talk'), async () => (await import('./sections/talk')).talk())
near(one('.grab'), async () => (await import('./sections/last')).last())
near(one('.make'), async () => (await import('./sections/make')).make(one('.make')))
// Vite alone has nobody to tell.
if (!import.meta.env.DEV) {
  look('/')
  if (!onPhone) for (const a of getting) a.addEventListener('click', downloaded)
}
if (import.meta.env.DEV) {
  // ?slow=0.2 plays everything in slow motion, to look at it.
  const slow = Number(new URLSearchParams(location.search).get('slow'))
  if (slow) gsap.globalTimeline.timeScale(slow)
  Object.assign(window, {
    gsap,
    ScrollTrigger,
    toEl: (q: string, k = 0) =>
      window.scrollTo({ top: scrollY + one(q).getBoundingClientRect().top - innerHeight * k, behavior: 'instant' }),
  })
}
