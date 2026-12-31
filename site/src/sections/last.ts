// The end of the page: the app’s name, slammed down letter by letter, and one more panel with the two of them.
import gsap from 'gsap'
import { letters, type Effect } from '../comic/noise'
import { body, tail, trace } from '../comic/shapes'
import { balloon } from '../ui/balloon'
import { all, one, quiet } from '../ui/env'

export const last = () => {
  const el = one('.grab'),
    sign = one('.sign-off', el),
    ink = '#14121a'
  const name: Effect = {
    text: 'SUDDENLY',
    size: 100,
    turn: 0,
    shape: 'bulge',
    amount: 0.32,
    top: '#ee3524',
    bottom: '#ee3524',
    outline: ink,
    line: 5,
    halo: null,
    depth: 12,
    burst: null,
    seed: 7,
  }
  const art = letters(name),
    b = art.box,
    w = b.w * 1.3,
    h = b.h * 1.62,
    c = { x: 0, y: 0 }
  const shape = body('shout', c, w, h, 9, 44),
    t = tail('shout', c, w, h, { x: -w * 0.42, y: h * 0.86 }, 44, 0.12).joined
  const steps = [12, 10, 8, 6, 4, 2, 0],
    drawn = art.ends.map((end, i) =>
      art.rings
        .slice(i ? art.ends[i - 1] : 0, end)
        .map((r) => trace(r))
        .join(''),
    )
  sign.innerHTML = `<svg viewBox="${-w * 0.63} ${-h * 0.8} ${w * 1.26} ${h * 1.68}"><g class="star"><g fill="${ink}" stroke="${ink}" stroke-width="13" stroke-linejoin="miter"><path d="${shape}${t}" transform="translate(9 11)"/><path d="${shape}${t}"/></g><g fill="#fff"><path d="${shape}"/><path d="${t}"/></g></g><g transform="rotate(-4)">${drawn.map((d) => `<g class="ch"><g fill="${ink}" stroke="${ink}" stroke-width="10" stroke-linejoin="round">${steps.map((k) => `<path d="${d}" transform="translate(${k * 0.8} ${k * 0.75})"/>`).join('')}</g><path d="${d}" fill="${name.top}"/></g>`).join('')}</g></svg>`

  const end = one('.end'),
    robot = one('.says.robot', end),
    cat = one('.says.cat', end),
    line = () => Math.max(2.6, Math.min(5, innerWidth * 0.0032))
  // The tails end at their mouths, wherever the panel’s size puts them.
  const mouth = (of: HTMLElement, x: number, y: number) => () => {
    const w = end.offsetWidth,
      h = end.offsetHeight,
      k = Math.max(w / 1920, h / 1080),
      small = innerWidth <= 760
    return {
      x: (w - 1920 * k) * (small ? 0.46 : 0.5) + x * k - of.offsetLeft,
      y: (h - 1080 * k) * (small ? 1 : 0.78) + y * k - of.offsetTop,
    }
  }
  const draw = [
    balloon(robot, { kind: 'radio', unit: 26, line: line(), seed: 5, to: mouth(robot, 672, 430) }),
    balloon(cat, { unit: 26, line: line(), seed: 12, bend: 0.3, to: mouth(cat, 1395, 610) }),
  ]
  new ResizeObserver(() => draw.forEach((d) => d())).observe(end)

  if (quiet.matches) return
  const near = (trigger: Element, start: string) => ({ trigger, start, once: true })
  gsap.to(one('.rays', el), {
    rotate: -24,
    ease: 'none',
    scrollTrigger: { trigger: el, start: 'top bottom', end: 'bottom top', scrub: true },
  })
  gsap
    .timeline({ scrollTrigger: near(sign, 'top 62%') })
    .from(one('.star', sign), { scale: 0, rotate: -16, svgOrigin: '0 0', duration: 0.7, ease: 'back.out(1.9)' })
    .from(
      all('.ch', sign),
      { scale: 3.6, opacity: 0, rotate: (i) => (i % 2 ? 24 : -24), duration: 0.34, ease: 'power3.in', stagger: 0.065 },
      0.3,
    )
    .fromTo(
      sign,
      { x: 0, y: 0 },
      { keyframes: { x: [0, -7, 6, -4, 2, 0], y: [0, 6, -4, 3, -1, 0] }, duration: 0.4, ease: 'none' },
      1.08,
    )
    .from(
      all('.tags li', el),
      {
        scale: 0,
        rotate: (i) => [-30, 24, -20][i],
        duration: 0.6,
        ease: 'back.out(2)',
        stagger: 0.1,
        clearProps: 'transform',
      },
      1.1,
    )
    .from(
      all('.actions .btn', el),
      { scale: 0, duration: 0.8, ease: 'back.out(1.9)', stagger: 0.1, clearProps: 'transform' },
      1.3,
    )
    .from(
      all('.inside > picture', el),
      {
        scale: 0.2,
        opacity: 0,
        rotate: (i) => (i ? 90 : -90),
        duration: 1.6,
        ease: 'elastic.out(1, 0.6)',
        stagger: 0.1,
        transformOrigin: '50% 80%',
        clearProps: 'transform,opacity',
      },
      0.7,
    )
  gsap
    .timeline({ scrollTrigger: near(end, 'top 55%') })
    .from(
      robot,
      { scale: 0, transformOrigin: '-10% 90%', duration: 0.6, ease: 'back.out(2)', clearProps: 'transform' },
      0.25,
    )
    .from(
      cat,
      { scale: 0, transformOrigin: '-10% 100%', duration: 0.6, ease: 'back.out(2)', clearProps: 'transform' },
      1.15,
    )
}
