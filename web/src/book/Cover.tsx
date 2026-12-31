import { memo, useId, useMemo } from 'react'
import { file } from '../lib/api'
import { fit, font, measure, useFont } from '../lib/fonts'
import type { CoverArt } from '../lib/types'
import { crop, type Dressed, dice, over, rimOf, seed } from './look'

const INK = '#14121a'

/** A title with an outline and some depth, set as large as the space allows. */
function Title({
  text,
  id,
  x,
  y,
  w,
  h,
  fill,
  anchor = 'middle',
  from = 'top',
  most,
  plain,
  turn = 0,
}: {
  text: string
  id: string
  x: number
  y: number
  w: number
  h: number
  fill: string
  anchor?: 'start' | 'middle'
  from?: 'top' | 'bottom' | 'middle'
  most?: number
  plain?: boolean
  turn?: number
}) {
  const f = font(id),
    rim = plain ? 0 : 0.1,
    t = fit(text, id, w / (1 + rim * 0.5), h / (1 + rim), most)
  const top = from === 'top' ? y : from === 'bottom' ? y - t.height : y - t.height / 2,
    deep = t.size * 0.055,
    edge = rimOf(fill)
  const set = (dx: number, dy: number, color: string, stroke: number, rim = INK) =>
    t.lines.map((l, i) => (
      <text
        key={`${i}${dx}`}
        x={x + dx}
        y={top + t.up + i * t.lead + dy}
        fill={color}
        stroke={stroke ? rim : 'none'}
        strokeWidth={stroke}
      >
        {l.text}
      </text>
    ))
  return (
    <g
      fontFamily={f.css}
      fontWeight={f.weight}
      fontSize={t.size}
      textAnchor={anchor}
      strokeLinejoin="round"
      paintOrder="stroke"
      transform={turn ? `rotate(${turn} ${x} ${top + t.height / 2})` : undefined}
    >
      {!plain && [3, 2, 1].map((k) => <g key={k}>{set((deep * k) / 3, (deep * 1.15 * k) / 3, INK, t.size * rim)}</g>)}
      {set(0, 0, fill, t.size * rim, edge)}
    </g>
  )
}

const Dots = ({ id, color, step = 3.4, angle = 30 }: { id: string; color: string; step?: number; angle?: number }) => (
  <pattern id={id} width={step} height={step} patternUnits="userSpaceOnUse" patternTransform={`rotate(${angle})`}>
    <circle cx={step / 2} cy={step / 2} r={step * 0.27} fill={color} />
  </pattern>
)

function Art({
  art,
  x,
  y,
  w,
  h,
  look,
  plain,
  gray,
}: {
  art: CoverArt
  x: number
  y: number
  w: number
  h: number
  look: Dressed
  plain?: boolean
  gray?: boolean
}) {
  const [a, b, c, d] = useMemo(
    () => (plain ? [0, 0, art.w, art.h] : crop(art, w / h, look.zoom, look.x, look.y)),
    [art, w, h, look.zoom, look.x, look.y, plain],
  )
  return (
    <svg
      x={x}
      y={y}
      width={w}
      height={h}
      viewBox={`${a} ${b} ${c} ${d}`}
      preserveAspectRatio="xMidYMid slice"
      style={gray ? { filter: 'grayscale(1) contrast(1.35)' } : undefined}
    >
      <image href={file(plain ? art.image : art.art, 'l')} width={art.w} height={art.h} preserveAspectRatio="none" />
    </svg>
  )
}

function Burst({ text, x, y, r, color }: { text: string; x: number; y: number; r: number; color: string }) {
  const roll = dice(seed(text)),
    n = 14
  const star = Array.from({ length: n * 2 }, (_, i) => {
    const k = (i / (n * 2)) * Math.PI * 2,
      q = i % 2 ? r * 0.76 : r * (0.96 + roll() * 0.12)
    return `${x + Math.cos(k) * q},${y + Math.sin(k) * q}`
  }).join(' ')
  return (
    <g transform={`rotate(-9 ${x} ${y})`}>
      <polygon points={star} fill={INK} transform="translate(0.9 1.1)" />
      <polygon points={star} fill={color} stroke={INK} strokeWidth="0.9" strokeLinejoin="round" />
      <Title text={text} id="letters" x={x} y={y} w={r * 1.24} h={r * 0.86} fill={over(color)} from="middle" plain />
    </g>
  )
}

