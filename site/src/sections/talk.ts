// Questions, and a robot that answers them.
import gsap from 'gsap'
import { balloon } from '../ui/balloon'
import { all, one, quiet } from '../ui/env'

export const talk = () => {
  const el = one('.talk'),
    robot = one('.robot img', el),
    line = Math.max(3, Math.min(4.5, innerWidth * 0.0032))
  const hop = () => {
    if (!quiet.matches)
      gsap.fromTo(
        robot,
        { y: 0, rotate: 0 },
        {
          keyframes: { y: [0, 8, -26, 0, -7, 0], rotate: [0, 1, -5, 2, -1, 0], scaleY: [1, 0.95, 1.03, 0.97, 1, 1] },
          duration: 0.75,
          ease: 'none',
          transformOrigin: '50% 100%',
          overwrite: true,
        },
      )
  }
  all<HTMLDetailsElement>('details', el).forEach((d, i) => {
    const ask = one('summary', d),
      reply = one('.reply', d),
      p = one('p', reply)
    balloon(ask, {
      seed: i * 5 + 4,
      unit: 21,
      line,
      square: 5,
      to: (w, h) => ({ x: w + Math.min(38, innerWidth * 0.024), y: h * 0.98 }),
      bend: 0.12,
    })
    balloon(p, {
      kind: 'radio',
      seed: i * 3 + 8,
      unit: 20,
      line,
      to: (_, h) => ({ x: -Math.min(74, innerWidth * 0.045), y: Math.min(h * 0.42, 74) }),
    })
    ask.addEventListener('click', (e) => {
      hop()
      if (quiet.matches) return
      e.preventDefault()
      gsap.killTweensOf([reply, p])
      if (d.open && !d.classList.contains('going')) {
        d.classList.add('going')
        gsap.to(p, { scale: 0.3, opacity: 0, duration: 0.2, ease: 'power2.in' })
        gsap.fromTo(
          reply,
          { height: reply.offsetHeight },
          {
            height: 0,
            duration: 0.32,
            ease: 'power3.inOut',
            onComplete: () => {
              d.open = false
              d.classList.remove('going')
              gsap.set([reply, p], { clearProps: 'all' })
            },
          },
        )
        return
      }
      d.classList.remove('going')
      d.open = true
      gsap.set(reply, { height: 'auto' })
      gsap.fromTo(
        reply,
        { height: 0 },
        { height: reply.offsetHeight, duration: 0.42, ease: 'power3.out', clearProps: 'height' },
      )
      gsap.fromTo(
        p,
        { scale: 0.15, opacity: 1, rotate: -5 },
        { scale: 1, rotate: 0, duration: 0.6, ease: 'back.out(1.5)', clearProps: 'transform,opacity' },
      )
    })
  })
  if (quiet.matches) return
  gsap.from(robot, {
    scale: 0.2,
    rotate: -90,
    opacity: 0,
    duration: 1.5,
    ease: 'elastic.out(1, 0.62)',
    transformOrigin: '50% 80%',
    scrollTrigger: { trigger: el, start: 'top 55%', once: true },
  })
  gsap.from(all('details', el), {
    scale: 0.3,
    opacity: 0,
    rotate: (i) => (i % 2 ? 5 : -5),
    duration: 0.65,
    ease: 'back.out(1.7)',
    stagger: 0.08,
    clearProps: 'all',
    scrollTrigger: { trigger: one('.list', el), start: 'top 72%', once: true },
  })
}
