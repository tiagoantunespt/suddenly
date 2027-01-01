// A comic script on one side, and the page it becomes on the other.
import { Inker } from '../comic/inker'
import { type Element, letter } from '../comic/letterer'
import { type Asset, framed, type Style } from '../comic/page'
import { drawBorder, drawElements } from '../comic/paint'
import { sample, samples } from '../comic/photos'
import { read } from '../comic/script'
import { lettersReady } from '../comic/words'
import { one } from '../ui/env'
import { page } from './rows'

const W = 477,
  H = 738,
  style: Style = { size: 13, gutter: 9, margin: 22, border: 2.6, stroke: 1.5 }
const frame = { x: style.margin, y: style.margin, w: W - 2 * style.margin, h: H - 2 * style.margin }
const count = (n: number, one: string, more = `${one}s`) => `${n} ${n === 1 ? one : more}`

export const start = async (el: HTMLElement) => {
  const script = one<HTMLTextAreaElement>('textarea', el),
    result = one('.result', el),
    note = one('.note', el),
    inker = Inker.make(),
    canvas = document.createElement('canvas'),
    g = canvas.getContext('2d')!
  const pictures: Asset[] = (await Promise.all([Promise.all(samples.map(sample)), lettersReady()]))[0]
  const S = 2.4,
    inked = new Map<string, HTMLCanvasElement>()
  canvas.width = Math.round(W * S)
  canvas.height = Math.round(H * S)
  canvas.setAttribute('role', 'img')

  const show = () => {
    const all = read(script.value).panels,
      said = all.slice(0, 9),
      panels = page(said.length, frame, style.gutter)
    g.setTransform(S, 0, 0, S, 0, 0)
    g.fillStyle = '#fff'
    g.fillRect(0, 0, W, H)
    const words: Element[] = []
    panels.forEach((p, i) => {
      const asset = pictures[i % pictures.length],
        b = p.bounds,
        key = [asset.id, b.w, b.h].map((x) => (typeof x === 'number' ? Math.round(x) : x)).join()
      p.panel.picture = framed(asset, b)
      if (!inked.has(key))
        inked.set(key, inker ? inker.ink(p.panel.picture, b, 'ink', S) : document.createElement('canvas'))
      g.drawImage(inked.get(key)!, b.x, b.y, b.w, b.h)
      drawBorder(g, p.polygon, style.border)
      words.push(...letter(p, said[i] ?? [], style))
    })
    drawElements(g, words, style)
    const spoken = said.flat().filter((l) => l.kind !== 'sfx'),
      long = spoken.map((l) => l.text.split(/\s+/).length),
      most = Math.max(0, ...long)
    note.textContent = said.length
      ? `${count(said.length, 'panel')}, ${count(spoken.length, 'balloon or caption', 'balloons and captions')}.${
          most > 25
            ? ` One of them has ${most} words. That is a lot for one balloon: try it in two.`
            : most
              ? ` The longest has ${count(most, 'word')}.`
              : ''
        }${all.length > said.length ? ` A page has room for nine, so ${count(all.length - said.length, 'panel')} would go on the next one.` : ''}`
      : 'Start a line with PANEL 1 to get a panel.'
    canvas.setAttribute('aria-label', `The finished page. ${spoken.map((l) => l.text).join(' ')}`)
  }
  show()
  result.replaceChildren(canvas)
  let soon = 0
  script.addEventListener('input', () => {
    clearTimeout(soon)
    soon = window.setTimeout(show, 120)
  })
}