/** Every letter from a different magazine. */
function Ransom({ text, y, H, look }: { text: string; y: number; H: number; look: Dressed }) {
  const scraps = ['boom', 'elite', 'gloock', 'bowlby', 'shoulders', 'caprasimo'],
    ok = useFont(...scraps)
  const rows = useMemo(() => {
    const roll = dice(seed(text) + 7),
      papers = ['#ffffff', INK, look.ink, '#f3ebdc', look.accent, '#ffffff'],
      wanted = fit(text, 'bowlby', 80, H * 0.42, 4, 1.5)
    const size = wanted.size * 0.94
    return wanted.lines.map((l, i) => {
      let x = 0
      const tiles = [...l.text].map((c) => {
        if (c === ' ') {
          x += size * 0.34
          return null
        }
        const id = scraps[Math.floor(roll() * scraps.length)],
          big = roll() > 0.4,
          m = measure(big ? c.toUpperCase() : c.toLowerCase(), id),
          s = (size * (0.86 + roll() * 0.2) * 0.72) / Math.max(m.up, 0.5),
          w = m.width * s + size * 0.2,
          paper = papers[Math.floor(roll() * papers.length)]
        const tile = {
          c: big ? c.toUpperCase() : c.toLowerCase(),
          id,
          s,
          w,
          h: m.up * s + size * 0.26,
          up: m.up * s,
          x,
          turn: (roll() - 0.5) * 13,
          dy: (roll() - 0.5) * size * 0.13,
          paper,
        }
        x += w + size * 0.02
        return tile
      })
      return { tiles, width: x, y: i * size * 1.06, size }
    })
  }, [text, look.ink, look.accent, H, ok])
  return (
    <>
      {rows.map((r, i) => {
        const k = Math.min(1, 88 / r.width)
        return (
          <g key={i} transform={`translate(${50 - (r.width * k) / 2} ${y + r.y}) scale(${k})`}>
            {r.tiles.map(
              (t, j) =>
                t && (
                  <g key={j} transform={`translate(${t.x + t.w / 2} ${t.h / 2 + t.dy}) rotate(${t.turn})`}>
                    <rect x={-t.w / 2 + 0.5} y={-t.h / 2 + 0.7} width={t.w} height={t.h} fill="#0005" />
                    <rect
                      x={-t.w / 2}
                      y={-t.h / 2}
                      width={t.w}
                      height={t.h}
                      fill={t.paper}
                      stroke={INK}
                      strokeWidth="0.3"
                    />
                    <text
                      textAnchor="middle"
                      y={t.up / 2}
                      fontFamily={font(t.id).css}
                      fontWeight={font(t.id).weight}
                      fontSize={t.s}
                      fill={over(t.paper)}
                    >
                      {t.c}
                    </text>
                  </g>
                ),
            )}
          </g>
        )
      })}
    </>
  )
}

