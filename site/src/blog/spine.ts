// How wide a spine is, and how large the cover around it. The measures are Amazon's.
import { one } from '../ui/env'
import { save } from './save'

/** How thick a page is, in inches. */
const thick = { cream: 0.0025, white: 0.002252, groundwood: 0.00235, color: 0.002252, premium: 0.002347 }
type Paper = keyof typeof thick
const papers = Object.keys(thick) as Paper[]
/** The most pages a book can have, in the order of the papers above. Books in standard color start at 72, all others at 24. */
const most = (size: string) =>
  ({
    '8.25x6': [750, 800, 784, 600, 800],
    '8.25x8.25': [750, 800, 784, 600, 800],
    '8.5x8.5': [550, 590, 578, 600, 590],
    '8.5x11': [550, 590, 578, 600, 590],
    '8.27x11.69': [730, 780, 764, 0, 590],
  })[size] ?? [776, 828, 812, 600, 828]
const BLEED = 0.125,
  DPI = 300

const trimmed = (n: number, digits: number) => String(Number(n.toFixed(digits)))
const inches = (n: number) => trimmed(n, 3)
// In tenths first: 0.75 inches are 19.05 mm, and a computer makes 19.0499 of it.
const mm = (n: number) => trimmed(Math.round(n * 254 + 1e-6) / 10, 1)

export const measure = (size: string, pages: number, paper: Paper) => {
  const [w, h] = size.split('x').map(Number),
    spine = pages * thick[paper]
  return { w, h, spine, width: 2 * (w + BLEED) + spine, height: h + 2 * BLEED, words: pages >= 79 }
}
type Cover = ReturnType<typeof measure>

/** The lines of the template, for the drawing on the page and for the file, in inches. */
const lines = (c: Cover) => {
  const top = BLEED,
    foot = c.height - BLEED,
    fold = [BLEED + c.w, BLEED + c.w + c.spine],
    safe = 0.125
  return {
    cut: [BLEED, top, c.width - 2 * BLEED, c.h],
    fold,
    safe: [
      [BLEED + safe, top + safe, c.w - 2 * safe, c.h - 2 * safe],
      [fold[1] + safe, top + safe, c.w - 2 * safe, c.h - 2 * safe],
      ...(c.words && c.spine > 0.13 ? [[fold[0] + 0.0625, top + safe, c.spine - 0.125, c.h - 2 * safe]] : []),
    ],
    // Amazon puts it into the lower right corner of the back. It doesn't say how large it is, so this only shows where.
    barcode: [fold[0] - 0.25 - 2, foot - 0.25 - 1.2, 2, 1.2],
  }
}

const drawing = (c: Cover) => {
  const l = lines(c),
    box = ([x, y, w, h]: number[], more: string) => `<rect x="${x}" y="${y}" width="${w}" height="${h}" ${more}/>`,
    k = c.width / 100,
    middle = c.height / 2,
    write = (x: number, y: number, size: number, text: string, more = '') =>
      `<text x="${x}" y="${y}" font-size="${size * k}" text-anchor="middle" ${more}>${text}</text>`
  const back = BLEED + c.w / 2,
    front = l.fold[1] + c.w / 2,
    spine = (l.fold[0] + l.fold[1]) / 2
  return `<svg viewBox="${-k * 1.2} ${-k * 6} ${c.width + k * 2.4} ${c.height + k * 7.2}" role="img" aria-label="The cover laid flat: the back on the left, a spine ${inches(c.spine)} inches wide, the front on the right.">
<defs><pattern id="cut-off" width="${k}" height="${k}" patternUnits="userSpaceOnUse" patternTransform="rotate(45)"><rect width="${k}" height="${k}" fill="#fff"/><rect width="${k * 0.5}" height="${k}" fill="#f4a3bf"/></pattern></defs>
<g font-family="Letters, sans-serif" font-weight="700" fill="#14121a">
${box([0, 0, c.width, c.height], `fill="url(#cut-off)" stroke="#14121a" stroke-width="${k * 0.3}"`)}
${box([BLEED, BLEED, c.w, c.h], 'fill="#fff"')}${box([l.fold[1], BLEED, c.w, c.h], 'fill="#fff"')}
${box([l.fold[0], BLEED, c.spine, c.h], 'fill="#ffd62e"')}
${box(l.cut, `fill="none" stroke="#14121a" stroke-width="${k * 0.28}"`)}
<path d="M${l.fold[0]} 0V${c.height}M${l.fold[1]} 0V${c.height}" stroke="#14121a" stroke-width="${k * 0.28}"/>
${l.safe.map((s) => box(s, `fill="none" stroke="#17a9e1" stroke-width="${k * 0.24}" stroke-dasharray="${k * 0.9} ${k * 0.7}"`)).join('')}
${box(l.barcode, `fill="#fdfdff" stroke="#14121a" stroke-width="${k * 0.2}"`)}${write(l.barcode[0] + 1, l.barcode[1] + 0.6 + k * 0.6, 1.8, 'Barcode')}
${write(back, middle, 4.4, 'Back')}${write(front, middle, 4.4, 'Front')}
${c.words && c.spine > k * 2.6 ? write(0, 0, Math.min(3, (c.spine / k) * 0.55), 'Your title', `transform="translate(${spine} ${middle}) rotate(90)" dominant-baseline="central"`) : ''}
${write(back, -k * 1.6, 2.1, `${inches(c.w)} in`)}${write(front, -k * 1.6, 2.1, `${inches(c.w)} in`)}${write(spine, -k * 3.9, 2.1, `${inches(c.spine)} in`)}
<path d="M${spine} ${-k * 3.2}V${-k * 0.5}" stroke="#14121a" stroke-width="${k * 0.24}"/>
</g></svg>`
}

