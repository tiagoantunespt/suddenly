// The first panel: an ordinary night, a lamp that bursts on, and a word that rides on its light.
import gsap from 'gsap'
import { lit } from '../comic/title'
import { all, one, pictures, pointing, quiet, sized } from '../ui/env'

type As = 'photo' | 'comic' | 'book'

/** What the first panel says, to somebody with photos and to somebody who wrote a book. */
const words = {
  comic: {
    one: 'your photos',
    two: 'are a comic.',
    says: 'A comic maker for the Mac. Drop in pictures, type what everyone says, and Suddenly does the inking and the lettering.',
    more: 'Watch the film',
    to: '#film',
  },
  book: {
    one: 'your book',
    two: 'has a cover.',
    says: 'Wrote a book? Open its PDF, bring a picture or let AI draw one, and get a cover in the size Amazon asks for.',
    more: 'See how it works',
    to: '#books',
  },
}

export const hero = async (arrive: () => void) => {
  const el = one('.hero'),
    $ = <T extends Element = HTMLElement>(s: string) => one<T>(s, el)
  const stage = $('.stage'),
    scenes: Record<As, HTMLElement> = { photo: $('.scene.photo'), comic: $('.scene.comic'), book: $('.scene.book') },
    beams = all('.beam', el),
    cones = all<SVGSVGElement>('.cone', el),
    flowns = all('.flown', el),
    lamp = $('.lamp'),
    light = { open: 180, half: 12 }
  // What the light shows, and what it was before.
  let over: As = 'comic',
    under: As = 'photo'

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
    stage.style.setProperty('--axis', `${270 - (angle(top) + angle(bottom)) / 2}deg`)
    light.half = (angle(bottom) - angle(top)) / 2 + 0.4
    const rays = `M${at.x} ${at.y}l${-reach} ${reach * top}v${reach * (bottom - top)}zM${at.x} ${at.y}l${wide} ${-wide * bottom}v${wide * (bottom - top)}z`
    const [book, drawn] = cones
    drawn.innerHTML = `<path d="${rays}" fill="#fffbe0" stroke="#14121a" stroke-width="${edge}" stroke-linejoin="round"/>`
    // In the photo it is what it is in the toy theater: a board of cream cardboard, lit from behind.
    book.innerHTML = `<radialGradient id="warm" gradientUnits="userSpaceOnUse" cx="${at.x}" cy="${at.y}" r="${reach}"><stop offset="0" stop-color="#fff8e2"/><stop offset=".35" stop-color="#f6e3b8"/><stop offset="1" stop-color="#e6cd9c"/></radialGradient><path d="${rays}" fill="url(#warm)"/>`
    const word = letters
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
    for (const [i, f] of flowns.entries())
      f.innerHTML = i ? word : word.replaceAll('id="l', 'id="b').replaceAll('url(#l', 'url(#b')
  }
  set()
  sized(stage, set)

  // MARK: Photo, comic or book
  const buttons = all<HTMLButtonElement>('.switch [data-as]', el),
    hook = $('.hook')
  const shine = () => {
    const whole = light.open > 179.5
    for (const [as, scene] of Object.entries(scenes) as [As, HTMLElement][]) {
      const top = as === over
      scene.style.setProperty('--open', `${top ? light.open : 180}deg`)
      scene.style.zIndex = top ? '2' : '1'
      scene.style.visibility = (top ? light.open > 0 : as === under && !whole) ? '' : 'hidden'
      scene.classList.toggle('whole', !top || whole)
    }
  }
  const box = all('h1 .box', el),
    says = $('.says'),
    more = $<HTMLAnchorElement>('.actions .white')
  const write = (as: keyof typeof words) => {
    const w = words[as]
    box[0].textContent = w.one
    box[1].textContent = w.two
    says.querySelector('p')!.textContent = w.says
    more.querySelector('span')!.textContent = w.more
    more.classList.toggle('plain', as !== 'comic')
    more.href = w.to
    el.dataset.says = as
  }
  let told: keyof typeof words = 'comic',
    talk: gsap.core.Timeline | undefined
  /** The old words shrink away, and the new ones jump out. */
  const tell = (as: keyof typeof words) => {
    if (as === told) return
    told = as
    if (quiet.matches) return write(as)
    talk?.kill()
    talk = gsap
      .timeline()
      .to(box, {
        scale: 0.2,
        opacity: 0,
        rotate: (i) => (i ? 9 : -12),
        duration: 0.16,
        ease: 'power2.in',
        stagger: 0.03,
      })
      .to(says, { scaleY: 0, transformOrigin: '50% 0', duration: 0.16, ease: 'power2.in' }, 0)
      .to(more, { scale: 0, duration: 0.16, ease: 'power2.in' }, 0)
      .call(() => write(as))
      .to(box, { scale: 1, opacity: 1, rotate: 0, duration: 0.55, ease: 'back.out(2.2)', stagger: 0.1 }, '>0.12')
      .to(says, { scaleY: 1, duration: 0.4, ease: 'power3.out' }, '<0.22')
      .to(more, { scale: 1, duration: 0.55, ease: 'back.out(2)', clearProps: 'transform' }, '<0.1')
  }
  const press = (as: As) => buttons.forEach((b) => b.setAttribute('aria-pressed', `${b.dataset.as === as}`))
  const isOn = () => buttons.find((b) => b.getAttribute('aria-pressed') === 'true')!.dataset.as as As
  // What comes back when somebody turns the lamp on again.
  let last: As = 'comic'
  const show = (as: As) => {
    const was = isOn()
    if (was === as) return
    press(as)
    gsap.killTweensOf(light)
    // A photo belongs to the comic it is about to be.
    tell(as === 'book' ? 'book' : 'comic')
    if (as !== 'photo') last = as
    hook.hidden = true
    if (quiet.matches) {
      over = as
      under = 'photo'
      light.open = 180
      shine()
      return
    }
    if (as === 'photo') {
      // The lamp goes out. What was there all along is still there.
      over = was
      under = 'photo'
      gsap.to(light, { open: 0, duration: 0.7, ease: 'power3.inOut', onUpdate: shine })
      return
    }
    over = as
    under = was
    light.open = 0
    flash()
    gsap
      .timeline()
      .to(light, { open: light.half, duration: 0.12, ease: 'none', onUpdate: shine })
      .to(light, { open: 180, duration: 0.85, ease: 'power3.inOut', onUpdate: shine })
  }
  buttons.forEach((b) => b.addEventListener('click', () => show(b.dataset.as as As)))
  hook.addEventListener('click', () => show('book'))
  $('.lamp-touch').addEventListener('click', () => show(isOn() === 'photo' ? last : 'photo'))
  // Whoever comes from an article for writers sees their own case first.
  if (location.hash === '#writers') {
    over = last = told = 'book'
    press('book')
    write('book')
    hook.hidden = true
  }
  const flash = () => gsap.fromTo($('.flash'), { opacity: 0.85 }, { opacity: 0, duration: 0.32, ease: 'power2.out' })

  if (quiet.matches) {
    el.classList.add('on')
    shine()
    arrive()
    return
  }

  // MARK: Arriving
  // Only what comes first. The book can wait, unless it is what comes first.
  await Promise.all([pictures(scenes.photo), pictures(scenes[over])])
  light.open = 0
  shine()
  el.classList.add('on')
  const copy = $('.copy'),
    narrator = $('.narrator'),
    letters = () => [...one('.flown', scenes[over]).children]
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
    .call(flash, undefined, 'burst')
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
    // Once the joke is told, the narrator has a question for somebody else.
    .from(hook, { scale: 0, rotate: -16, duration: 0.6, ease: 'back.out(2.4)' }, 'burst+=4.2')

  // MARK: Never quite still
  gsap.fromTo(beams, { rotate: -0.35 }, { rotate: 0.45, duration: 4.2, ease: 'sine.inOut', yoyo: true, repeat: -1 })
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
  const cat = $('.scene.comic .cat')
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
