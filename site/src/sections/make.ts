// Make a page, right here: the app’s own rules for cutting, inking and lettering, on a page that sticks while you read.
import gsap from 'gsap'
import { ScrollTrigger } from 'gsap/ScrollTrigger'
import { Inker } from '../comic/inker'
import { type Balloon, type Element as Drawn, letter } from '../comic/letterer'
import { type Effect, effect, noisePicture } from '../comic/noise'
import {
  type Asset,
  blank,
  type Cut,
  crossed,
  cutPanel,
  framed,
  type Look,
  layout,
  middle,
  type Placed,
  type Style,
  type Tree,
  through,
} from '../comic/page'
import { drawBalloons, drawBorder, families, INK } from '../comic/paint'
import { personal, sample, samples } from '../comic/photos'
import { type Line, read } from '../comic/script'
import { area, type Box, contains, type P, trace } from '../comic/shapes'
import { lettersReady } from '../comic/words'
import { all, one, quiet, sized } from '../ui/env'

type Step = 'cut' | 'fill' | 'look' | 'say' | 'noise' | 'read'
const steps: Step[] = ['cut', 'fill', 'look', 'say', 'noise', 'read']
/** The page on a computer, and a taller one for phones. Both are sizes the app has. */
const formats = {
  wide: {
    w: 960,
    h: 540,
    style: { size: 15, gutter: 11, margin: 20, border: 3.2, stroke: 1.9 } as Style,
    cuts: [
      { across: true, start: 0.5, end: 0.445 },
      { across: false, start: 0.58, end: 0.545 },
      { across: false, start: 0.315, end: 0.355 },
    ] as Cut[],
    order: [0, 0, 2],
  },
  tall: {
    w: 540,
    h: 675,
    style: { size: 17, gutter: 11, margin: 16, border: 3.4, stroke: 2.1 } as Style,
    cuts: [
      { across: true, start: 0.345, end: 0.315 },
      { across: true, start: 0.44, end: 0.485 },
      { across: false, start: 0.54, end: 0.47 },
    ] as Cut[],
    order: [0, 1, 1],
  },
}
const story = [
  ['PANEL 1', 'CAPTION: It was an ordinary night.', 'CAT (thinking): Nobody has fed me since *Tuesday*.'],
  ['PANEL 2'],
  ['PANEL 3', 'CAT (shouting): ?!'],
  ['PANEL 4', 'ROBOT (radio): Good evening. I am the new keeper.', 'CAT: Do you have *fish*?'],
]
const SCRIPT = story.map((p) => p.join('\n')).join('\n\n')

/** A picture in a panel, as it was last inked. */
type Shown = {
  now: HTMLCanvasElement | null
  next: HTMLCanvasElement | null
  at: Box
  sharp: HTMLCanvasElement | null
  land: number
}
type Sprite = { e: Drawn; panel: number; grow: number; dx: number; dy: number; key: string }

