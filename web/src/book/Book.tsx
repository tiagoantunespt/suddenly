import { useEffect, useRef, type CSSProperties, type PointerEvent, type ReactNode } from 'react'
import { file } from '../lib/api'
import { fit, font, useFont } from '../lib/fonts'
import type { Book as Shelved, FullBook } from '../lib/types'
import { Back } from './Back'
import { Cover } from './Cover'
import { dress, over, type Dressed } from './look'
import './book.css'

const deep = (d: Dressed, pages: number) =>
  ({
    floppy: 0.016 + Math.min(pages, 60) * 0.0006,
    zine: 0.012,
    spiral: 0.034,
    paperback: 0.075 + Math.min(pages, 240) * 0.0007,
    hardcover: 0.11 + Math.min(pages, 240) * 0.0007,
  })[d.binding]

function Spine({ look, tall }: { look: Dressed; tall: number }) {
  useFont(look.font, 'letters')
  const W = 100,
    H = 100 * tall,
    t = fit(look.title, look.font, H * 0.6, W * 0.54, 1),
    color = over(look.spine)
  return (
    <svg viewBox={`0 0 ${W} ${H}`} preserveAspectRatio="none">
      <g transform={`rotate(90) translate(${H * 0.06} ${-W / 2})`}>
        <text
          y={t.up / 2}
          fontFamily={font(look.font).css}
          fontWeight={font(look.font).weight}
          fontSize={t.size}
          fill={color}
        >
          {t.lines[0]?.text}
        </text>
      </g>
      <g transform={`translate(${W / 2} ${H * 0.93}) scale(2.1)`} fill={color}>
        <path d="M-11 9V-9l7 5.5h8l7-5.5V9a11 9 0 0 1-22 0z" />
      </g>
    </svg>
  )
}

type Props = {
  book: Shelved | (Omit<FullBook, 'pages'> & { pages: number })
  author?: string
  /** How wide the front is, in pixels. */
  width: number
  /** How far it is turned: 0 is straight on, 90 shows only the spine. */
  turn?: number
  /** Follows the pointer a little. */
  lively?: boolean
  open?: boolean
  first?: string
  rtl?: boolean
  /** How deep, in pixels, when it has to stand on a shelf with its back to you. */
  thick?: number
  /** Writes on the back too, for when it can be turned round. */
  whole?: boolean
  className?: string
  children?: ReactNode
}

/** A comic as something you could pick up. */
export function Book({
  book,
  author,
  width,
  turn = 24,
  lively,
  open,
  first,
  rtl,
  whole,
  thick,
  className = '',
  children,
}: Props) {
  const look = dress(book, author),
    h = width / look.aspect,
    d = thick ?? Math.max(2.5, width * deep(look, book.pages)),
    el = useRef<HTMLDivElement>(null)
  const move = (e: PointerEvent) => {
    if (!lively || e.pointerType === 'touch') return
    const r = el.current!.getBoundingClientRect(),
      x = (e.clientX - r.x) / r.width - 0.5,
      y = (e.clientY - r.y) / r.height - 0.5
    el.current!.style.setProperty('--lean-y', `${x * 16}deg`)
    el.current!.style.setProperty('--lean-x', `${y * -10}deg`)
    el.current!.style.setProperty('--shine', `${x}`)
  }
  const rest = () => {
    for (const k of ['--lean-x', '--lean-y', '--shine']) el.current?.style.removeProperty(k)
  }
  return (
    <div
      ref={el}
      className={`book ${look.binding} ${look.finish} ${rtl ? 'rtl' : ''} ${open ? 'open' : ''} ${lively ? 'lively' : ''} ${thick ? 'thick' : ''} ${className}`}
      onPointerMove={move}
      onPointerLeave={rest}
      style={
        {
          '--w': `${width}px`,
          '--h': `${h}px`,
          '--d': `${d}px`,
          '--turn': `${turn}deg`,
          '--spine': look.spine,
        } as CSSProperties
      }
    >
      <div className="ground" />
      <div className="body">
        <div className="side rear">
          {whole && <Back look={look} tagline={book.tagline} blurb={book.blurb} credits={book.credits} id={book.id} />}
        </div>
        <div className="leaves">
          <i className="edge fore" />
          <i className="edge high" />
          <i className="edge low" />
        </div>
        <div className="side first">
          {(first ?? ('first' in book ? book.first : undefined)) && (
            <img src={file((first ?? (book as Shelved).first)!, 's')} alt="" loading="lazy" draggable={false} />
          )}
        </div>
        <div className="side spine">{d > 13 && <Spine look={look} tall={h / d} />}</div>
        <div className="side front">
          <Cover look={look} art={book.cover} />
          <i className="light" />
          <i className="inside" />
        </div>
        {look.binding === 'spiral' && (
          <div className="rings">
            {Array.from({ length: Math.round(h / (width * 0.075)) }, (_, i) => (
              <i key={i} />
            ))}
          </div>
        )}
      </div>
      {children}
    </div>
  )
}

/** Turned by hand, all the way round if you like. */
export function Turntable({
  children,
  turn,
  onTurn,
}: {
  children: ReactNode
  turn: number
  onTurn: (deg: number) => void
}) {
  const at = useRef<{ x: number; from: number } | null>(null),
    speed = useRef(0),
    last = useRef(0),
    frame = useRef(0)
  useEffect(() => () => cancelAnimationFrame(frame.current), [])
  const glide = (from: number) => {
    let deg = from
    const step = () => {
      speed.current *= 0.94
      deg += speed.current
      onTurn(deg)
      if (Math.abs(speed.current) > 0.08) frame.current = requestAnimationFrame(step)
    }
    frame.current = requestAnimationFrame(step)
  }
  return (
    <div
      className="turntable"
      onPointerDown={(e) => {
        cancelAnimationFrame(frame.current)
        at.current = { x: e.clientX, from: turn }
        last.current = e.clientX
        speed.current = 0
        e.currentTarget.setPointerCapture(e.pointerId)
      }}
      onPointerMove={(e) => {
        if (!at.current) return
        speed.current = (e.clientX - last.current) * 0.45
        last.current = e.clientX
        onTurn(at.current.from + (e.clientX - at.current.x) * 0.45)
      }}
      onPointerUp={() => {
        if (!at.current) return
        at.current = null
        glide(turn)
      }}
      onPointerCancel={() => {
        at.current = null
      }}
    >
      {children}
    </div>
  )
}
