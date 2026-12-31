// Balloons around real words: the app’s own shapes, drawn behind an element of the page.
import { body, type Kind, type P, tail } from '../comic/shapes'
import { sized } from './env'

type Options = {
  kind?: Kind /** Where the tail ends, from the element’s upper left corner. */
  to?: (w: number, h: number) => P
  unit?: number
  line?: number
  seed?: number
  bend?: number
  width?: number
  fill?: string /** 2 is an ellipse, higher is boxier. */
  square?: number
}

export const balloon = (
  el: HTMLElement,
  { kind = 'speech', to, unit = 20, line = 4, seed = 3, bend = 0.3, width = 1, fill = '#fff', square }: Options = {},
) => {
  const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg')
  svg.setAttribute('class', 'bubble')
  svg.setAttribute('aria-hidden', 'true')
  el.prepend(svg)
  el.classList.add('spoken')
  const draw = () => {
    const w = el.offsetWidth,
      h = el.offsetHeight
    if (!w || !h) return
    const c = { x: w / 2, y: h / 2 },
      k = line * (kind === 'shout' ? 1.7 : 1),
      t = to ? tail(kind, c, w, h, to(w, h), unit, bend, width, square) : { joined: '', loose: [] },
      pieces = [body(kind, c, w, h, seed, unit, square), t.joined].filter(Boolean)
    const puffs = t.loose
        .map(
          (p) =>
            `<ellipse cx="${p.c.x}" cy="${p.c.y}" rx="${p.rx}" ry="${p.ry}" fill="${fill}" stroke="#14121a" stroke-width="${k}"/>`,
        )
        .join(''),
      all = pieces.join('')
    svg.setAttribute('viewBox', `0 0 ${w} ${h}`)
    // One outline around all the pieces, pressed down a little on the lower right, then each piece is filled by itself.
    svg.innerHTML = `${puffs}<g fill="none" stroke="#14121a" stroke-width="${k * 1.5}" stroke-linejoin="${kind === 'speech' ? 'round' : 'miter'}" stroke-miterlimit="6"><path d="${all}" transform="translate(${k * 0.42} ${k * 0.5})"/><path d="${all}"/></g><g fill="${fill}">${pieces.map((d) => `<path d="${d}"/>`).join('')}</g>`
  }
  draw()
  sized(el, draw)
  return draw
}
