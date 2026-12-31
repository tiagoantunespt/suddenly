// Your page: eight designs on a wheel that turns, one comic in eight bindings, and a phone that reads.
import gsap from 'gsap'
import { all, one, quiet, soon } from '../ui/env'

const wrap = (x: number, n: number) => ((x % n) + n) % n
/** The angle between two pages on the wheel. */
const STEP = (11.25 * Math.PI) / 180

const wheel = (el: HTMLElement) => {
  const box = one('.wheel', el),
    cards = all('.design', box),
    n = cards.length,
    D = quiet.matches ? 0 : 1
  const name = one('.pick .box', el),
    line = one('.pick span', el),
    at = { pos: 0 }
  let aim = 0,
    shown = 0,
    w = 1
  /** How many places a page is from the front, the short way around. */
  const off = (i: number) => wrap(i - at.pos + n / 2, n) - n / 2
  const draw = () => {
    const r = (w * 0.76) / Math.sin(STEP)
    cards.forEach((c, i) => {
      const o = off(i),
        a = o * STEP,
        front = Math.max(0, 1 - Math.abs(o))
      c.style.transform = `translate3d(${r * Math.sin(a)}px, ${r * (1 - Math.cos(a)) + (1 - front) * w * 0.05}px, 0) rotate(${a}rad) scale(${0.92 + front * 0.08})`
      c.style.zIndex = `${100 - Math.round(Math.abs(o) * 10)}`
      c.style.visibility = Math.abs(o) > 3.75 ? 'hidden' : 'visible'
      c.style.setProperty('--far', `${1 - front}`)
    })
    const i = wrap(Math.round(at.pos), n)
    if (i === shown) return
    shown = i
    name.textContent = cards[i].dataset.name!
    line.textContent = cards[i].dataset.line!
    if (D)
      gsap.fromTo(
        name,
        { scale: 0.86, rotate: -5 },
        { scale: 1, rotate: -1.6, duration: 0.4, ease: 'back.out(3)', overwrite: true },
      )
  }
  const to = (goal: number, time = 0.85) => {
    aim = goal
    gsap.to(at, { pos: goal, duration: time * D, ease: 'back.out(1.2)', onUpdate: draw, overwrite: true })
  }
  const by = (k: number) => to(aim + k)
  new ResizeObserver(() => {
    w = cards[0].offsetWidth
    draw()
  }).observe(box)

  // MARK: By hand
  let from: { x: number; pos: number; id: number; moved: boolean } | null = null,
    speed = 0,
    last = { x: 0, t: 0 },
    rest = 0
  box.addEventListener('pointerdown', (e) => {
    if (e.button) return
    gsap.killTweensOf(at)
    from = { x: e.clientX, pos: at.pos, id: e.pointerId, moved: false }
    speed = 0
    last = { x: e.clientX, t: e.timeStamp }
  })
  box.addEventListener('pointermove', (e) => {
    if (e.pointerId !== from?.id) return
    const x = e.clientX - from.x
    if (!from.moved) {
      if (Math.abs(x) < 7) return
      from.moved = true
      box.setPointerCapture(e.pointerId)
      box.classList.add('held')
    }
    const t = e.timeStamp - last.t
    if (t > 0) {
      speed = speed * 0.55 + ((last.x - e.clientX) / (w * 0.76) / t) * 450
      last = { x: e.clientX, t: e.timeStamp }
    }
    at.pos = from.pos - x / (w * 0.76)
    draw()
  })
  const drop = (e: PointerEvent) => {
    if (e.pointerId !== from?.id) return
    const { moved } = from
    from = null
    box.classList.remove('held')
    if (moved) {
      to(Math.round(at.pos + (e.timeStamp - last.t > 90 ? 0 : gsap.utils.clamp(-5, 5, speed * 0.34))), 1.05)
      return
    }
    const c = (e.target as Element).closest<HTMLElement>('.design')
    to(Math.round(at.pos) + (c && e.type === 'pointerup' ? Math.round(off(cards.indexOf(c))) : 0))
  }
  box.addEventListener('pointerup', drop)
  box.addEventListener('pointercancel', drop)
  // Two fingers sideways on a trackpad.
  box.addEventListener(
    'wheel',
    (e) => {
      if (Math.abs(e.deltaX) <= Math.abs(e.deltaY)) return
      e.preventDefault()
      gsap.killTweensOf(at)
      at.pos += e.deltaX / (w * 0.76)
      draw()
      clearTimeout(rest)
      rest = window.setTimeout(() => to(Math.round(at.pos)), 130)
    },
    { passive: false },
  )
  box.addEventListener('keydown', (e) => {
    const k = { ArrowRight: 1, ArrowLeft: -1 }[e.key]
    if (k) {
      e.preventDefault()
      by(k)
    }
  })
  one('.pick .back', el).addEventListener('click', () => by(-1))
  one('.pick .on', el).addEventListener('click', () => by(1))

  // It comes to rest while someone scrolls to it, so all eight have been seen once.
  if (D)
    gsap.from(at, {
      pos: -7,
      duration: 2.3,
      ease: 'expo.out',
      onUpdate: draw,
      scrollTrigger: {
        trigger: box,
        start: 'top 76%',
        once: true,
        onEnter: () => cards.forEach((c) => void soon(one<HTMLImageElement>('img', c))),
      },
    })
}

