// Inks a photo with the app's looks. The photo never leaves the browser.
import { Inker } from '../comic/inker'
import type { Asset, Look, Picture } from '../comic/page'
import { personal } from '../comic/photos'
import { one } from '../ui/env'
import { save } from './save'

/** How wide the picture is on a printed page, in points. It decides how large the dots are. */
const WIDE = 480

export const start = async (el: HTMLElement) => {
  const inker = Inker.make(),
    note = one('.note', el),
    stage = one('.stage', el),
    slider = one<HTMLInputElement>('[name=cut]', el),
    file = one<HTMLInputElement>('[type=file]', el)
  if (!inker) {
    note.textContent = 'This browser can’t ink pictures here, because it has no WebGL 2. The app can.'
    return
  }
  const canvas = document.createElement('canvas'),
    g = canvas.getContext('2d')!
  canvas.setAttribute('role', 'img')
  let asset: Asset | null = null,
    plain: HTMLCanvasElement | null = null,
    inked: HTMLCanvasElement | null = null
  const look = () => one<HTMLInputElement>('[name=look]:checked', el).value as Look

  const draw = () => {
    if (!plain || !inked) return
    const { width: w, height: h } = plain
    canvas.width = w
    canvas.height = h
    g.drawImage(plain, 0, 0)
    // One slanted cut: the photo on the left of it, the ink on the right.
    const lean = h * 0.14,
      t = Number(slider.value) / 100,
      x = -lean + (w + 2 * lean) * t
    const edge = () => {
      g.beginPath()
      g.moveTo(x + lean, -9)
      g.lineTo(x - lean, h + 9)
    }
    g.save()
    edge()
    g.lineTo(w + 9, h + 9)
    g.lineTo(w + 9, -9)
    g.closePath()
    g.clip()
    g.drawImage(inked, 0, 0)
    g.restore()
    if (t > 0 && t < 1)
      for (const [color, wide] of [
        ['#14121a', 0.014],
        ['#fff', 0.008],
      ] as const) {
        edge()
        g.strokeStyle = color
        g.lineWidth = w * wide
        g.stroke()
      }
  }
  const ink = () => {
    if (!asset) return
    const region = { x: 0, y: 0, w: WIDE, h: (WIDE * asset.h) / asset.w },
      picture: Picture = { asset, center: { x: 0.5, y: 0.5 }, zoom: 1 },
      s = Math.min(1600, asset.w) / WIDE
    plain = inker.ink(picture, region, 'original', s)
    inked = inker.ink(picture, region, look(), s)
    canvas.setAttribute('aria-label', `The photo on the left, and the same photo inked on the right (${look()}).`)
    draw()
  }
  const take = async (from: Blob) => {
    try {
      asset = await personal(from)
      ink()
      stage.replaceChildren(canvas)
    } catch {
      note.textContent = 'This browser can’t open that picture. Try it as a JPEG or PNG.'
    }
  }
  const first = one<HTMLImageElement>('img', stage)
  await take(await (await fetch(first.currentSrc || first.src)).blob())

  file.addEventListener('change', () => {
    if (file.files?.[0]) take(file.files[0])
  })
  el.addEventListener('input', (e) => {
    const from = e.target as HTMLInputElement
    if (from === slider) draw()
    else if (from.name === 'look') ink()
  })
  // The edge follows a finger or the mouse on the picture itself.
  const follow = (e: PointerEvent) => {
    const r = canvas.getBoundingClientRect()
    slider.value = String(((e.clientX - r.left) / r.width) * 100)
    draw()
  }
  canvas.addEventListener('pointerdown', (e) => {
    canvas.setPointerCapture(e.pointerId)
    follow(e)
  })
  canvas.addEventListener('pointermove', (e) => {
    if (canvas.hasPointerCapture(e.pointerId)) follow(e)
  })
  el.addEventListener('dragover', (e) => e.preventDefault())
  el.addEventListener('drop', (e) => {
    e.preventDefault()
    const dropped = e.dataTransfer?.files[0]
    if (dropped) take(dropped)
  })
  one('[data-save]', el).addEventListener('click', () => {
    if (inked) save(inked, `inked photo, ${look()}.png`)
  })
}