export const make = async (el: HTMLElement) => {
  const inker = Inker.make(),
    table = one('.table', el),
    canvas = one<HTMLCanvasElement>('.page', el),
    ctx = canvas.getContext('2d')
  if (!inker || !ctx) {
    el.classList.add('plain')
    return
  }
  await lettersReady()
  await Promise.all(samples.map(sample))

  const D = quiet.matches ? 0 : 1,
    say = one('.told', el),
    script = one<HTMLTextAreaElement>('.script textarea', el),
    colored = one('.script pre', el),
    sound = one<HTMLInputElement>('.sound input', el)
  const narrow = matchMedia('(max-width: 760px)')
  let format = narrow.matches ? formats.tall : formats.wide,
    { style } = format
  let tree: Tree = { panel: blank() },
    look: Look = 'original',
    wipe: { t: number } | null = null,
    sprites: Sprite[] = [],
    dirty = true,
    step: Step = 'cut',
    turn = 0,
    s = 1,
    live = false
  let blade: { a: P; b: P; t: number; bad?: boolean } | null = null,
    reading: { id: number; dim: number } | null = null,
    hover = -1
  const eye = { x: 0, y: 0, k: 1 },
    shake = { x: 0, y: 0 },
    shown = new Map<number, Shown>(),
    done = new Set<Step>(),
    touched = new Set<Step>()
  const noises = new Map<string, { canvas: HTMLCanvasElement; w: number; h: number }>()
  const frame = (): Box => ({
    x: style.margin,
    y: style.margin,
    w: format.w - style.margin * 2,
    h: format.h - style.margin * 2,
  })
  const placed = () => layout(tree, frame(), style.gutter)
  const tell = (words: string) => {
    say.textContent = words
  }
  /** What someone can do on the page itself. */
  const hint = () =>
    tell(
      {
        cut: 'Drag across the page to cut it.',
        fill: 'Drag a picture onto a panel.',
        look: '',
        say: 'Drag a balloon to move it.',
        noise: 'Drag the noise to move it.',
        read: '',
      }[step],
    )
  const wait = (t: number) =>
    new Promise<void>((go) => {
      gsap.delayedCall(t * D, go)
    })
  const run = (target: object, to: gsap.TweenVars) =>
    new Promise<void>((go) => {
      gsap.to(target, {
        ...to,
        duration: ((to.duration as number) ?? 0.4) * D,
        onUpdate: () => {
          dirty = true
        },
        onComplete: () => {
          dirty = true
          go()
        },
      })
    })

  // MARK: Drawing
  const slab = (img: HTMLCanvasElement, r: Box) => ctx.drawImage(img, r.x, r.y, r.w, r.h)
  const draw = () => {
    const { width: cw, height: ch } = canvas,
      k = (cw / format.w) * eye.k,
      panels = placed()
    ctx.setTransform(1, 0, 0, 1, 0, 0)
    const g = (v: number) => Math.round(255 + (v - 255) * (reading?.dim ?? 0))
    ctx.fillStyle = `rgb(${g(20)}, ${g(18)}, ${g(26)})`
    ctx.fillRect(0, 0, cw, ch)
    ctx.setTransform(
      k,
      0,
      0,
      k,
      cw / 2 - (format.w / 2 + eye.x) * k + shake.x * k,
      ch / 2 - (format.h / 2 + eye.y) * k + shake.y * k,
    )
    for (const p of panels) {
      const v = shown.get(p.panel.id),
        path = new Path2D(trace(p.polygon, 2))
      ctx.save()
      ctx.clip(path)
      if (!v?.now) {
        ctx.fillStyle = '#e4f5fb'
        ctx.fillRect(p.bounds.x, p.bounds.y, p.bounds.w, p.bounds.h)
      } else {
        const c = middle(v.at)
        if (v.land !== 1) {
          ctx.translate(c.x, c.y)
          ctx.scale(v.land, v.land)
          ctx.translate(-c.x, -c.y)
        }
        slab(reading?.id === p.panel.id && v.sharp ? v.sharp : v.now, v.at)
        if (v.next && wipe) {
          // The new look sweeps over the whole page behind one slanted edge.
          const lean = format.h * 0.32,
            x = -lean + (format.w + lean * 2) * wipe.t
          ctx.beginPath()
          ctx.moveTo(-9, -9)
          ctx.lineTo(x + lean / 2, -9)
          ctx.lineTo(x - lean / 2, format.h + 9)
          ctx.lineTo(-9, format.h + 9)
          ctx.closePath()
          ctx.save()
          ctx.clip()
          slab(v.next, v.at)
          ctx.restore()
          ctx.strokeStyle = '#fff'
          ctx.lineWidth = 9
          ctx.beginPath()
          ctx.moveTo(x + lean / 2, 0)
          ctx.lineTo(x - lean / 2, format.h)
          ctx.stroke()
          ctx.strokeStyle = INK
          ctx.lineWidth = 3
          ctx.stroke()
        }
      }
      ctx.restore()
      drawBorder(ctx, p.polygon, style.border)
      if (hover === p.panel.id) {
        ctx.save()
        ctx.clip(path)
        ctx.strokeStyle = '#1b8cff'
        ctx.lineWidth = 12
        ctx.stroke(path)
        ctx.restore()
      }
    }
    if (reading) {
      const p = panels.find((q) => q.panel.id === reading!.id)
      ctx.fillStyle = `rgb(20 18 26 / ${reading.dim * 0.9})`
      ctx.beginPath()
      ctx.rect(-format.w, -format.h, format.w * 3, format.h * 3)
      if (p) {
        p.polygon.forEach((q, i) => (i ? ctx.lineTo(q.x, q.y) : ctx.moveTo(q.x, q.y)))
        ctx.closePath()
      }
      ctx.fill('evenodd')
    }
    // Balloons that hang together are drawn together.
    const groups = families(sprites.map((x) => x.e))
    let i = 0
    for (const g of groups) {
      const x = sprites[i]
      i += g.length
      if (x.grow <= 0.001) continue
      ctx.save()
      if (reading) ctx.globalAlpha = x.panel === reading.id ? 1 : 1 - reading.dim * 0.92
      ctx.translate(x.dx, x.dy)
      if (x.e.type === 'noise') {
        const n = picture(x.e.effect),
          c = x.e.at
        ctx.translate(c.x, c.y)
        ctx.scale(x.grow, x.grow)
        ctx.rotate((1 - x.grow) * -0.5)
        ctx.drawImage(n.canvas, -n.w / 2, -n.h / 2, n.w, n.h)
      } else {
        const from = (g as Balloon[]).find((b) => b.tip)?.tip ?? x.e.at
        ctx.translate(from.x, from.y)
        ctx.scale(x.grow, x.grow)
        ctx.translate(-from.x, -from.y)
        drawBalloons(ctx, g as Balloon[], style)
      }
      ctx.restore()
    }
    if (blade) scissors(blade)
  }
  const picture = (e: Effect) => {
    const key = `${e.text}|${e.size.toFixed(1)}|${s.toFixed(2)}`
    let n = noises.get(key)
    if (!n) {
      if (noises.size > 40) noises.clear()
      noises.set(key, (n = noisePicture(e, s * 1.4)))
    }
    return n
  }
  const scissors = ({ a, b, t, bad }: { a: P; b: P; t: number; bad?: boolean }) => {
    const p = { x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t },
      angle = Math.atan2(b.y - a.y, b.x - a.x),
      bite = 0.16 + 0.15 * Math.abs(Math.sin(Math.hypot(p.x - a.x, p.y - a.y) / 26))
    ctx.save()
    ctx.strokeStyle = bad ? '#ee3524' : INK
    ctx.lineWidth = 2.4
    ctx.setLineDash([9, 6])
    ctx.beginPath()
    ctx.moveTo(a.x, a.y)
    ctx.lineTo(p.x, p.y)
    ctx.stroke()
    ctx.setLineDash([])
    ctx.translate(p.x, p.y)
    ctx.rotate(angle)
    ctx.lineJoin = ctx.lineCap = 'round'
    for (const m of [1, -1]) {
      ctx.save()
      ctx.rotate(bite * m)
      ctx.beginPath()
      ctx.ellipse(-27, 9 * m, 11, 7.5, 0.5 * m, 0, 7)
      ctx.lineWidth = 9
      ctx.strokeStyle = INK
      ctx.stroke()
      ctx.lineWidth = 4.4
      ctx.strokeStyle = '#ee3524'
      ctx.stroke()
      ctx.beginPath()
      ctx.moveTo(-19, 4.4 * m)
      ctx.lineTo(24, -1.2 * m)
      ctx.quadraticCurveTo(12, -5.6 * m, -17, -1.6 * m)
      ctx.closePath()
      ctx.lineWidth = 4.4
      ctx.strokeStyle = INK
      ctx.stroke()
      ctx.fillStyle = '#fff'
      ctx.fill()
      ctx.restore()
    }
    ctx.beginPath()
    ctx.arc(-3, 0, 2.6, 0, 7)
    ctx.fillStyle = INK
    ctx.fill()
    ctx.restore()
  }

  // MARK: Pictures and looks
  const view = (p: Placed): Shown => {
    let v = shown.get(p.panel.id)
    if (!v) shown.set(p.panel.id, (v = { now: null, next: null, at: p.bounds, sharp: null, land: 1 }))
    return v
  }
  const inkPanel = (p: Placed) => {
    const v = view(p)
    v.at = p.bounds
    v.now = p.panel.picture ? inker.ink(p.panel.picture, p.bounds, look, s) : null
    v.sharp = null
    dirty = true
  }
  const inkAll = () => {
    const now = settled()
    for (const p of now) inkPanel(p)
  }
  const openAll = (t: Tree): Tree => ('panel' in t ? t : { ...t, open: 1, a: openAll(t.a), b: openAll(t.b) })
  /** The layout once every cut has opened. */
  const settled = () => layout(openAll(tree), frame(), style.gutter)
  const put = (asset: Asset, p: Placed) => {
    p.panel.picture = framed(asset, p.bounds)
    inkPanel(p)
    const v = view(p)
    if (D) {
      v.land = 1.12
      void run(v, { land: 1, duration: 0.55, ease: 'back.out(2)' })
    }
  }

  const setLook = async (to: Look, time = 0.75) => {
    mark(to)
    if (to === look && !wipe) return
    if (wipe) {
      gsap.killTweensOf(wipe)
      for (const v of shown.values())
        if (v.next) {
          v.now = v.next
          v.next = null
        }
      wipe = null
    }
    look = to
    const panels = settled().filter((p) => p.panel.picture)
    if (!D) {
      panels.forEach(inkPanel)
      return
    }
    for (const p of panels) {
      const v = view(p)
      v.next = inker.ink(p.panel.picture!, v.at, to, s)
      v.sharp = null
    }
    const mine = (wipe = { t: 0 })
    await run(mine, { t: 1, duration: time, ease: 'power2.inOut' })
    if (wipe === mine) {
      for (const v of shown.values())
        if (v.next) {
          v.now = v.next
          v.next = null
        }
      wipe = null
      dirty = true
    }
  }
  const mark = (to: Look) =>
    all<HTMLInputElement>('.looks input', el).forEach((i) => {
      i.checked = i.value === to
    })

  // MARK: Cutting
  const cutAt = async (id: number, cut: Cut) => {
    const { tree: next, at } = cutPanel(tree, id, cut)
    tree = next
    if (!at) return
    const kept = placed().find((p) => p.panel.id === id)
    await run(at, { open: 1, duration: 0.4, ease: 'back.out(2.4)' })
    if (kept?.panel.picture) {
      const p = placed().find((q) => q.panel.id === id)
      if (p) {
        p.panel.picture = framed(kept.panel.picture.asset, p.bounds)
        inkPanel(p)
      }
    }
    count()
  }
  const allowed = (p: Placed | null, a: P, b: P): Cut | null => {
    if (!p || placed().length >= 9 || Math.hypot(b.x - a.x, b.y - a.y) < 40) return null
    const cut = through(a, b, p.bounds)
    if (!cut) return null
    // Neither half may end up as a sliver.
    const halves = layout({ cut, a: { panel: blank() }, b: { panel: blank() }, open: 1 }, p.bounds, style.gutter)
    return halves.length === 2 &&
      halves.every((h) => h.bounds.w > 60 && h.bounds.h > 50 && area(h.polygon) > format.w * format.h * 0.02)
      ? cut
      : null
  }
  const count = () => {
    const n = settled().length
    if (touched.has('cut')) tell(n === 1 ? 'One panel. Drag across it to cut it.' : `${n} panels.`)
    describe()
  }

  // MARK: Words
  const marks = () => {
    const rows = script.value.split('\n'),
      m = read(script.value).marks
    colored.replaceChildren(
      ...rows.flatMap((r, i) => {
        const c = m[i]?.colon || r.length,
          a = document.createElement('span')
        a.className = m[i]?.mark ?? 'plain'
        a.textContent = r.slice(0, m[i]?.mark === 'plain' ? r.length : c)
        return [a, document.createTextNode((m[i]?.mark === 'plain' ? '' : r.slice(c)) + '\n')]
      }),
    )
    colored.scrollTop = script.scrollTop
  }
  const letterAll = (animate = true) => {
    const { panels } = read(script.value),
      before = sprites,
      next: Sprite[] = []
    settled().forEach((p, i) => {
      const lines: Line[] = panels[i] ?? [],
        key = JSON.stringify([lines, p.bounds, p.panel.picture?.asset.id]),
        old = before.filter((x) => x.panel === p.panel.id)
      if (old.length && old[0].key === key) {
        next.push(...old)
        return
      }
      let k = 0
      for (const e of letter(p, lines, style)) {
        // The same line, a little longer, slides to its new place. A new one pops up.
        const twin = old.filter((x) => x.e.type === e.type)[e.type === 'noise' ? 0 : k++],
          x: Sprite = { e, panel: p.panel.id, grow: 1, dx: 0, dy: 0, key }
        const same =
          twin &&
          (e.type === 'noise'
            ? twin.e.type === 'noise' && twin.e.effect.text === e.effect.text
            : twin.e.type === 'balloon' && twin.e.kind === e.kind)
        if (animate && D) {
          if (same) {
            x.grow = twin.grow
            x.dx = twin.e.at.x + twin.dx - e.at.x
            x.dy = twin.e.at.y + twin.dy - e.at.y
            void run(x, { dx: 0, dy: 0, grow: 1, duration: 0.4, ease: 'power3.out' })
          } else {
            x.grow = 0
            void run(x, { grow: 1, duration: 0.55, ease: 'back.out(2.1)' })
          }
        }
        next.push(x)
      }
    })
    sprites = next
    dirty = true
  }
  /** Changes the noise in the script: in the panel that has one, or else in the second. */
  const setNoise = (text: string) => {
    const rows = script.value.split('\n'),
      at = rows.findIndex((r) => /^\s*(sfx|fx|sound)\s*:/i.test(r)),
      line = `SFX: ${text}`
    if (at >= 0) {
      if (text) rows[at] = line
      else rows.splice(at, 1)
    } else if (text) {
      const heads = rows.flatMap((r, i) => (/^\s*panel\b/i.test(r) ? [i] : [])),
        h = heads[Math.min(1, heads.length - 1)]
      rows.splice(h === undefined ? rows.length : h + 1, 0, line)
    }
    script.value = rows.join('\n')
    marks()
    letterAll()
  }
  const bang = () => {
    if (D)
      gsap.fromTo(
        shake,
        { x: 0, y: 0 },
        {
          keyframes: { x: [0, -8, 7, -5, 3, 0], y: [0, 6, -5, 3, -2, 0] },
          duration: 0.42,
          ease: 'none',
          delay: 0.08,
          onUpdate: () => {
            dirty = true
          },
        },
      )
  }
  const describe = () => {
    const { panels } = read(script.value)
    canvas.setAttribute(
      'aria-label',
      `Your page. ${settled()
        .map(
          (p, i) =>
            `Panel ${i + 1}: ${p.panel.picture?.asset.name ?? 'empty'}${(panels[i] ?? []).map((l) => `. ${l.kind === 'sfx' ? 'Noise' : l.kind === 'caption' ? 'Caption' : l.speaker}: ${l.text.replaceAll('*', '')}`).join('')}`,
        )
        .join('. ')}`,
    )
  }

  // MARK: What each step does by itself when nobody has done it yet
  /** The cuts of the ready-made layout, as lines across the page. */
  const lines = () => {
    let t: Tree = { panel: blank() }
    return format.cuts.map((c, i) => {
      const p = layout(t, frame(), style.gutter)[format.order[i]]
      t = openAll(cutPanel(t, p.panel.id, c).tree)
      return stroke(c, p.bounds)
    })
  }
  const stroke = (c: Cut, r: Box): { a: P; b: P } =>
    c.across
      ? { a: { x: r.x - 14, y: r.y + r.h * c.start }, b: { x: r.x + r.w + 14, y: r.y + r.h * c.end } }
      : { a: { x: r.x + r.w * c.start, y: r.y - 14 }, b: { x: r.x + r.w * c.end, y: r.y + r.h + 14 } }
  const fresh = () =>
    format.cuts.reduce<Tree>(
      (t, c, i) => openAll(cutPanel(t, layout(t, frame(), style.gutter)[format.order[i]].panel.id, c).tree),
      { panel: blank() },
    )
  const empties = () => settled().filter((p) => !p.panel.picture)
  /** The result of a step without the show. */
  const complete = async (x: Step) => {
    done.add(x)
    if (x === 'cut' && !touched.has(x)) {
      blade = null
      tree = fresh()
      shown.clear()
      sprites = []
    }
    if (x === 'fill')
      for (const [i, p] of settled().entries())
        if (!p.panel.picture) {
          p.panel.picture = framed(await sample(samples[i % 4]), p.bounds)
          inkPanel(p)
        }
    if (x === 'look' && !touched.has(x)) {
      look = 'ink'
      mark(look)
      inkAll()
    }
    if (x === 'say' && !touched.has(x)) {
      script.value = SCRIPT
      marks()
      letterAll(false)
    }
    if (x === 'noise' && !touched.has(x)) {
      sound.value = 'KLANG!'
      setNoise('KLANG!')
    }
    describe()
    dirty = true
  }
  const shows: Record<Step, (mine: () => boolean) => Promise<void>> = {
    cut: async (mine) => {
      await wait(0.35)
      for (const [i, line] of lines().entries()) {
        if (!mine()) return
        blade = { ...line, t: 0 }
        await run(blade, { t: 1, duration: 0.62, ease: 'power1.inOut' })
        if (!mine()) return
        blade = null
        await cutAt(settled()[format.order[i]].panel.id, format.cuts[i])
        await wait(0.12)
      }
    },
    fill: async (mine) => {
      await wait(0.2)
      for (const [i, p] of empties().entries()) {
        if (!mine()) return
        const id = samples[i % 4],
          snap = one<HTMLElement>(`.snap[data-photo="${id}"]`, el),
          flying = fly(one('img', snap) as HTMLImageElement, snap.getBoundingClientRect(), p)
        void Promise.all([sample(id), flying]).then(([asset]) => {
          if (mine() && !p.panel.picture) put(asset, p)
        })
        await wait(0.24)
      }
      await wait(0.8)
    },
    look: async (mine) => {
      for (const l of ['newsprint', 'noir', 'pop', 'ink'] as Look[]) {
        if (!mine()) return
        await setLook(l, 0.7)
        await wait(0.42)
      }
    },
    say: async (mine) => {
      script.value = ''
      marks()
      for (let i = 0; i <= SCRIPT.length; i++) {
        if (!mine()) return
        script.value = SCRIPT.slice(0, i)
        if (i % 4 === 0 || SCRIPT[i - 1] === '\n') {
          marks()
          script.scrollTop = 1e5
          colored.scrollTop = script.scrollTop
        }
        if (SCRIPT[i] === '\n' || i === SCRIPT.length) letterAll()
        if (i % 4 === 0) await wait(1 / 60)
      }
      marks()
    },
    noise: async (mine) => {
      sound.value = ''
      for (const c of 'KLANG!') {
        if (!mine()) return
        sound.value += c
        await wait(0.09)
      }
      setNoise('KLANG!')
      bang()
      await wait(0.5)
    },
    read: async (mine) => {
      await wait(0.4)
      if (mine()) await tour(mine)
    },
  }
  /** A photo on its way from the tray to its panel. */
  const fly = (img: HTMLImageElement, from: DOMRect, p: Placed) =>
    new Promise<void>((go) => {
      if (!D) {
        go()
        return
      }
      const c = canvas.getBoundingClientRect(),
        k = c.width / format.w,
        b = p.bounds,
        at = { x: c.x + b.x * k, y: c.y + b.y * k, w: b.w * k, h: b.h * k },
        ghost = document.createElement('div')
      ghost.className = 'ghost'
      ghost.style.cssText = `left:${at.x}px;top:${at.y}px;width:${at.w}px;height:${at.h}px;background-image:url("${img.currentSrc || img.src}")`
      document.body.append(ghost)
      const z = Math.max(from.width / at.w, from.height / at.h),
        d = { x: from.x + from.width / 2 - at.x - at.w / 2, y: from.y + from.height / 2 - at.y - at.h / 2 }
      gsap
        .timeline({
          onComplete: () => {
            ghost.remove()
            go()
          },
        })
        .fromTo(
          ghost,
          { x: d.x, scale: z, rotate: -9 },
          { x: 0, scale: 1, rotate: 0, duration: 0.62, ease: 'power2.inOut' },
          0,
        )
        .fromTo(ghost, { y: d.y }, { y: 0, duration: 0.62, ease: 'back.in(1.1)' }, 0)
    })

  // MARK: Reading panel by panel
  const tour = async (mine: () => boolean) => {
    const panels = settled()
    reading = { id: panels[0].panel.id, dim: 0 }
    table.classList.add('reading')
    for (const [i, p] of panels.entries()) {
      if (!mine()) break
      const b = p.bounds,
        k = Math.min((format.w * 0.95) / b.w, (format.h * 0.93) / b.h),
        v = view(p),
        c = middle(b)
      if (p.panel.picture && k > 1.15) v.sharp = inker.ink(p.panel.picture, b, look, Math.min(s * k, 2600 / b.w))
      if (i) {
        void run(reading, { dim: 0.8, duration: 0.2 })
      }
      gsap.delayedCall(i ? 0.22 * D : 0, () => {
        if (reading) {
          reading.id = p.panel.id
          tell(`Panel ${i + 1} of ${panels.length}`)
        }
      })
      void run(reading, { dim: 1, duration: 0.5, delay: i ? 0.2 * D : 0 })
      await run(eye, { x: c.x - format.w / 2, y: c.y - format.h / 2, k, duration: 0.85, ease: 'power3.inOut' })
      await wait(1.25)
    }
    const last = reading
    if (last) void run(last, { dim: 0, duration: 0.7 })
    await run(eye, { x: 0, y: 0, k: 1, duration: 0.8, ease: 'power3.inOut' })
    if (reading === last) reading = null
    for (const v of shown.values()) v.sharp = null
    table.classList.remove('reading')
    hint()
    dirty = true
  }
  const stopReading = () => {
    if (!reading) return
    gsap.killTweensOf([eye, reading])
    reading = null
    table.classList.remove('reading')
    void run(eye, { x: 0, y: 0, k: 1, duration: 0.35, ease: 'power3.out' })
  }

  // MARK: Going from step to step
  let queue: Promise<void> = Promise.resolve()
  const go = (to: Step) => {
    if (to === step && live) return
    live = true
    step = to
    el.dataset.step = to
    table.dataset.step = to
    const mine = ++turn
    stopReading()
    hint()
    all('.step', el).forEach((n) => n.classList.toggle('now', n.dataset.step === to))
    queue = queue.then(async () => {
      if (mine !== turn) return
      for (const x of steps.slice(0, steps.indexOf(to)))
        if (!done.has(x) || busy === x) {
          await complete(x)
          busy = null
        }
      if (done.has(to)) return
      done.add(to)
      busy = to
      void shows[to](() => mine === turn).then(() => {
        if (mine === turn) {
          busy = null
          describe()
        }
      })
    })
  }
  let busy: Step | null = null
  /** Somebody takes over: whatever was playing jumps to its end. */
  const take = async (x: Step) => {
    turn++
    stopReading()
    await queue
    for (const y of steps.slice(0, steps.indexOf(x))) if (!done.has(y) || busy === y) await complete(y)
    if (busy) {
      const b = busy
      busy = null
      if (b !== x || !touched.has(x)) await complete(b)
    }
    touched.add(x)
    done.add(x)
  }

  // MARK: Hands on
  const at = (e: PointerEvent): P => {
    const r = canvas.getBoundingClientRect()
    return { x: ((e.clientX - r.x) / r.width) * format.w, y: ((e.clientY - r.y) / r.height) * format.h }
  }
  const under = (p: P) =>
    [...sprites].reverse().find(({ e }) => {
      const w = e.type === 'balloon' ? e.text.w : picture(e.effect).w * 0.8,
        h = e.type === 'balloon' ? e.text.h : picture(e.effect).h * 0.8
      return Math.abs(p.x - e.at.x) < w / 2 && Math.abs(p.y - e.at.y) < h / 2
    })
  canvas.addEventListener('pointerdown', async (e) => {
    if (e.button || reading) return
    const from = at(e),
      grabbed = under(from)
    if (grabbed && step !== 'cut') {
      // Balloons and noises can be dragged anywhere. The tail keeps pointing at whoever speaks.
      e.preventDefault()
      canvas.setPointerCapture(e.pointerId)
      table.classList.add('holding')
      let last = from
      const group =
        grabbed.e.type === 'balloon'
          ? families(sprites.map((x) => x.e)).find((g) => g.includes(grabbed.e))!
          : [grabbed.e]
      const move = (m: PointerEvent) => {
        const p = at(m)
        for (const x of group)
          x.at = {
            x: Math.max(0, Math.min(format.w, x.at.x + p.x - last.x)),
            y: Math.max(0, Math.min(format.h, x.at.y + p.y - last.y)),
          }
        last = p
        dirty = true
      }
      const up = () => {
        canvas.removeEventListener('pointermove', move)
        table.classList.remove('holding')
      }
      canvas.addEventListener('pointermove', move)
      canvas.addEventListener('pointerup', up, { once: true })
      canvas.addEventListener('pointercancel', up, { once: true })
      return
    }
    if (step !== 'cut') return
    e.preventDefault()
    canvas.setPointerCapture(e.pointerId)
    if (busy === 'cut') {
      turn++
      busy = null
      blade = null
    }
    touched.add('cut')
    done.add('cut')
    const mine = (blade = { a: from, b: from, t: 1 } as NonNullable<typeof blade>)
    const move = (m: PointerEvent) => {
      mine.b = at(m)
      mine.bad = !allowed(crossed(settled(), mine.a, mine.b), mine.a, mine.b)
      dirty = true
    }
    const up = () => {
      canvas.removeEventListener('pointermove', move)
      blade = null
      dirty = true
      const p = crossed(settled(), mine.a, mine.b),
        cut = allowed(p, mine.a, mine.b)
      if (p && cut)
        void cutAt(p.panel.id, cut).then(() => {
          if (done.has('fill')) void complete('fill')
        })
    }
    canvas.addEventListener('pointermove', move)
    canvas.addEventListener('pointerup', up, { once: true })
    canvas.addEventListener(
      'pointercancel',
      () => {
        canvas.removeEventListener('pointermove', move)
        blade = null
        dirty = true
      },
      { once: true },
    )
  })
  canvas.addEventListener('pointermove', (e) => {
    if (e.buttons) return
    canvas.style.cursor = step === 'cut' ? 'crosshair' : under(at(e)) ? 'grab' : ''
  })

  one('.cutter', el).addEventListener('click', async () => {
    await take('cut')
    const p = settled().sort((a, b) => area(b.polygon) - area(a.polygon))[0],
      b = p.bounds,
      lean = (Math.random() - 0.5) * 0.12,
      m = 0.44 + Math.random() * 0.12
    const cut: Cut = { across: b.h * 1.25 > b.w, start: m + lean, end: m - lean },
      way = stroke(cut, b)
    if (!allowed(p, way.a, way.b)) {
      tell('Nine panels are plenty for one page.')
      return
    }
    blade = { ...way, t: 0 }
    await run(blade, { t: 1, duration: 0.45 })
    blade = null
    await cutAt(p.panel.id, cut)
    if (done.has('fill')) await complete('fill')
  })
  one('.over', el).addEventListener('click', async () => {
    turn++
    await queue
    busy = null
    blade = null
    touched.add('cut')
    done.clear()
    done.add('cut')
    for (const x of ['fill', 'look', 'say', 'noise'] as Step[]) touched.delete(x)
    tree = { panel: blank() }
    shown.clear()
    sprites = []
    look = 'original'
    mark(look)
    script.value = ''
    marks()
    sound.value = ''
    count()
    dirty = true
  })

  const drop = async (asset: Asset, target?: Placed) => {
    const p = target ?? empties()[0] ?? settled()[settled().length - 1]
    put(asset, p)
    letterAll()
    tell(`${asset.name}, in panel ${settled().findIndex((q) => q.panel.id === p.panel.id) + 1}.`)
    describe()
  }
  all<HTMLElement>('.snap[data-photo]', el).forEach((snap) => {
    const img = one<HTMLImageElement>('img', snap),
      id = snap.dataset.photo as (typeof samples)[number]
    let dragged = false
    snap.addEventListener('click', async () => {
      if (dragged) {
        dragged = false
        return
      }
      await take('fill')
      const p = empties()[0] ?? settled()[0]
      await fly(img, snap.getBoundingClientRect(), p)
      void drop(await sample(id), p)
    })
    snap.addEventListener('pointerdown', (e) => {
      if (e.button || e.pointerType === 'touch') return
      const from = { x: e.clientX, y: e.clientY }
      let ghost: HTMLElement | null = null
      const target = (m: PointerEvent) => {
        const q = at(m)
        return settled().find((p) => contains(p.polygon, q))
      }
      const move = (m: PointerEvent) => {
        if (!ghost) {
          if (Math.hypot(m.clientX - from.x, m.clientY - from.y) < 6) return
          void take('fill')
          const r = snap.getBoundingClientRect()
          ghost = document.createElement('div')
          ghost.className = 'ghost held'
          ghost.style.cssText = `width:${r.width}px;height:${r.height}px;background-image:url("${img.currentSrc || img.src}")`
          document.body.append(ghost)
        }
        ghost.style.left = `${m.clientX}px`
        ghost.style.top = `${m.clientY}px`
        hover = target(m)?.panel.id ?? -1
        dirty = true
      }
      const up = async (m: PointerEvent) => {
        removeEventListener('pointermove', move)
        removeEventListener('pointerup', up)
        if (!ghost) return
        ghost.remove()
        hover = -1
        dirty = true
        dragged = true
        setTimeout(() => {
          dragged = false
        }, 50)
        const p = target(m)
        if (p) void drop(await sample(id), p)
      }
      addEventListener('pointermove', move)
      addEventListener('pointerup', up)
    })
    img.draggable = false
  })
  const own = async (files: Iterable<File>, target?: Placed) => {
    const pictures = [...files].filter((f) => f.type.startsWith('image/')).slice(0, 9)
    if (!pictures.length) return
    await take('fill')
    let p = target
    for (const f of pictures) {
      try {
        await drop(await personal(f), p)
      } catch {
        tell('That picture could not be opened.')
      }
      p = undefined
    }
  }
  const file = one<HTMLInputElement>('.snap input', el)
  file.addEventListener('change', () => {
    void own(file.files ?? [])
    file.value = ''
  })
  table.addEventListener('dragover', (e) => {
    if (e.dataTransfer?.types.includes('Files')) {
      e.preventDefault()
      const q = at(e as unknown as PointerEvent),
        id = settled().find((p) => contains(p.polygon, q))?.panel.id ?? -1
      if (id !== hover) {
        hover = id
        dirty = true
      }
    }
  })
  table.addEventListener('dragleave', () => {
    hover = -1
    dirty = true
  })
  table.addEventListener('drop', (e) => {
    if (!e.dataTransfer?.files.length) return
    e.preventDefault()
    hover = -1
    const q = at(e as unknown as PointerEvent)
    void own(
      e.dataTransfer.files,
      settled().find((p) => contains(p.polygon, q)),
    )
  })

  all<HTMLInputElement>('.looks input', el).forEach((i) =>
    i.addEventListener('change', async () => {
      const to = i.value as Look
      await take('look')
      await setLook(to)
      tell(`${one('span', i.parentElement!).textContent}.`)
    }),
  )
  let typing = 0
  script.addEventListener('focus', () => {
    if (busy === 'say' || !done.has('say')) void take('say')
  })
  script.addEventListener('input', () => {
    touched.add('say')
    marks()
    clearTimeout(typing)
    typing = window.setTimeout(() => {
      letterAll()
      describe()
      const sfx = read(script.value)
        .panels.flat()
        .find((l) => l.kind === 'sfx')
      sound.value = sfx?.text ?? ''
    }, 90)
  })
  script.addEventListener(
    'scroll',
    () => {
      colored.scrollTop = script.scrollTop
    },
    { passive: true },
  )
  sound.addEventListener('focus', () => {
    if (busy === 'noise' || !done.has('noise')) void take('noise')
  })
  sound.addEventListener('input', () => {
    touched.add('noise')
    clearTimeout(typing)
    typing = window.setTimeout(() => {
      setNoise(sound.value.trim())
      if (sound.value.trim()) bang()
      describe()
    }, 110)
  })
  all<HTMLButtonElement>('.sounds button', el).forEach((b) =>
    b.addEventListener('click', async () => {
      await take('noise')
      sound.value = b.dataset.sound!
      setNoise('')
      sprites = sprites.filter((x) => x.e.type !== 'noise')
      setNoise(sound.value)
      bang()
      describe()
    }),
  )
  one('.reader', el).addEventListener('click', async () => {
    await take('read')
    const mine = ++turn
    void tour(() => mine === turn)
  })
  addEventListener('keydown', (e) => {
    if (e.key === 'Escape' && reading) {
      turn++
      stopReading()
    }
  })
  one('.keep', el).addEventListener('click', async () => {
    await take('read')
    const scale = 3,
      sheet = document.createElement('canvas')
    sheet.width = format.w * scale
    sheet.height = format.h * scale
    const c = sheet.getContext('2d')!
    c.fillStyle = '#fff'
    c.fillRect(0, 0, sheet.width, sheet.height)
    c.scale(scale, scale)
    for (const p of settled()) {
      if (p.panel.picture) {
        c.save()
        c.clip(new Path2D(trace(p.polygon, 2)))
        c.drawImage(inker.ink(p.panel.picture, p.bounds, look, scale), p.bounds.x, p.bounds.y, p.bounds.w, p.bounds.h)
        c.restore()
      }
      drawBorder(c, p.polygon, style.border)
    }
    for (const g of families(sprites.map((x) => x.e)))
      if (g[0].type === 'noise') {
        const n = noisePicture(g[0].effect, scale)
        c.drawImage(n.canvas, g[0].at.x - n.w / 2, g[0].at.y - n.h / 2, n.w, n.h)
      } else drawBalloons(c, g as Balloon[], style)
    sheet.toBlob((blob) => {
      if (!blob) return
      const a = document.createElement('a')
      a.href = URL.createObjectURL(blob)
      a.download = 'my-comic.png'
      a.click()
      setTimeout(() => URL.revokeObjectURL(a.href), 4000)
      tell('Saved as my-comic.png.')
    }, 'image/png')
  })

  // MARK: The little pictures on the buttons
  const small = await sample('startled'),
    dpr = Math.min(devicePixelRatio, 2)
  all('.looks label', el).forEach((l) => {
    const c = one<HTMLCanvasElement>('canvas', l),
      box = { x: 0, y: 0, w: 132, h: 88 },
      art = inker.ink(
        { asset: small, center: { x: 0.5, y: 0.49 }, zoom: 1.7 },
        box,
        one<HTMLInputElement>('input', l).value as Look,
        dpr,
      )
    c.width = art.width
    c.height = art.height
    c.getContext('2d')!.drawImage(art, 0, 0)
  })
  all<HTMLButtonElement>('.sounds button', el).forEach((b) => {
    const e = effect(b.dataset.sound!),
      n = noisePicture(
        { ...e, size: 26, line: 1.7, depth: e.depth * 0.45, burst: null, halo: e.halo === '#ffffff' ? null : e.halo },
        dpr,
      )
    n.canvas.style.width = `${n.w}px`
    b.replaceChildren(n.canvas)
  })

  // MARK: Size
  const fit = () => {
    const w = table.clientWidth
    if (!w) return
    const kind = narrow.matches ? formats.tall : formats.wide,
      changed = kind !== format
    canvas.width = Math.round(w * dpr)
    canvas.height = Math.round((w * dpr * kind.h) / kind.w)
    s = canvas.width / kind.w
    noises.clear()
    if (changed) {
      format = kind
      style = kind.style
      touched.delete('cut')
      if (done.has('cut')) {
        tree = fresh()
        shown.clear()
        if (done.has('fill')) void complete('fill').then(() => letterAll(false))
      } else tree = { panel: blank() }
    }
    inkAll()
    letterAll(false)
    dirty = true
  }
  fit()
  sized(table, fit)
  el.classList.add('live')
  gsap.ticker.add(() => {
    if (dirty) {
      dirty = false
      draw()
    }
  })

  all('.step', el).forEach((n) =>
    ScrollTrigger.create({
      trigger: n,
      start: 'top 62%',
      end: 'bottom 62%',
      onToggle: (t) => {
        if (t.isActive) go(n.dataset.step as Step)
      },
    }),
  )
  ScrollTrigger.create({
    trigger: el,
    start: 'top 55%',
    once: true,
    onEnter: () => {
      if (!live) go('cut')
    },
  })
  count()
}
