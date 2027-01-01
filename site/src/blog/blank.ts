// Empty comic pages, to print and draw on.
import { one } from '../ui/env'
import { page } from './rows'

const papers = { letter: { w: 612, h: 792, css: 'letter' }, a4: { w: 595, h: 842, css: 'A4' } }

const draw = (panels: number, paper: { w: number; h: number }, title: boolean, balloons: boolean) => {
  const m = 34,
    top = title ? 74 : m,
    placed = page(panels, { x: m, y: top, w: paper.w - 2 * m, h: paper.h - top - m }, 11)
  const boxes = placed.map(
    (p) => `<rect x="${p.bounds.x}" y="${p.bounds.y}" width="${p.bounds.w}" height="${p.bounds.h}"/>`,
  )
  // Every second panel answers from the other side, so the balloons read in order.
  const said = placed.map(({ bounds: b }, i) => {
    const w = Math.min(b.w * 0.56, 150),
      h = Math.min(b.h * 0.27, 62),
      left = i % 2 === 0,
      cx = left ? b.x + 10 + w / 2 : b.x + b.w - 10 - w / 2,
      cy = b.y + 10 + h / 2,
      foot = cy + h / 2
    const d = left ? 1 : -1
    return `<path d="M${cx - 9} ${foot - 3}C${cx - w * 0.3} ${foot - 4} ${cx - w / 2} ${cy + h * 0.32} ${cx - w / 2} ${cy}C${cx - w / 2} ${cy - h * 0.36} ${cx - w * 0.28} ${cy - h / 2} ${cx} ${cy - h / 2}S${cx + w / 2} ${cy - h * 0.36} ${cx + w / 2} ${cy}S${cx + w * 0.3} ${foot - 4} ${cx + 9} ${foot - 3}Q${cx + 12 * d} ${foot + 12} ${cx + 20 * d} ${foot + 24}Q${cx - 2 * d} ${foot + 14} ${cx - 9} ${foot - 3}z"/>`
  })
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${paper.w} ${paper.h}" role="img" aria-label="An empty comic page with ${panels} panels"><rect width="${paper.w}" height="${paper.h}" fill="#fff"/><g fill="none" stroke="#14121a" stroke-width="2.6">${boxes.join('')}</g>${balloons ? `<g fill="#fff" stroke="#14121a" stroke-width="1.8" stroke-linejoin="round">${said.join('')}</g>` : ''}${title ? `<g font-family="Letters, sans-serif" font-size="15" fill="#14121a"><text x="${m}" y="56">Title</text><text x="${paper.w * 0.66}" y="56">By</text></g><path d="M${m + 42} 59H${paper.w * 0.63}M${paper.w * 0.66 + 24} 59H${paper.w - m}" stroke="#14121a" stroke-width="1.4"/>` : ''}</svg>`
}

export const start = (el: HTMLElement) => {
  const on = (n: string) => one<HTMLInputElement>(`[name=${n}]`, el).checked
  const now = () => {
    const paper = papers[one<HTMLInputElement>('[name=paper]:checked', el).value as keyof typeof papers]
    return {
      paper,
      svg: draw(Number(one<HTMLInputElement>('[name=panels]:checked', el).value), paper, on('title'), on('balloons')),
    }
  }
  const show = () => {
    one('.stage', el).innerHTML = now().svg
  }
  el.addEventListener('input', show)
  one('[data-print]', el).addEventListener('click', () => {
    // Only the empty page goes to the printer, as large as the paper.
    const { paper, svg } = now(),
      sheet = document.createElement('div'),
      rules = document.createElement('style')
    sheet.className = 'to-print'
    sheet.innerHTML = svg
    rules.textContent = `@page { size: ${paper.css}; margin: 0 }`
    document.head.append(rules)
    document.body.append(sheet)
    document.body.classList.add('printing')
    addEventListener(
      'afterprint',
      () => {
        document.body.classList.remove('printing')
        sheet.remove()
        rules.remove()
      },
      { once: true },
    )
    print()
  })
  show()
}
