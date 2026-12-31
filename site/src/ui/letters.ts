// Headings are lettered while you look: one letter after the other lands on the page.
import gsap from 'gsap'
import { SplitText } from 'gsap/SplitText'
import { all, quiet } from './env'

gsap.registerPlugin(SplitText)

/** Lands the letters of `el`. Give it `trigger` to wait until that is on the screen. */
export const land = (
  el: HTMLElement,
  { trigger = el, start = 'top 84%', delay = 0 }: { trigger?: Element; start?: string; delay?: number } = {},
) => {
  const split = SplitText.create(el, { type: 'words,chars', charsClass: 'letter', wordsClass: 'word', aria: 'auto' })
  return gsap.from(split.chars, {
    scale: 0,
    rotate: (i) => (i % 2 ? 24 : -20),
    yPercent: 34,
    duration: 0.62,
    ease: 'back.out(2)',
    stagger: 0.021,
    delay,
    scrollTrigger: { trigger, start, once: true },
    onComplete: () => split.revert(),
  })
}

export const headings = () => {
  if (!quiet.matches)
    document.fonts.ready.then(() =>
      all('[data-letters]').forEach((el, i) => land(el, { delay: el.closest('.row') ? (i % 2) * 0.16 : 0 })),
    )
}
