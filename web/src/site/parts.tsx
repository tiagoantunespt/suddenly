import { type CSSProperties, type ReactNode, useEffect, useId, useLayoutEffect, useRef, useState } from 'react'
import { Mark } from '../app/Mark'
import { Book } from '../book/Book'
import { crop, dice, dress, over, rimOf, seed } from '../book/look'
import { file, post, words } from '../lib/api'
import { BODY, FONTS, fit, font, useFont } from '../lib/fonts'
import type { Owner, Book as Shelved } from '../lib/types'
import { Icon } from '../ui/icons'
import { Button, complain, Dialog, Field, say } from '../ui/kit'
import { useSpan } from '../ui/span'
import type { Laid } from './designs'

export const skin = (l: Laid) =>
  ({
    '--b': l.colors.back,
    '--i': l.colors.ink,
    '--a': l.colors.accent,
    '--p': l.colors.paper,
    '--display': FONTS[l.display].css,
    '--heavy': FONTS[l.display].weight,
    '--caps': FONTS[l.display].caps ? 'uppercase' : 'none',
    '--body': BODY[l.body].css,
    '--on-a': over(l.colors.accent),
    '--rim': rimOf(l.colors.ink),
  }) as CSSProperties
export const at = (o: Owner, b: Pick<Shelved, 'slug'>) => `/@${o.handle}/${b.slug}`

/** A line of display type as large as its space allows, broken wherever that makes it largest. */
export function Fit({
  text,
  id,
  high,
  lines = 3,
  as: As = 'h1',
  className = '',
}: {
  text: string
  id: string
  high: number
  lines?: number
  as?: 'h1' | 'h2' | 'p' | 'div'
  className?: string
}) {
  const el = useRef<HTMLHeadingElement>(null),
    [w, set] = useState(0),
    ok = useFont(id)
  useLayoutEffect(() => {
    const e = el.current!,
      look = () => {
        const c = getComputedStyle(e)
        set(e.clientWidth - parseFloat(c.paddingLeft) - parseFloat(c.paddingRight))
      },
      o = new ResizeObserver(look)
    o.observe(e)
    look()
    return () => o.disconnect()
  }, [])
  const t = w ? fit(text, id, w * 0.97, high, lines) : null
  return (
    <As
      ref={el as never}
      className={`fit ${className}`}
      style={{
        fontFamily: font(id).css,
        fontWeight: font(id).weight,
        visibility: ok && t ? undefined : 'hidden',
        fontSize: t?.size,
        lineHeight: t ? `${t.lead}px` : undefined,
      }}
    >
      {t ? t.lines.map((l, i) => <span key={i}>{l.text} </span>) : text}
    </As>
  )
}

/** How many go in a row, so that the last row never holds just one. */
export const across = (n: number, most = 5) =>
  n <= most
    ? Math.max(n, 3)
    : ([most, most - 1, most - 2].find((c) => c > 1 && n % c === 0) ??
      [most, most - 1, most - 2].find((c) => n % c > 1) ??
      most)

/** Books facing you, with their names under them. */
export function Covers({
  all,
  owner,
  most = 5,
  taped,
  words = true,
  blank,
  row,
}: {
  all: Shelved[]
  owner: Owner
  most?: number
  taped?: boolean
  words?: boolean
  blank?: boolean /** Side by side, however narrow it gets. */
  row?: boolean
}) {
  const [el, w] = useSpan<HTMLUListElement>(),
    phone = w < 620,
    n = row ? all.length : phone ? 2 : across(all.length, most),
    gap = phone ? 18 : 34,
    room = Math.min([0, 300, 300, 300, 240, 200][n] ?? 200, (w - gap * (n - 1)) / n - (phone ? 6 : 0)),
    roll = dice(11),
    target = blank ? '_blank' : undefined
  return (
    <ul
      ref={el}
      className={`covers ${taped ? 'taped' : ''}`}
      style={{ '--n': n, '--gap': `${gap}px` } as CSSProperties}
    >
      {w > 0 &&
        all.map((b) => {
          const a = dress(b).aspect,
            tilt = (roll() - 0.5) * 6,
            to = at(owner, b)
          return (
            <li key={b.id} style={taped ? { rotate: `${tilt.toFixed(1)}deg` } : undefined}>
              <a href={to} target={target}>
                <Book
                  book={b}
                  author={owner.name}
                  width={Math.min(room, room * 1.24 * a)}
                  turn={taped ? 0 : 16}
                  className="peeks"
                  lively
                />
              </a>
              <div>
                <a href={to} target={target}>
                  <b>{b.title}</b>
                </a>
                {words && <small>{b.tagline || pages(b)}</small>}
              </div>
            </li>
          )
        })}
    </ul>
  )
}
export const pages = (b: Shelved) => `${b.pages} ${b.pages === 1 ? 'page' : 'pages'}`

