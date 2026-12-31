// The first panel: an ordinary night, a lamp that bursts on, and a word that rides on its light.
import gsap from 'gsap'
import { lit } from '../comic/title'
import { all, one, pictures, pointing, quiet, sized } from '../ui/env'

export const hero = async (arrive: () => void) => {
  const el = one('.hero'),
    $ = <T extends Element = HTMLElement>(s: string) => one<T>(s, el)
  const comic = $('.scene.comic'),
    stage = $('.stage'),
    beam = $('.beam'),
    cone = $<SVGSVGElement>('.cone'),
    flown = $('.flown'),
    lamp = $('.lamp'),
    light = { open: 180, half: 12 }

  /** Bends the word into the light, for the size the panel has now. */
  const set = () => {
    const s = stage.getBoundingClientRect(),
      l = lamp.getBoundingClientRect(),
      at = { x: l.x - s.x, y: l.y - s.y }
    const narrow = s.width < 620,
      far = at.x - Math.max(14, s.width * 0.028)
    const top = narrow ? -0.12 : -0.1,
      bottom = narrow ? 0.72 : Math.max(0.2, Math.min(0.29, (s.height * 0.51 - at.y) / (at.x - s.height * 0.26)))
    const { letters } = lit('SUDdENLY', { lamp: at, far, top, bottom, air: 0.055, stretch: narrow ? 0.5 : 1.12 })
    const reach = at.x * 1.3,
      wide = (s.width - at.x) * 1.5,
      edge = Math.max(3, s.width * 0.0032),
      angle = (k: number) => (Math.atan(k) * 180) / Math.PI
    comic.style.setProperty('--axis', `${270 - (angle(top) + angle(bottom)) / 2}deg`)
    light.half = (angle(bottom) - angle(top)) / 2 + 0.4
    cone.innerHTML = `<path d="M${at.x} ${at.y}l${-reach} ${reach * top}v${reach * (bottom - top)}zM${at.x} ${at.y}l${wide} ${-wide * bottom}v${wide * (bottom - top)}z" fill="#fffbe0" stroke="#14121a" stroke-width="${edge}" stroke-linejoin="round"/>`
    flown.innerHTML = letters
      .map((d, i) => {
        const w = Math.max(3, d.size * 0.03),
          pad = w * 2 + d.size * 0.08,
          b = d.box,
          x = b.x - pad,
          y = b.y - pad,
          bw = b.w + pad * 2,
          bh = b.h + pad * 2
        return `<svg style="left:${x}px;top:${y}px;width:${bw}px;height:${bh}px;transform-origin:${at.x - x}px ${at.y - y}px" viewBox="${x} ${y} ${bw} ${bh}"><g stroke="#14121a" stroke-linejoin="round"><path d="${d.depth}" fill="#14121a" stroke-width="${w * 1.6}"/><path d="${d.face}" fill="#14121a" stroke-width="${w * 2}"/></g><clipPath id="l${i}"><path d="${d.face}"/></clipPath><path d="${d.face}" fill="#ee3524"/><path d="${d.dots}" fill="#a3122a" clip-path="url(#l${i})"/></svg>`
      })
      .join('')
  }
  set()
  sized(stage, set)

  // MARK: Photo or comic
  const buttons = all<HTMLButtonElement>('.switch button', el)
  const shine = () => {
    comic.style.setProperty('--open', `${light.open}deg`)
    const whole = light.open > 179.5
    comic.classList.toggle('whole', whole)
    el.classList.toggle('whole', whole)
  }
  const show = (as: string) => {
    buttons.forEach((b) => b.setAttribute('aria-pressed', `${b.dataset.as === as}`))
    gsap.killTweensOf(light)
    if (quiet.matches) {
      light.open = as === 'comic' ? 180 : 0
      comic.style.visibility = as === 'comic' ? '' : 'hidden'
      shine()
      return
    }
    if (as === 'comic') {
      flash()
      gsap
        .timeline()
        .to(light, { open: light.half, duration: 0.12, ease: 'none', onUpdate: shine })
        .to(light, { open: 180, duration: 0.75, ease: 'power3.inOut', onUpdate: shine })
    } else gsap.to(light, { open: 0, duration: 0.7, ease: 'power3.inOut', onUpdate: shine })
  }
  buttons.forEach((b) =>
    b.addEventListener('click', () => {
      if (b.getAttribute('aria-pressed') === 'false') show(b.dataset.as!)
    }),
  )
  $('.lamp-touch').addEventListener('click', () =>
    show(buttons[0].getAttribute('aria-pressed') === 'true' ? 'comic' : 'photo'),
  )
  const flash = () => gsap.fromTo($('.flash'), { opacity: 0.85 }, { opacity: 0, duration: 0.32, ease: 'power2.out' })

  if (quiet.matches) {
    el.classList.add('on')
    shine()
    arrive()
    return
  }

  // MARK: Arriving
  await pictures(stage)
  light.open = 0
  shine()
  el.classList.add('on')
  const copy = $('.copy'),
    says = $('.says'),
    narrator = $('.narrator'),
    letters = () => [...flown.children]
  gsap.set([copy, '.switch'], { visibility: 'hidden' })
  const t = gsap.timeline()
  t.from('.scene.photo', { opacity: 0, duration: 0.35, ease: 'none' })
    .fromTo(
      narrator,
      { visibility: 'visible', scale: 0.3, rotate: -12 },
      { scale: 1, rotate: -1.6, duration: 0.5, ease: 'back.out(2.4)' },
      0.15,
    )
    .add('burst', 1.15)
    .call(
      () => {
        flash()
      },
      undefined,
      'burst',
    )
    .to(light, { open: () => light.half, duration: 0.1, ease: 'none', onUpdate: shine }, 'burst')
    .to(
      narrator,
      {
        x: () => -narrator.offsetLeft - narrator.offsetWidth * 1.4,
        y: 90,
        rotate: -38,
        duration: 0.45,
        ease: 'power2.in',
      },
      'burst+=0.02',
    )
    .set(narrator, { visibility: 'hidden' })
    .fromTo(
      stage,
      { x: 0, y: 0 },
      { keyframes: { x: [0, -9, 7, -5, 3, 0], y: [0, 6, -5, 3, -2, 0] }, duration: 0.42, ease: 'none' },
      'burst',
    )
    .add(() => {
      gsap.fromTo(
        letters(),
        { scale: 0, rotate: 3 },
        { scale: 1, rotate: 0, duration: 0.95, ease: 'back.out(1.35)', stagger: 0.055 },
      )
    }, 'burst+=0.03')
    .to(light, { open: 180, duration: 0.95, ease: 'power3.inOut', onUpdate: shine }, 'burst+=0.5')
    .set([copy, '.switch'], { visibility: 'visible' }, 'burst+=0.8')
    .from('.hero h1 .one', { scale: 0.2, rotate: -14, opacity: 0, duration: 0.6, ease: 'back.out(2.2)' }, 'burst+=0.8')
    .from('.hero h1 .two', { scale: 0.2, rotate: 10, opacity: 0, duration: 0.6, ease: 'back.out(2.2)' }, 'burst+=0.92')
    .from(says, { scaleY: 0, transformOrigin: '50% 0', duration: 0.45, ease: 'power3.out' }, 'burst+=1.08')
    .from(says.children, { opacity: 0, duration: 0.3 }, 'burst+=1.28')
    .from(
      '.hero .actions > *',
      { scale: 0, duration: 0.7, ease: 'back.out(2)', stagger: 0.1, clearProps: 'transform' },
      'burst+=1.2',
    )
    .from('.switch', { yPercent: 180, duration: 0.6, ease: 'back.out(1.6)' }, 'burst+=1.35')
    .call(arrive, undefined, 'burst+=0.95')

  // MARK: Never quite still
  gsap.fromTo(beam, { rotate: -0.35 }, { rotate: 0.45, duration: 4.2, ease: 'sine.inOut', yoyo: true, repeat: -1 })
  for (const s of all('.scene', el)) {
    // Painted boards, pushed along a little at a time.
    gsap.fromTo(
      one('.far img', s),
      { xPercent: -0.7 },
      { xPercent: 0.7, duration: 3.4, ease: 'steps(14)', yoyo: true, repeat: -1 },
    )
    gsap.fromTo(
      one('.near img', s),
      { xPercent: 1.1, y: 0 },
      { xPercent: -1.1, y: 5, duration: 2.8, ease: 'steps(12)', yoyo: true, repeat: -1 },
    )
  }

  const eyes = all<SVGGElement>('.pupil', el).map((g, i) => ({
    x: gsap.quickTo(g, 'x', { duration: 0.28, ease: 'power3' }),
    y: gsap.quickTo(g, 'y', { duration: 0.28, ease: 'power3' }),
    c: i ? { x: 846, y: 397, r: 27 } : { x: 678, y: 402, r: 32 },
  }))
  const cat = $('.stage .scene.comic .cat')
  const look = (x: number, y: number) => {
    const b = cat.getBoundingClientRect(),
      k = b.width / 1500
    for (const e of eyes) {
      const dx = x - (b.x + e.c.x * k),
        dy = y - (b.y + e.c.y * k),
        l = Math.hypot(dx, dy) || 1,
        r = Math.min(e.c.r, l / k / 9)
      e.x((dx / l) * r)
      e.y((dy / l) * r)
    }
  }
  const depths = (
    [
      ['.sky', 5],
      ['.far', 8],
      ['.tower', 12],
      ['.beam', 14],
      ['.near', 18],
      ['.cat', 26],
    ] as const
  ).flatMap(([s, d]) =>
    all(`.scene > ${s}`, el).map((n) => ({ d, x: gsap.quickTo(n, 'x', { duration: 0.9, ease: 'power3' }) })),
  )
  if (pointing.matches)
    addEventListener(
      'pointermove',
      (e) => {
        if (scrollY > innerHeight) return
        look(e.clientX, e.clientY)
        for (const l of depths) l.x((0.5 - e.clientX / innerWidth) * l.d)
      },
      { passive: true },
    )
  // With nothing to follow, the cat looks around by itself.
  else
    gsap
      .timeline({ repeat: -1, delay: 2.6 })
      .call(() => {
        const l = lamp.getBoundingClientRect()
        look(l.x, l.y)
      })
      .call(
        () => {
          const b = copy.getBoundingClientRect()
          look(b.x + b.width / 2, b.y + b.height / 2)
        },
        undefined,
        1.9,
      )
      .call(() => look(innerWidth / 2, innerHeight * 1.2), undefined, 3.6)
      .to({}, { duration: 1.2 }, 4)

  gsap
    .timeline({ scrollTrigger: { trigger: el, start: 'top top', end: 'bottom top', scrub: true } })
    .to(all('.scene > .sky, .scene > .beam', el), { y: 90, ease: 'none' }, 0)
    .to(all('.scene > .tower', el), { y: 50, ease: 'none' }, 0)
    .to(all('.scene > .far', el), { y: 36, ease: 'none' }, 0)
    .to(all('.scene > .cat', el), { y: -46, ease: 'none' }, 0)
}
