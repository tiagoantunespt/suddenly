import { AnimatePresence, motion } from 'motion/react'
import {
  type PointerEvent,
  type ReactNode,
  useCallback,
  useEffect,
  useLayoutEffect,
  useMemo,
  useRef,
  useState,
} from 'react'
import { file, post } from '../lib/api'
import type { FullBook, Letter } from '../lib/types'
import { Icon } from '../ui/icons'
import { base, Camera, loose, type Shot, shot, stops, type View } from './camera'
import './reader.css'

const calm = () => matchMedia('(prefers-reduced-motion: reduce)').matches
const slow = (text: string) => 520 + Math.min(3200, text.split(/\s+/).filter(Boolean).length * 230)

type Props = {
  book: FullBook
  handle: string
  back: string
  from?: { x: number; y: number }
  onClose?: () => void
  end: (again: () => void) => ReactNode
}

/** Reads a comic to you: the camera goes from panel to panel, the rest goes dark, and the balloons arrive one by one. */
export function Reader({ book, handle, back, from, onClose, end }: Props) {
  const rtl = book.rightToLeft,
    all = useMemo(() => stops(book.pages, rtl), [book, rtl])
  const [at, go] = useState(0),
    [whole, setWhole] = useState(false),
    [shown, show] = useState<Set<string>>(new Set()),
    [over, finish] = useState(false),
    [idle, rest] = useState(false),
    [alone, play] = useState(false),
    [first, begin] = useState(true)
  const root = useRef<HTMLDivElement>(null),
    sheet = useRef<HTMLDivElement>(null),
    dark = useRef<SVGPathElement>(null),
    camera = useRef<Camera>(null),
    view = useRef<View>({ width: 1, height: 1, top: 56, bottom: 56, side: 24 }),
    page = useRef(-1),
    told = useRef(false),
    shakes = useRef<HTMLDivElement>(null)
  const stop = all[at],
    p = book.pages[stop.page],
    b = base(p),
    id = (i: number) => `${stop.page}:${i}`

  // MARK: Camera
  const paint = useCallback((s: Shot) => {
    const v = view.current
    if (sheet.current) sheet.current.style.transform = `translate3d(${s.x}px, ${s.y}px, 0) scale(${s.k})`
    let d = `M0 0H${v.width}V${v.height}H0z`
    for (let i = 0; i < s.hole.length; i += 2)
      d += `${i ? 'L' : 'M'}${(s.hole[i] * s.k + s.x).toFixed(1)} ${(s.hole[i + 1] * s.k + s.y).toFixed(1)}`
    dark.current?.setAttribute('d', `${d}z`)
    dark.current?.setAttribute('fill-opacity', (s.dim * 0.93).toFixed(3))
  }, [])
  const aim = useCallback(
    (cut = false) => {
      camera.current ??= new Camera(paint, calm())
      const wide = whole || first || stop.panel === null
      camera.current.send(
        wide
          ? shot(p, null, null, view.current)
          : shot(p, p.panels[stop.panel!].box, p.panels[stop.panel!].points, view.current),
        cut,
      )
    },
    [p, stop, whole, first, paint],
  )
  useLayoutEffect(() => {
    const e = root.current!,
      size = () => {
        const small = e.clientWidth < 700
        view.current = {
          width: e.clientWidth,
          height: e.clientHeight,
          top: small ? 52 : 58,
          bottom: small ? 48 : 58,
          side: small ? 10 : 34,
        }
        aim(true)
      }
    const o = new ResizeObserver(size)
    o.observe(e)
    size()
    return () => o.disconnect()
  }, [aim])
  useLayoutEffect(() => {
    const fresh = page.current !== stop.page
    page.current = stop.page
    aim(fresh)
  }, [aim, stop.page])
  useEffect(() => () => camera.current?.stop(), [])
  // A new page is seen whole for a moment before going in.
  useEffect(() => {
    if (!first) return
    const t = setTimeout(() => begin(false), at === 0 ? 1100 : 620)
    return () => clearTimeout(t)
  }, [first, at])

  // MARK: Lettering
  const hidden = whole ? [] : stop.letters.filter((i) => !shown.has(id(i)))
  const reveal = useCallback((ids: string[]) => show((s) => new Set([...s, ...ids])), [])
  useEffect(() => {
    reveal(loose(p).map((i) => `${stop.page}:${i}`))
  }, [stop.page])
  useEffect(() => {
    if (first || whole || over || !hidden.length) return
    const i = stop.letters.indexOf(hidden[0]),
      before = i > 0 ? p.letters[stop.letters[i - 1]] : null
    const t = setTimeout(
      () => {
        reveal([id(hidden[0])])
        if (p.letters[hidden[0]].kind === 'effect' && !calm())
          shakes.current?.animate(
            [
              { transform: 'none' },
              { transform: 'translate(7px,-9px) rotate(.5deg)' },
              { transform: 'translate(-8px,6px) rotate(-.4deg)' },
              { transform: 'translate(4px,-3px)' },
              { transform: 'none' },
            ],
            { duration: 300, delay: 70 },
          )
      },
      before ? slow(before.text) * 0.62 : 430,
    )
    return () => clearTimeout(t)
  }, [hidden.length, at, first, whole, over])

  // MARK: Going on
  const move = useCallback(
    (to: number) => {
      if (to >= all.length) {
        finish(true)
        play(false)
        if (!told.current) {
          told.current = true
          post('/api/public/visit', { handle, slug: book.slug, finished: true }).catch(() => {})
        }
        return
      }
      if (to < 0) return
      finish(false)
      if (all[to].page !== all[at].page) begin(true)
      // Going back, everything that was said stays said.
      if (to < at) reveal(all.slice(0, to + 1).flatMap((s) => s.letters.map((i) => `${s.page}:${i}`)))
      go(to)
    },
    [all, at],
  )
  const next = useCallback(() => {
    if (over) return
    if (first) {
      begin(false)
      return
    }
    if (hidden.length && !whole) {
      hidden.forEach((i, n) => setTimeout(() => reveal([id(i)]), n * 90))
      return
    }
    if (whole) {
      const n = all.findIndex((s, i) => i > at && s.page > stop.page)
      move(n < 0 ? all.length : n)
    } else move(at + 1)
  }, [at, hidden, whole, over, first, move])
  const previous = useCallback(() => {
    if (over) {
      finish(false)
      return
    }
    if (whole) {
      const q = stop.page - 1
      if (q >= 0) move(all.findIndex((s) => s.page === q))
    } else move(at - 1)
  }, [at, whole, over, move])
  useEffect(() => {
    if (!alone || over || first || hidden.length) return
    const last = stop.letters.at(-1),
      t = setTimeout(next, last === undefined ? 1700 : slow(p.letters[last].text) + 500)
    return () => clearTimeout(t)
  }, [alone, over, first, hidden.length, at])
  useEffect(() => {
    post('/api/public/visit', { handle, slug: book.slug }).catch(() => {})
  }, [])
  // The next page is ready before it is needed.
  useEffect(() => {
    const q = book.pages[stop.page + 1]
    if (q)
      for (const f of [q.art ?? q.image, ...q.letters.map((l) => l.image)])
        new Image().src = file(f, f === (q.art ?? q.image) ? 'l' : 'm')
  }, [stop.page])

  const full = () => {
    if (document.fullscreenElement) document.exitFullscreen()
    else root.current?.requestFullscreen?.().catch(() => {})
  }
  const again = () => {
    show(new Set())
    finish(false)
    setWhole(false)
    begin(true)
    go(0)
  }
  useEffect(() => {
    const keys = (e: KeyboardEvent) => {
      if (e.metaKey || e.ctrlKey || e.altKey) return
      const onButton = (e.target as HTMLElement).closest?.('button, a')
      if ((e.key === ' ' || e.key === 'Enter') && onButton) return
      const f = (
        {
          ArrowRight: rtl ? previous : next,
          ArrowLeft: rtl ? next : previous,
          ArrowDown: next,
          ArrowUp: previous,
          ' ': next,
          Enter: next,
          PageDown: next,
          PageUp: previous,
          Home: again,
          End: () => move(all.length - 1),
          f: full,
          p: () => setWhole((w) => !w),
          Escape: () => {
            if (!document.fullscreenElement) onClose?.()
          },
        } as Record<string, () => void>
      )[e.key]
      if (f) {
        e.preventDefault()
        f()
      }
    }
    addEventListener('keydown', keys)
    return () => removeEventListener('keydown', keys)
  }, [next, previous, move])
  useEffect(() => {
    let t = 0
    const wake = () => {
      rest(false)
      clearTimeout(t)
      t = window.setTimeout(() => rest(true), 2600)
    }
    wake()
    const e = root.current!
    e.addEventListener('pointermove', wake)
    e.addEventListener('focusin', wake)
    return () => {
      clearTimeout(t)
      e.removeEventListener('pointermove', wake)
      e.removeEventListener('focusin', wake)
    }
  }, [])
  useEffect(() => {
    document.documentElement.style.overflow = 'hidden'
    root.current?.focus({ preventScroll: true })
    return () => {
      document.documentElement.style.overflow = ''
    }
  }, [])

  // MARK: Fingers
  const down = useRef<{ x: number; y: number } | null>(null)
  const up = (e: PointerEvent) => {
    const d = down.current
    down.current = null
    if (!d || over || (e.target as HTMLElement).closest('button, a')) return
    const dx = e.clientX - d.x,
      r = root.current!.getBoundingClientRect(),
      x = (e.clientX - r.x) / r.width
    if (Math.abs(dx) > 46) {
      dx < 0 !== rtl ? next() : previous()
      return
    }
    if (whole) {
      // Tapping a panel goes to it.
      const s = camera.current?.now
      if (s) {
        const px = (e.clientX - r.x - s.x) / s.k / b.w,
          py = (e.clientY - r.y - s.y) / s.k / b.h,
          n = all.findIndex(
            (q) =>
              q.page === stop.page &&
              q.panel !== null &&
              (([a, c, w, h]) => px > a && px < a + w && py > c && py < c + h)(p.panels[q.panel].box),
          )
        if (n >= 0) {
          setWhole(false)
          go(n)
          return
        }
      }
    }
    ;(rtl ? 1 - x : x) < 0.26 ? previous() : next()
  }

  const perPage = book.pages.map((_, i) => all.filter((s) => s.page === i).length)
  return (
    <motion.div
      ref={root}
      className={`reader ${idle && !over ? 'idle' : ''}`}
      role="dialog"
      aria-modal="true"
      aria-label={book.title}
      tabIndex={-1}
      style={{ '--back': back } as object}
      initial={
        calm()
          ? { opacity: 0 }
          : { clipPath: `circle(0px at ${from?.x ?? innerWidth / 2}px ${from?.y ?? innerHeight / 2}px)` }
      }
      animate={
        calm()
          ? { opacity: 1 }
          : {
              clipPath: `circle(${Math.hypot(innerWidth, innerHeight)}px at ${from?.x ?? innerWidth / 2}px ${from?.y ?? innerHeight / 2}px)`,
            }
      }
      exit={
        calm()
          ? { opacity: 0 }
          : {
              clipPath: `circle(0px at ${from?.x ?? innerWidth / 2}px ${from?.y ?? innerHeight / 2}px)`,
              transition: { duration: 0.45, ease: [0.5, 0, 0.75, 0] },
            }
      }
      transition={{ duration: 0.8, ease: [0.16, 1, 0.3, 1] }}
      onPointerDown={(e) => {
        down.current = { x: e.clientX, y: e.clientY }
      }}
      onPointerUp={up}
    >
      <div className="table" ref={shakes}>
        <AnimatePresence initial={false}>
          <motion.div
            key={stop.page}
            className="turn"
            initial={{ opacity: 0, x: rtl ? -90 : 90 }}
            animate={{ opacity: 1, x: 0 }}
            exit={{ opacity: 0, x: rtl ? 90 : -90 }}
            transition={{ duration: calm() ? 0 : 0.42, ease: [0.16, 1, 0.3, 1] }}
          >
            <div
              className="sheet"
              ref={(e) => {
                if (e) {
                  sheet.current = e
                  if (camera.current?.now) paint(camera.current.now)
                }
              }}
              style={{ width: b.w, height: b.h }}
            >
              <img src={file(p.art ?? p.image, 'l')} width={b.w} height={b.h} alt="" draggable={false} />
              {p.letters.map((l, i) => (
                <Lettering key={i} l={l} on={whole || shown.has(id(i))} />
              ))}
            </div>
          </motion.div>
        </AnimatePresence>
        <svg className="dark">
          <path ref={dark} fillRule="evenodd" fill="var(--dark)" />
        </svg>
      </div>
      <p className="away" aria-live="polite">
        {over
          ? 'The end.'
          : `Page ${stop.page + 1}${stop.panel === null ? '' : `, panel ${stop.panel + 1}`}. ${stop.letters.map((i) => p.letters[i].text).join(' ')}`}
      </p>

      <header>
        {onClose ? (
          <button type="button" className="round" onClick={onClose} aria-label="Close the book">
            <Icon name="close" />
          </button>
        ) : (
          <span />
        )}
        <b>{book.title}</b>
        <div>
          <button
            type="button"
            className="round"
            aria-pressed={alone}
            aria-label={alone ? 'Stop turning by itself' : 'Let it turn by itself'}
            title="Let it turn by itself"
            onClick={() => {
              play(!alone)
              setWhole(false)
            }}
          >
            {alone ? (
              <svg width="20" height="20" viewBox="0 0 20 20" fill="currentColor">
                <rect x="5.500" y="4.500" width="3" height="11" rx="1" />
                <rect x="11.500" y="4.500" width="3" height="11" rx="1" />
              </svg>
            ) : (
              <Icon name="play" />
            )}
          </button>
          <button
            type="button"
            className="round"
            aria-pressed={whole}
            aria-label="Whole pages"
            title="Whole pages (P)"
            onClick={() => {
              setWhole(!whole)
              play(false)
            }}
          >
            <Icon name="panels" />
          </button>
          {document.fullscreenEnabled && (
            <button type="button" className="round" aria-label="Full screen" title="Full screen (F)" onClick={full}>
              <Icon name="full" />
            </button>
          )}
        </div>
      </header>
      <nav aria-label="Pages" style={{ direction: rtl ? 'rtl' : 'ltr' }}>
        {book.pages.map((_, i) => {
          const start = perPage.slice(0, i).reduce((a, c) => a + c, 0),
            done = over ? 1 : i < stop.page ? 1 : i > stop.page ? 0 : (at - start + 1) / perPage[i]
          return (
            <button
              key={i}
              type="button"
              style={{ flexGrow: perPage[i] }}
              aria-label={`Page ${i + 1}`}
              aria-current={i === stop.page ? 'page' : undefined}
              onClick={() => move(start)}
            >
              <i style={{ transform: `scaleX(${done})`, transformOrigin: rtl ? '100% 0' : '0 0' }} />
            </button>
          )
        })}
      </nav>
      <AnimatePresence>
        {over && (
          <motion.div
            className="over"
            initial={{ opacity: 0 }}
            animate={{ opacity: 1 }}
            exit={{ opacity: 0 }}
            transition={{ duration: 0.35 }}
          >
            {end(again)}
          </motion.div>
        )}
      </AnimatePresence>
    </motion.div>
  )
}

/** Captions slide in, noises land, and the rest is said. */
function Lettering({ l, on }: { l: Letter; on: boolean }) {
  const [x, y, w, h] = l.box
  return (
    <img
      className={`letter ${l.kind} ${on ? 'on' : ''}`}
      src={file(l.image, 'm')}
      alt=""
      draggable={false}
      style={{ left: `${x * 100}%`, top: `${y * 100}%`, width: `${w * 100}%`, height: `${h * 100}%` }}
    />
  )
}