/** The picture of a book’s cover, cut to a shape. */
export function Crop({
  book,
  aspect,
  size = 'm',
  className = '',
}: {
  book: Pick<Shelved, 'cover' | 'title' | 'look'>
  aspect: number
  size?: 's' | 'm' | 'l'
  className?: string
}) {
  const c = book.look.cover ?? {},
    [x, y, w, h] = crop(book.cover, aspect, 1, c.x ?? 0, c.y ?? 0)
  return (
    <svg
      className={`crop ${className}`}
      viewBox={`${x} ${y} ${w} ${h}`}
      preserveAspectRatio="xMidYMid slice"
      role="img"
      aria-label={book.title}
      style={{ aspectRatio: aspect }}
    >
      <image href={file(book.cover.art, size)} width={book.cover.w} height={book.cover.h} preserveAspectRatio="none" />
    </svg>
  )
}

export function star(points: number, deep: number, wild: number, key: string) {
  const roll = dice(seed(key))
  return Array.from({ length: points * 2 }, (_, i) => {
    const a = (i / (points * 2)) * Math.PI * 2,
      r = i % 2 ? 1 - deep : 1 - roll() * wild
    return `${(50 + Math.cos(a) * r * 50).toFixed(2)},${(50 + Math.sin(a) * r * 50).toFixed(2)}`
  }).join(' ')
}
export const Star = ({
  className = '',
  points = 26,
  deep = 0.24,
  wild = 0.1,
  name = 'star',
}: {
  className?: string
  points?: number
  deep?: number
  wild?: number
  name?: string
}) => (
  <svg className={`star ${className}`} viewBox="-2 -2 104 104" aria-hidden="true">
    <polygon points={star(points, deep, wild, name)} />
  </svg>
)

/** Words the way a comic says them. */
export function Balloon({ as, children }: { as: 'speech' | 'thought' | 'shout'; children: ReactNode }) {
  return (
    <div className={`say-it ${as}`}>
      {as === 'shout' && (
        <svg viewBox="-3 -3 106 106" preserveAspectRatio="none" aria-hidden="true">
          <polygon points={star(17, 0.2, 0.09, 'shout')} vectorEffect="non-scaling-stroke" />
        </svg>
      )}
      {as === 'speech' && (
        <svg className="tail" viewBox="0 0 60 40" aria-hidden="true">
          <path d="M56 0C54 14 57 26 59 37 44 33 28 20 20 0" />
        </svg>
      )}
      {as === 'thought' && (
        <>
          <i />
          <i />
        </>
      )}
      <p>{children}</p>
    </div>
  )
}

/** Text with its links made to work. */
export function Prose({ text }: { text: string }) {
  return (
    <>
      {text.split(/\n{2,}/).map((p, i) => (
        <p key={i}>
          {p.split(/(https?:\/\/[^\s<>"]+[^\s<>".,;:!?)])/g).map((s, j) =>
            j % 2 ? (
              <a key={j} href={s} rel="nofollow ugc noopener" target="_blank">
                {s.replace(/^https?:\/\/(www\.)?/, '').replace(/\/$/, '')}
              </a>
            ) : (
              s
            ),
          )}
        </p>
      ))}
    </>
  )
}
export const safe = (url: string) => {
  const u = url.trim(),
    full = /^[a-z][a-z0-9+.-]*:/i.test(u) ? u : `https://${u}`
  try {
    const p = new URL(full)
    return ['https:', 'http:', 'mailto:'].includes(p.protocol) ? p.href : null
  } catch {
    return null
  }
}