/** The front of a book. Drawn in units of a hundredth of its width, so it is the same at any size. */
export const Cover = memo(function Cover({ look, art }: { look: Dressed; art: CoverArt }) {
  const id = useId(),
    H = 100 / look.aspect,
    ok = useFont(look.font, 'letters'),
    wide = look.aspect > 1.05
  const by = (y: number, color: string, x = 50, anchor: 'start' | 'middle' | 'end' = 'middle', size = 5) =>
    look.author && (
      <text x={x} y={y} textAnchor={anchor} fontFamily="Letters" fontWeight="700" fontSize={size} fill={color}>
        {look.author.toUpperCase()}
      </text>
    )
  const corners: [number, number][] = [
    [20, 20],
    [81, 20],
    [81, H - 20],
    [20, H - 20],
  ]
  const front = () => {
    switch (look.layout) {
      case 'page':
        return (
          <>
            <rect width="100" height={H} fill="#fff" />
            <Art art={art} look={look} x={0} y={0} w={100} h={H} plain />
          </>
        )
      case 'masthead': {
        const tall = wide ? H * 0.34 : 34
        return (
          <>
            <Art art={art} look={look} x={0} y={0} w={100} h={H} />
            <path d={`M0 0H100V${tall * 0.72}L0 ${tall * 0.98}z`} fill={look.color} />
            <path d={`M0 0H100V${tall * 0.72}L0 ${tall * 0.98}z`} fill={`url(#${id}d)`} />
            <path d={`M0 ${tall * 0.98}L100 ${tall * 0.72}`} stroke={INK} strokeWidth="1.1" />
            <g>
              <rect x="4" y="4" width="15" height="19" fill="#fff" stroke={INK} strokeWidth="0.9" />
              <rect x="4" y="4" width="15" height="7.4" fill={look.accent} stroke={INK} strokeWidth="0.9" />
              <path d="M9.2 9.2 8.6 6.6l2 1h1.8l2-1-.6 2.6z" fill={INK} />
              <Title
                text={look.corner || ' '}
                id="letters"
                x={11.5}
                y={17.3}
                w={12}
                h={7}
                fill={INK}
                from="middle"
                plain
              />
            </g>
            {ok && (
              <Title
                text={look.title}
                id={look.font}
                x={58.5}
                y={4.6}
                w={72}
                h={tall * 0.74}
                fill={look.ink}
                most={2}
              />
            )}
            {look.author && (
              <g>
                <rect
                  x="4.6"
                  y={H - 11.8}
                  width={measure(look.author.toUpperCase(), 'letters').width * 4.4 + 5}
                  height="7.6"
                  fill={look.ink}
                  stroke={INK}
                  strokeWidth="0.8"
                />
                {by(H - 6.4, INK, 7.1, 'start', 4.4)}
              </g>
            )}
          </>
        )
      }
      case 'poster': {
        const base = wide ? H * 0.6 : H * 0.66
        return (
          <>
            <Art art={art} look={look} x={0} y={0} w={100} h={base + 9} />
            <path d={`M0 ${base + 8}L100 ${base - 2}V${H}H0z`} fill={look.color} />
            <path d={`M0 ${base + 8}L100 ${base - 2}V${H}H0z`} fill={`url(#${id}d)`} />
            <path d={`M0 ${base + 8}L100 ${base - 2}`} stroke={INK} strokeWidth="1.3" />
            {ok && (
              <Title
                text={look.title}
                id={look.font}
                x={50}
                y={base + (H - base) * (look.author ? 0.43 : 0.52)}
                w={86}
                h={(H - base) * (look.author ? 0.52 : 0.64)}
                fill={look.ink}
                from="middle"
                turn={-3.2}
              />
            )}
            {by(H - 4.4, over(look.color))}
          </>
        )
      }
      case 'window': {
        const m = 8,
          top = wide ? H * 0.36 : H * 0.29
        return (
          <>
            <rect width="100" height={H} fill={look.color} />
            <rect width="100" height={H} fill={`url(#${id}d)`} />
            {ok && (
              <Title
                text={look.title}
                id={look.font}
                x={50}
                y={(top + 3) / 2}
                w={84}
                h={top - 9}
                fill={look.ink}
                from="middle"
                most={3}
              />
            )}
            <rect x={m + 1.6} y={top + 1.9} width={100 - m * 2} height={H - top - 14} fill={INK} />
            <rect x={m} y={top} width={100 - m * 2} height={H - top - 14} fill="#fff" stroke={INK} strokeWidth="1.2" />
            <Art art={art} look={look} x={m + 2} y={top + 2} w={96 - m * 2} h={H - top - 18} />
            <rect
              x={m + 2}
              y={top + 2}
              width={96 - m * 2}
              height={H - top - 18}
              fill="none"
              stroke={INK}
              strokeWidth="0.9"
            />
            {by(H - 4.6, over(look.color))}
          </>
        )
      }
      case 'round': {
        const r = Math.min(39, H * (wide ? 0.31 : 0.29)),
          cy = H - r - (wide ? 6 : 14)
        return (
          <>
            <rect width="100" height={H} fill={look.color} />
            <g opacity="0.9">
              {Array.from({ length: 18 }, (_, i) => {
                const a = (i / 18) * Math.PI * 2,
                  b = a + Math.PI / 18
                return (
                  <path
                    key={i}
                    d={`M50 ${cy}L${50 + Math.cos(a) * 240} ${cy + Math.sin(a) * 240}L${50 + Math.cos(b) * 240} ${cy + Math.sin(b) * 240}z`}
                    fill={look.accent}
                    opacity="0.55"
                  />
                )
              })}
            </g>
            <clipPath id={`${id}c`}>
              <circle cx="50" cy={cy} r={r} />
            </clipPath>
            <circle cx="51.4" cy={cy + 1.8} r={r + 1.4} fill={INK} />
            <circle cx="50" cy={cy} r={r + 1.4} fill="#fff" stroke={INK} strokeWidth="1.1" />
            <g clipPath={`url(#${id}c)`}>
              <Art art={art} look={look} x={50 - r} y={cy - r} w={r * 2} h={r * 2} />
            </g>
            <circle cx="50" cy={cy} r={r} fill="none" stroke={INK} strokeWidth="0.9" />
            {ok && (
              <Title
                text={look.title}
                id={look.font}
                x={50}
                y={(cy - r) / 2 + 1}
                w={88}
                h={cy - r - 9}
                fill={look.ink}
                from="middle"
                most={3}
                turn={-2}
              />
            )}
            {!wide && by(H - 4.4, over(look.color))}
          </>
        )
      }
      case 'cutout':
        return (
          <>
            <rect width="100" height={H} fill="#e9e5dc" />
            <Art art={art} look={look} x={-1} y={-1} w={102} h={H + 2} gray />
            <rect width="100" height={H} fill={look.color} style={{ mixBlendMode: 'multiply' }} opacity="0.55" />
            <Ransom text={look.title} y={H * 0.08} H={H} look={look} />
            {look.author && (
              <g transform={`rotate(-2 50 ${H - 8})`}>
                <rect
                  x={50 - measure(look.author.toUpperCase(), 'letters').width * 2.2 - 3}
                  y={H - 12.4}
                  width={measure(look.author.toUpperCase(), 'letters').width * 4.4 + 6}
                  height="7.4"
                  fill="#fff"
                />
                {by(H - 7.1, INK, 50, 'middle', 4.4)}
              </g>
            )}
          </>
        )
    }
  }
  return (
    <svg className="cover" viewBox={`0 0 100 ${H}`} role="img" aria-label={look.title}>
      <defs>
        <Dots id={`${id}d`} color={over(look.color) === '#ffffff' ? '#ffffff24' : '#14121a1c'} />
      </defs>
      {front()}
      {look.burst && (
        <Burst
          text={look.burst}
          x={corners[look.burstAt % 4][0]}
          y={corners[look.burstAt % 4][1]}
          r={17}
          color={look.accent}
        />
      )}
    </svg>
  )
})
