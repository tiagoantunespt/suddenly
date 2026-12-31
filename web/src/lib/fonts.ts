import { useEffect, useState } from 'react'

/** Display fonts for covers and pages. A file is only fetched once something is set in it. */
export const FONTS: Record<string, { name: string; css: string; weight: number; caps?: boolean }> = {
  boom: { name: 'Boom', css: 'Boom', weight: 400, caps: true },
  letters: { name: 'Letters', css: 'Letters', weight: 700, caps: true },
  londrina: { name: 'Londrina', css: "'Londrina Solid'", weight: 900 },
  bowlby: { name: 'Bowlby', css: "'Bowlby One'", weight: 400 },
  caprasimo: { name: 'Caprasimo', css: 'Caprasimo', weight: 400 },
  shrikhand: { name: 'Shrikhand', css: 'Shrikhand', weight: 400 },
  bungee: { name: 'Bungee', css: 'Bungee', weight: 400, caps: true },
  shoulders: { name: 'Big Shoulders', css: "'Big Shoulders Variable'", weight: 900, caps: true },
  gloock: { name: 'Gloock', css: 'Gloock', weight: 400 },
  elite: { name: 'Typewriter', css: "'Special Elite'", weight: 400 },
  grotesk: { name: 'Grotesk', css: "'Schibsted Grotesk Variable'", weight: 800 },
}
export const BODY: Record<string, { name: string; css: string }> = {
  grotesk: { name: 'Grotesk', css: "'Schibsted Grotesk Variable', system-ui, sans-serif" },
  letters: { name: 'Letters', css: 'Letters, system-ui, sans-serif' },
  alegreya: { name: 'Alegreya', css: "'Alegreya Variable', Georgia, serif" },
  elite: { name: 'Typewriter', css: "'Special Elite', 'Courier New', monospace" },
}
export const font = (id?: string) => FONTS[id ?? ''] ?? FONTS.boom

const ready = new Set<string>(),
  waiting = new Map<string, Promise<unknown>>()
/** True once the font can be measured. */
export function useFont(...ids: string[]) {
  const need = ids.map((i) => font(i)),
    key = need.map((f) => f.css).join()
  const [, wake] = useState(0)
  useEffect(() => {
    let here = true
    for (const f of need) {
      if (ready.has(f.css)) continue
      if (!waiting.has(f.css))
        waiting.set(
          f.css,
          document.fonts
            .load(`${f.weight} 40px ${f.css}`)
            .catch(() => {})
            .then(() => ready.add(f.css)),
        )
      waiting.get(f.css)!.then(() => here && wake((n) => n + 1))
    }
    return () => {
      here = false
    }
  }, [key])
  return need.every((f) => ready.has(f.css))
}

const pen = document.createElement('canvas').getContext('2d')!
export function measure(text: string, id: string) {
  const f = font(id)
  pen.font = `${f.weight} 100px ${f.css}`
  const m = pen.measureText(text)
  return {
    width: m.width / 100,
    left: m.actualBoundingBoxLeft / 100,
    right: m.actualBoundingBoxRight / 100,
    up: m.actualBoundingBoxAscent / 100,
    down: m.actualBoundingBoxDescent / 100,
  }
}

export type Fitted = {
  lines: { text: string; width: number }[]
  size: number
  up: number
  lead: number
  height: number
}

/** Breaks a title into the lines that let it be set the largest in a space of w by h. */
export function fit(title: string, id: string, w: number, h: number, most = 4, lead = 1.08): Fitted {
  const text = (font(id).caps ? title.toUpperCase() : title).trim() || ' ',
    parts = text.split(/\s+/)
  let best: Fitted = { lines: [], size: 0, up: 0.7, lead: 0.8, height: 0 }
  const widths = new Map<string, number>(),
    wide = (s: string) => {
      if (!widths.has(s)) widths.set(s, measure(s, id).width)
      return widths.get(s)!
    }
  const up = Math.max(...parts.map((p) => measure(p, id).up)),
    down = font(id).caps ? 0 : Math.max(0, ...parts.map((p) => measure(p, id).down))
  for (let n = 1; n <= Math.min(most, parts.length); n++) {
    // The narrowest measure that still gives n lines.
    let lo = Math.max(...parts.map(wide)),
      hi = wide(text),
      lines: string[] = []
    const set = (room: number) =>
      parts.reduce<string[]>((l, p) => {
        const last = l.at(-1)
        if (last !== undefined && wide(`${last} ${p}`) <= room) l[l.length - 1] = `${last} ${p}`
        else l.push(p)
        return l
      }, [])
    for (let i = 0; i < 18; i++) {
      const mid = (lo + hi) / 2
      if (set(mid).length <= n) hi = mid
      else lo = mid
    }
    lines = set(hi + 1e-6)
    const step = up * lead + down * 0.7,
      tall = up + down + step * (lines.length - 1),
      size = Math.min(w / Math.max(...lines.map(wide)), h / tall)
    if (size > best.size)
      best = {
        lines: lines.map((t) => ({ text: t, width: wide(t) * size })),
        size,
        up: up * size,
        lead: step * size,
        height: tall * size,
      }
  }
  return best
}