export function Foot({
  owner,
  credit,
  legal,
  address,
}: {
  owner: Owner
  credit: boolean
  legal: boolean
  address: string
}) {
  const [open, set] = useState(false)
  return (
    <footer className="page-foot">
      <a href={`/@${owner.handle}/feed.xml`}>Follow by feed</a>
      <button type="button" onClick={() => set(true)}>
        Report this page
      </button>
      {legal && <a href="/privacy">Privacy</a>}
      {credit && (
        <a className="made" href="/">
          <Mark size={22} />
          Made with Suddenly
        </a>
      )}
      <Report open={open} close={() => set(false)} address={address} />
    </footer>
  )
}

function Report({ open, close, address }: { open: boolean; close: () => void; address: string }) {
  const [reason, pick] = useState('copyright'),
    [text, set] = useState(''),
    [busy, wait] = useState(false),
    group = useId()
  return (
    <Dialog open={open} onClose={close} title="What is wrong with it?">
      <div className="reasons">
        {(
          [
            ['copyright', 'It uses somebody’s work without asking'],
            ['harm', 'It hurts or threatens somebody'],
            ['adult', 'It is sexual or very violent'],
            ['spam', 'It is spam or a trick'],
            ['other', 'Something else'],
          ] as const
        ).map(([id, name]) => (
          <label key={id}>
            <input type="radio" name={group} checked={reason === id} onChange={() => pick(id)} />
            {name}
          </label>
        ))}
      </div>
      <Field label="Tell us more">
        {(id) => (
          <textarea
            id={id}
            className="input"
            rows={3}
            maxLength={2000}
            value={text}
            onChange={(e) => set(e.target.value)}
          />
        )}
      </Field>
      <div className="actions">
        <Button onClick={close}>Never mind</Button>
        <Button
          kind="main"
          busy={busy}
          onClick={async () => {
            wait(true)
            try {
              await post('/api/public/report', { address, reason, words: text })
              say('Thank you. Somebody will look at it.')
              close()
            } catch (e) {
              complain(words(e))
            } finally {
              wait(false)
            }
          }}
        >
          Send it
        </Button>
      </div>
    </Dialog>
  )
}

/** For the person whose page it is, and nobody else. */
export const Yours = ({ to, children }: { to: string; children: ReactNode }) => (
  <a className="yours" href={to}>
    <Icon name="brush" size={17} />
    {children}
  </a>
)

/** A light on a rock, far to the right, that turns to wherever you look. */
export function Beam() {
  const el = useRef<HTMLDivElement>(null)
  useEffect(() => {
    const e = el.current!,
      still = matchMedia('(prefers-reduced-motion: reduce)').matches
    let to = 208,
      now = 236,
      frame = 0,
      seen = false,
      t0 = performance.now()
    const from = () => [innerWidth * 0.93, 96]
    const aim = (x: number, y: number) => {
      const [a, b] = from()
      to = (Math.atan2(y - b, x - a) * 180) / Math.PI + 90
    }
    const move = (p: PointerEvent) => {
      if (p.pointerType !== 'touch') {
        seen = true
        aim(p.clientX, p.clientY)
      }
    }
    const step = (t: number) => {
      if (!seen) to = 232 + Math.sin((t - t0) / 2600) * 24
      const d = ((to - now + 540) % 360) - 180
      now += d * 0.085
      e.style.setProperty('--turn', `${now}deg`)
      frame = requestAnimationFrame(step)
    }
    if (still) {
      e.style.setProperty('--turn', '225deg')
      return
    }
    addEventListener('pointermove', move, { passive: true })
    frame = requestAnimationFrame(step)
    return () => {
      removeEventListener('pointermove', move)
      cancelAnimationFrame(frame)
    }
  }, [])
  return (
    <div ref={el} className="beam" aria-hidden="true">
      <i className="glow" />
      <i className="gloom" />
      <svg className="tower" viewBox="0 0 60 120">
        <path d="M20 120 24 38h12l4 82z" />
        <path d="M22 34h16v-14H22zM19 38h22v-4H19zM20 20c2-8 18-8 20 0z" />
        <circle cx="30" cy="27" r="5" />
      </svg>
    </div>
  )
}