/** The same lines on nothing, as large as the cover has to be. */
const template = (c: Cover) => {
  const canvas = document.createElement('canvas'),
    px = (n: number) => Math.round(n * DPI)
  canvas.width = px(c.width)
  canvas.height = px(c.height)
  const g = canvas.getContext('2d')!,
    l = lines(c)
  g.fillStyle = '#e5247f55'
  g.fillRect(0, 0, canvas.width, canvas.height)
  const [x, y, w, h] = l.cut.map(px)
  g.clearRect(x, y, w, h)
  g.fillStyle = '#e5247f'
  for (const f of l.fold) g.fillRect(px(f) - 1, 0, 3, canvas.height)
  g.strokeStyle = '#17a9e1'
  g.lineWidth = 4
  g.setLineDash([24, 18])
  for (const s of l.safe) g.strokeRect(...(s.map(px) as [number, number, number, number]))
  g.setLineDash([])
  g.fillStyle = '#ffffffcc'
  const b = l.barcode.map(px) as [number, number, number, number]
  g.fillRect(...b)
  g.strokeStyle = '#14121a'
  g.strokeRect(...b)
  g.fillStyle = '#14121a'
  g.font = '700 54px Letters, sans-serif'
  g.textAlign = 'center'
  g.fillText('Barcode', b[0] + b[2] / 2, b[1] + b[3] / 2 + 18)
  return canvas
}

export const start = (el: HTMLElement) => {
  const size = one<HTMLSelectElement>('[name=size]', el),
    pages = one<HTMLInputElement>('[name=pages]', el),
    paper = one<HTMLSelectElement>('[name=paper]', el),
    say = (k: string, text: string) => {
      one(`[data-say="${k}"]`, el).textContent = text
    }
  let now = measure('6x9', 300, 'cream')
  const show = () => {
    const p = paper.value as Paper,
      upTo = most(size.value)[papers.indexOf(p)],
      least = p === 'color' ? 72 : 24,
      n = Math.round(Number(pages.value))
    pages.min = `${least}`
    pages.max = `${upTo}`
    const wrong = !upTo
      ? 'Amazon doesn’t print this size in standard color.'
      : n < least
        ? `Amazon prints this from ${least} pages on.`
        : n > upTo
          ? `Amazon prints at most ${upTo} pages of this size on this paper.`
          : ''
    pages.setCustomValidity(wrong)
    now = measure(size.value, Math.min(2000, Math.max(1, n || 1)), p)
    say('spine', `${inches(now.spine)} in`)
    say('spine-mm', `${mm(now.spine)} mm`)
    say('cover', `${inches(now.width)} × ${inches(now.height)} in`)
    say('cover-mm', `${mm(now.width)} × ${mm(now.height)} mm`)
    say('pixels', [now.width, now.height].map((x) => Math.round(x * DPI).toLocaleString('en-US')).join(' × '))
    say('words', wrong ? 'Not possible' : now.words ? 'Yes' : 'No')
    say('why', wrong || (now.words ? 'From 79 pages on.' : 'Only from 79 pages on.'))
    one('.drawing', el).innerHTML = drawing(now)
  }
  el.addEventListener('input', show)
  one('[data-save]', el).addEventListener('click', () =>
    save(template(now), `cover ${size.value} ${pages.value} pages.png`, DPI),
  )
  show()
}
