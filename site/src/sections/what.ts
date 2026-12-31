// What it is: photos in, comics out, and the window that does it.
import gsap from 'gsap'
import { all, one, quiet } from '../ui/env'

export const what = () => {
  const el = one('.what')
  if (quiet.matches) return
  const near = (trigger: Element, start: string, end?: string, scrub: number | boolean = true) =>
    end ? { trigger, start, end, scrub } : { trigger, start, once: true }
  gsap.to(one('.rays', el), { rotate: 26, ease: 'none', scrollTrigger: near(el, 'top bottom', 'bottom top') })
  gsap.from(all('.tile', el), {
    scale: 0,
    rotate: (i) => (i ? 40 : -40),
    duration: 0.9,
    ease: 'back.out(1.8)',
    stagger: 0.18,
    delay: 0.25,
    scrollTrigger: near(one('.statement', el), 'top 78%'),
  })
  // The photo turns into a drawing while it passes by.
  gsap.fromTo(
    one('.tile .inked', el),
    { clipPath: 'polygon(0% 0%, 0% 0%, -30% 100%, 0% 100%)' },
    {
      clipPath: 'polygon(0% 0%, 130% 0%, 100% 100%, 0% 100%)',
      ease: 'none',
      scrollTrigger: near(one('.tile.shot', el), 'top 62%', 'top 30%', 0.4),
    },
  )
  gsap.fromTo(
    one('.glass', el),
    { rotateX: 26, rotateZ: -3.5, y: 90, scale: 0.9 },
    {
      rotateX: 0,
      rotateZ: 0,
      y: 0,
      scale: 1,
      ease: 'none',
      transformOrigin: '50% 0',
      scrollTrigger: near(one('.real', el), 'top 98%', 'top 26%', 0.6),
    },
  )
  gsap.from(all('.note', el), {
    scale: 0,
    rotate: (i) => [-14, 10, 12][i],
    duration: 0.75,
    ease: 'back.out(2)',
    stagger: 0.16,
    scrollTrigger: near(one('.real', el), 'top 34%'),
  })
}