/** One comic, eight bindings. Every press shows one that hasn’t been seen for a while. */
const book = (el: HTMLElement) => {
  const turner = one('.turner', el),
    covers = all('picture', turner),
    D = quiet.matches ? 0 : 1
  let on = 0,
    left: number[] = [],
    busy = false
  const turn = async () => {
    if (busy) return
    if (!left.length) left = gsap.utils.shuffle(covers.map((_, i) => i).filter((i) => i !== on))
    busy = true
    const next = left.pop()!
    await Promise.race([soon(one<HTMLImageElement>('img', covers[next])), new Promise((r) => setTimeout(r, 900))])
    const swap = () => {
      covers[on].classList.remove('on')
      covers[next].classList.add('on')
      on = next
    }
    if (!D) {
      swap()
      busy = false
      return
    }
    gsap
      .timeline({
        onComplete: () => {
          busy = false
        },
      })
      .to(turner, { rotateY: 92, y: -26, duration: 0.19, ease: 'power2.in' })
      .add(swap)
      .set(turner, { rotateY: -92 })
      .to(turner, { rotateY: 0, y: 0, duration: 0.62, ease: 'back.out(1.8)' })
  }
  turner.addEventListener('click', turn)
  one('.surprise', el).addEventListener('click', turn)
  turner.addEventListener('pointerenter', () => covers.forEach((c) => void soon(one<HTMLImageElement>('img', c))), {
    once: true,
  })
}

const phone = (el: HTMLElement) => {
  const button = one('.phone', el),
    film = one<HTMLVideoElement>('video', el)
  let wanted = !quiet.matches
  const say = () => {
    button.setAttribute('aria-label', film.paused ? 'Play' : 'Pause')
    button.classList.toggle('still', film.paused)
  }
  film.addEventListener('play', say)
  film.addEventListener('pause', say)
  say()
  button.addEventListener('click', () => {
    wanted = film.paused
    if (wanted) void film.play()
    else film.pause()
  })
  new IntersectionObserver(
    ([e]) => {
      if (!e.isIntersecting) film.pause()
      else if (wanted) film.play().catch(() => {})
    },
    { threshold: 0.35 },
  ).observe(button)
}

export const share = () => {
  wheel(one('.share'))
  book(one('.bind'))
  phone(one('.roam'))
  if (quiet.matches) return
  gsap.from(one('.bind .turner'), {
    y: 120,
    rotate: -14,
    scale: 0.8,
    duration: 1,
    ease: 'back.out(1.4)',
    clearProps: 'transform',
    scrollTrigger: { trigger: '.bind', start: 'top 66%', once: true },
  })
  gsap.from(one('.roam .phone'), {
    y: 160,
    rotate: 16,
    duration: 1.1,
    ease: 'back.out(1.3)',
    clearProps: 'transform',
    scrollTrigger: { trigger: '.roam', start: 'top 62%', once: true },
  })
}
