// The film. The cat looks up from the book when someone points at the button.
import gsap from 'gsap'
import { all, one, quiet } from '../ui/env'

export const film = () => {
  const el = one('.film'),
    art = one('.art', el),
    play = one<HTMLAnchorElement>('.play', el)
  let blink = 0
  const look = (up: boolean) => {
    el.classList.toggle('seen', up)
    clearInterval(blink)
    el.classList.remove('shut')
    if (!up || quiet.matches) return
    blink = window.setInterval(() => {
      el.classList.add('shut')
      setTimeout(() => el.classList.remove('shut'), 130)
    }, 1700)
  }
  play.addEventListener('pointerenter', () => look(true))
  play.addEventListener('pointerleave', () => look(false))
  play.addEventListener('focus', () => look(true))
  play.addEventListener('blur', () => look(false))
  play.addEventListener('click', (e) => {
    e.preventDefault()
    look(false)
    const v = document.createElement('video'),
      home = play.getAttribute('href')!.replace(/[^/]*$/, '')
    v.controls = true
    v.playsInline = true
    v.tabIndex = 0
    v.setAttribute('aria-label', 'Suddenly, a film of one minute. It has music and noises, but no speech.')
    for (const [file, type] of [
      ['suddenly-av1.mp4', 'video/mp4; codecs="av01.0.08M.10, mp4a.40.2"'],
      ['suddenly-hevc.mp4', 'video/mp4; codecs="hvc1.1.6.L120.90, mp4a.40.2"'],
    ]) {
      const s = document.createElement('source')
      s.src = home + file
      s.type = type
      v.append(s)
    }
    art.append(v)
    el.classList.add('playing')
    v.focus({ preventScroll: true })
    void v.play().catch(() => {})
    const r = el.getBoundingClientRect()
    if (r.top < 0 || r.bottom > innerHeight)
      window.scrollTo({
        top: scrollY + r.top - Math.max(0, (innerHeight - r.height) / 2),
        behavior: quiet.matches ? 'auto' : 'smooth',
      })
    v.addEventListener('ended', () => {
      if (document.fullscreenElement) void document.exitFullscreen()
      const back = document.activeElement === v
      v.remove()
      el.classList.remove('playing')
      one('span', play).textContent = 'Play it again'
      if (back) play.focus({ preventScroll: true })
    })
  })
  if (quiet.matches) return
  gsap.fromTo(
    one('.still', el),
    { scale: 1.12, y: -26 },
    {
      scale: 1,
      y: 26,
      ease: 'none',
      scrollTrigger: { trigger: el, start: 'top bottom', end: 'bottom top', scrub: true },
    },
  )
  gsap
    .timeline({ scrollTrigger: { trigger: el, start: 'top 45%', once: true } })
    .from(all('.signs span', el), {
      scale: 0,
      rotate: (i) => (i ? 16 : -18),
      duration: 0.75,
      ease: 'back.out(1.9)',
      stagger: 0.12,
      clearProps: 'transform',
    })
    .from(play, { scale: 0, duration: 0.8, ease: 'back.out(2.2)', clearProps: 'transform' }, 0.3)
    .from(
      one('.inside > .box', el),
      { scale: 0, rotate: 14, duration: 0.55, ease: 'back.out(2)', clearProps: 'transform' },
      0.45,
    )
}
