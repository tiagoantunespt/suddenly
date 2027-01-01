// A few buttons side by side, of which one is on. The yellow behind it slides to whichever is pressed.
import gsap from 'gsap'
import { all, one, quiet } from './env'

/** Calls `picked` with the button that is on from now. Returns a way to press one without anybody there. */
export const either = (box: HTMLElement, picked: (b: HTMLButtonElement) => void) => {
  const buttons = all<HTMLButtonElement>('button', box),
    slide = one('.slide', box),
    isOn = (b: HTMLElement) => b.getAttribute('aria-pressed') === 'true'
  const mark = (b: HTMLElement, now = false) =>
    gsap.to(slide, {
      x: b.offsetLeft,
      width: b.offsetWidth,
      duration: now || quiet.matches ? 0 : 0.45,
      ease: 'back.out(1.5)',
      overwrite: true,
    })
  const pick = (b: HTMLButtonElement) => {
    if (isOn(b)) return
    buttons.forEach((x) => x.setAttribute('aria-pressed', `${x === b}`))
    mark(b)
    picked(b)
  }
  buttons.forEach((b) => b.addEventListener('click', () => pick(b)))
  const again = () => mark(buttons.find(isOn)!, true)
  document.fonts.ready.then(again)
  new ResizeObserver(again).observe(box)
  return pick
}
