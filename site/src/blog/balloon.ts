// Makes one balloon, caption or noise, to save as a see-through picture.
import type { Balloon } from '../comic/letterer'
import { effect, noisePicture } from '../comic/noise'
import { drawBalloons } from '../comic/paint'
import type { Kind, P } from '../comic/shapes'
import { balloonText, lettersReady } from '../comic/words'
import { one } from '../ui/env'
import { save } from './save'

const W = 760,
  H = 420

export const start = async (el: HTMLElement) => {
  await lettersReady()
  const words = one<HTMLInputElement>('[name=words]', el),
    stage = one('.stage', el),
    canvas = document.createElement('canvas')
  canvas.setAttribute('role', 'img')
  let tip: P = { x: 250, y: 372 }
  const kind = () => one<HTMLInputElement>('[name=kind]:checked', el).value as Kind | 'noise'

  const paint = (to: HTMLCanvasElement, s: number) => {
    to.width = W * s
    to.height = H * s
    const g = to.getContext('2d')!,
      k = kind(),
      text = words.value.trim() || '…'
    if (k === 'noise') {
      let e = effect(text),
        art = noisePicture({ ...e, size: 100 }, s)
      const fit = Math.min(1.35, (W * 0.9) / art.w, (H * 0.9) / art.h)
      e = { ...e, size: 100 * fit }
      art = noisePicture(e, s)
      g.drawImage(art.canvas, ((W - art.w) / 2) * s, ((H - art.h) / 2) * s)
      return
    }
    // As large as fits, with room for the tail.
    let size = 46,
      set = balloonText(k, text, 1, { size, gutter: 0, margin: 0, border: 0, stroke: 0 })
    while (size > 12 && (set.w > W * 0.84 || set.h > H * (k === 'caption' ? 0.84 : 0.6))) {
      size -= 2
      set = balloonText(k, text, 1, { size, gutter: 0, margin: 0, border: 0, stroke: 0 })
    }
    const at = { x: W / 2, y: k === 'caption' ? H / 2 : Math.min(H * 0.42, set.h / 2 + 46) }
    const b: Balloon = {
      type: 'balloon',
      kind: k,
      speaker: '',
      at,
      text: set,
      tip: k === 'caption' ? null : tip,
      bend: 0.3,
      joined: false,
      seed: 7,
    }
    g.scale(s, s)
    drawBalloons(g, [b], { size, gutter: 0, margin: 0, border: 0, stroke: Math.max(2, size * 0.1) })
  }
  const show = () => {
    paint(canvas, 2)
    canvas.setAttribute(
      'aria-label',
      `${one('[name=kind]:checked', el).parentElement!.textContent!.trim()}: ${words.value}`,
    )
    canvas.style.cursor = ['caption', 'noise'].includes(kind()) ? '' : 'crosshair'
  }
  show()
  stage.replaceChildren(canvas)
  el.addEventListener('input', show)
  const follow = (e: PointerEvent) => {
    const r = canvas.getBoundingClientRect()
    tip = { x: ((e.clientX - r.left) / r.width) * W, y: ((e.clientY - r.top) / r.height) * H }
    show()
  }
  canvas.addEventListener('pointerdown', (e) => {
    canvas.setPointerCapture(e.pointerId)
    follow(e)
  })
  canvas.addEventListener('pointermove', (e) => {
    if (canvas.hasPointerCapture(e.pointerId)) follow(e)
  })
  one('[data-save]', el).addEventListener('click', () => {
    // Only what has ink on it.
    const all = document.createElement('canvas'),
      S = 3
    paint(all, S)
    const { data } = all.getContext('2d')!.getImageData(0, 0, all.width, all.height)
    let x0 = all.width,
      y0 = all.height,
      x1 = 0,
      y1 = 0
    for (let y = 0; y < all.height; y++)
      for (let x = 0; x < all.width; x++)
        if (data[(y * all.width + x) * 4 + 3]) {
          x0 = Math.min(x0, x)
          x1 = Math.max(x1, x)
          y0 = Math.min(y0, y)
          y1 = Math.max(y1, y)
        }
    if (x1 <= x0) return
    const out = document.createElement('canvas')
    out.width = x1 - x0 + 1
    out.height = y1 - y0 + 1
    out.getContext('2d')!.drawImage(all, -x0, -y0)
    save(out, `${kind()} balloon.png`)
  })
}
