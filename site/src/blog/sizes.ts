// Page sizes drawn to scale, and how many pixels they need.
import { all, one } from '../ui/env'

const trimmed = (n: number, digits: number) => String(Number(n.toFixed(digits)))

export const start = (el: HTMLElement) => {
  // The table in the article is where the sizes are. Each row says its width and height in inches.
  const rows = all<HTMLTableRowElement>('tr[data-size]').map((r) => {
    const [w, h] = r.dataset.size!.split('x').map(Number)
    return { name: one('th', r).firstChild!.textContent!.trim(), w, h }
  })
  const pick = one<HTMLSelectElement>('[name=size]', el),
    dpi = one<HTMLSelectElement>('[name=dpi]', el),
    bleed = one<HTMLInputElement>('[name=bleed]', el),
    say = (k: string, text: string) => {
      one(`[data-say="${k}"]`, el).textContent = text
    }
  pick.innerHTML = rows.map((r, i) => `<option value="${i}">${r.name}</option>`).join('')
  const wide = Math.max(...rows.map((r) => r.w)),
    high = Math.max(...rows.map((r) => r.h))
  const show = () => {
    const r = rows[Number(pick.value)],
      more = bleed.checked ? 0.25 : 0,
      w = r.w + more,
      h = r.h + more,
      d = Number(dpi.value)
    say('inches', `${trimmed(w, 3)} × ${trimmed(h, 3)} in`)
    say('mm', `${Math.round(w * 25.4)} × ${Math.round(h * 25.4)} mm`)
    say('pixels', `${Math.round(w * d).toLocaleString('en-US')} × ${Math.round(h * d).toLocaleString('en-US')}`)
    // All of them stand on the same corner, and the chosen one in front.
    const box = (s: { w: number; h: number }, more: string) =>
      `<rect x="0.1" y="${high + 0.1 - s.h}" width="${s.w}" height="${s.h}" ${more}/>`
    one('.drawing', el).innerHTML =
      `<svg viewBox="0 0 ${wide + 0.2} ${high + 0.2}" role="img" aria-label="${r.name} in front of the outlines of the other sizes, all to scale">${rows
        .filter((x) => x !== r)
        .map((x) => box(x, 'fill="none" stroke="#14121a" stroke-width=".035" opacity=".45"'))
        .join(
          '',
        )}${box(r, 'fill="#ffd62e" stroke="#14121a" stroke-width=".08"')}<text x="${0.1 + r.w / 2}" y="${high + 0.1 - r.h / 2}" font-family="Letters, sans-serif" font-weight="700" font-size="${Math.min(0.62, r.w / (r.name.length * 0.6))}" text-anchor="middle" fill="#14121a">${r.name}</text></svg>`
  }
  el.addEventListener('input', show)
  show()
}
