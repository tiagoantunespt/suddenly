// Which page goes where when a comic is printed on folded sheets.
import { one } from '../ui/env'

/** Four pages to a sheet. Blank ones go before the back cover, if there is one. 0 is blank. */
export const sheets = (pages: number, backCover: boolean) => {
  const total = Math.ceil(pages / 4) * 4,
    real = (p: number) => (backCover ? (p === total ? pages : p < pages ? p : 0) : p <= pages ? p : 0)
  return Array.from({ length: total / 4 }, (_, i) => ({
    front: [total - 2 * i, 2 * i + 1].map(real),
    back: [2 * i + 2, total - 2 * i - 1].map(real),
  }))
}

const side = (name: string, pages: number[], last: number) =>
  `<figure><svg viewBox="0 0 124 92" role="img" aria-label="${name}: ${pages.map((p) => (p ? `page ${p}` : 'a blank page')).join(' on the left, ')} on the right">${pages
    .map(
      (p, i) =>
        `<path d="M${2 + i * 60} 3h60v86h-60z" fill="${p === 1 || p === last ? '#ffd62e' : p ? '#fff' : '#e9e6f2'}" stroke="#14121a" stroke-width="3"/><text x="${32 + i * 60}" y="${p ? 57 : 50}" font-family="${p ? 'Boom' : 'Letters'}, sans-serif" font-size="${p ? 32 : 11}" text-anchor="middle" fill="#14121a">${p || 'blank'}</text>`,
    )
    .join(
      '',
    )}<path d="M62 0v92" stroke="#ee3524" stroke-width="2.4" stroke-dasharray="6 5"/></svg><figcaption>${name}</figcaption></figure>`

export const start = (el: HTMLElement) => {
  const pages = one<HTMLInputElement>('[name=pages]', el),
    back = one<HTMLInputElement>('[name=back]', el),
    copy = one<HTMLButtonElement>('[data-copy]', el)
  let order = ''
  const show = () => {
    const n = Math.min(200, Math.max(1, Math.round(Number(pages.value)) || 1)),
      all = sheets(n, back.checked && n > 1),
      blank = all.length * 4 - n
    order = all
      .flatMap((s) => [...s.front, ...s.back])
      .map((p) => p || 'blank')
      .join(', ')
    one('[data-say=sheets]', el).textContent = `${all.length} ${all.length === 1 ? 'sheet' : 'sheets'} of paper`
    one('[data-say=blank]', el).textContent = !blank
      ? 'No blank pages.'
      : `${blank} blank ${blank === 1 ? 'page' : 'pages'}${back.checked && n > 1 ? ', just before the back cover' : ' at the end'}.`
    one('[data-say=order]', el).textContent = order
    one('.sheets', el).innerHTML = all
      .slice(0, 12)
      .map((s, i) => `<div><b>Sheet ${i + 1}</b>${side('Front', s.front, n)}${side('Back', s.back, n)}</div>`)
      .join('')
  }
  el.addEventListener('input', show)
  copy.addEventListener('click', async () => {
    const was = copy.textContent
    try {
      await navigator.clipboard.writeText(order)
      copy.textContent = 'Copied'
    } catch {
      getSelection()?.selectAllChildren(one('[data-say=order]', el))
    }
    setTimeout(() => (copy.textContent = was), 2000)
  })
  show()
}
