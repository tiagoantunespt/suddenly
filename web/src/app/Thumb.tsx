import type { ReactNode } from 'react'
import { crop, dice, dress, seed } from '../book/look'
import { file } from '../lib/api'
import { fit, font, useFont } from '../lib/fonts'
import type { Book } from '../lib/types'
import type { Design, Palette } from '../site/designs'

const W = 168,
  H = 112
type P = { d: Design; title: string; books: Book[]; colors: Palette }

/** A piece of somebody’s own cover, or plain color while there is none. */
function Art({
  b,
  x,
  y,
  w,
  h,
  c,
  gray,
}: {
  b?: Book
  x: number
  y: number
  w: number
  h: number
  c: string
  gray?: boolean
}) {
  if (!b) return <rect x={x} y={y} width={w} height={h} fill={c} />
  const [a, t, cw, ch] = crop(b.cover, w / h, 1, b.look.cover?.x ?? 0, b.look.cover?.y ?? 0)
  return (
    <svg
      x={x}
      y={y}
      width={w}
      height={h}
      viewBox={`${a} ${t} ${cw} ${ch}`}
      preserveAspectRatio="xMidYMid slice"
      style={gray ? { filter: 'grayscale(1) contrast(1.4)' } : undefined}
    >
      <image href={file(b.cover.art, 's')} width={b.cover.w} height={b.cover.h} preserveAspectRatio="none" />
    </svg>
  )
}

function Title({
  text,
  id,
  x,
  y,
  w,
  h,
  fill,
  stroke,
  lines = 1,
  mid,
}: {
  text: string
  id: string
  x: number
  y: number
  w: number
  h: number
  fill: string
  stroke?: string
  lines?: number
  mid?: boolean
}) {
  const ok = useFont(id),
    f = font(id),
    t = ok ? fit(f.caps ? text.toUpperCase() : text, id, w, h, lines) : null
  return (
    <>
      {t?.lines.map((l, i) => (
        <text
          key={i}
          x={mid ? x + w / 2 : x}
          y={y + t.up + t.lead * i}
          textAnchor={mid ? 'middle' : 'start'}
          fontSize={t.size}
          fill={fill}
          stroke={stroke}
          strokeWidth={stroke ? t.size * 0.09 : 0}
          strokeLinejoin="round"
          paintOrder="stroke"
          style={{ fontFamily: f.css, fontWeight: f.weight }}
        >
          {l.text}
        </text>
      ))}
    </>
  )
}
const Lines = ({
  x,
  y,
  w,
  n,
  c,
  gap = 4.4,
}: {
  x: number
  y: number
  w: number
  n: number
  c: string
  gap?: number
}) => (
  <>
    {Array.from({ length: n }, (_, i) => (
      <rect key={i} x={x} y={y + i * gap} width={i === n - 1 ? w * 0.6 : w} height={1.4} fill={c} opacity={0.5} />
    ))}
  </>
)

/** A design in miniature, with your own name and covers in it. */
export function Thumb({ d, title, books, colors: { back, ink, accent, paper } }: P) {
  const at = (i: number) => (books.length ? books[i % books.length] : undefined),
    some = [accent, ink, paper, accent]
  const draw: Record<string, () => ReactNode> = {
    newsstand: () => (
      <>
        <g transform="rotate(-3 84 20)">
          <Title text={title} id={d.display} x={14} y={9} w={140} h={34} fill={paper} stroke={ink} mid />
        </g>
        {[0, 1, 2, 3].map((i) => (
          <g key={i}>
            <rect x={13 + i * 36} y={51 + (i % 2) * 5} width={37} height={52 - (i % 2) * 5} fill={ink} />
            <Art b={at(i)} x={13.7 + i * 36} y={51.7 + (i % 2) * 5} w={35.6} h={52} c={some[i]} />
          </g>
        ))}
        <path
          d={`M8 86H160M8 92H160M8 98H160${Array.from({ length: 19 }, (_, i) => `M${12 + i * 8} 86v12`).join('')}`}
          stroke={ink}
          strokeWidth={1.3}
        />
        <rect y={98.7} width={W} height={14} fill={back} />
      </>
    ),
    shelf: () => (
      <>
        {Array.from({ length: 11 }, (_, i) => (
          <rect key={i} x={i * 16} width={8} height={H} fill={ink} opacity={0.08} />
        ))}
        <Title text={title} id={d.display} x={20} y={10} w={128} h={26} fill={ink} mid />
        {[30, 26, 34, 24, 32, 28].map((h, i) => (
          <rect
            key={i}
            x={48 + i * 12}
            y={86 - h * 1.25}
            width={11}
            height={h * 1.25}
            fill={at(i) ? dress(at(i)!).spine : some[i % 4]}
            transform={i === 5 ? 'translate(4 0) rotate(-6 108 86)' : undefined}
          />
        ))}
        <rect x={16} y={86} width={136} height={4} fill={paper} />
        <rect x={16} y={90} width={136} height={4} fill="#000" opacity={0.18} />
      </>
    ),
    lights: () => (
      <>
        <path d="M152 20 0 58v46z" fill={accent} opacity={0.3} />
        <path d="M149 22h6l2 26h-10zM149 15h6v7h-6z" fill={ink} opacity={0.3} />
        <circle cx={152} cy={19} r={2.2} fill={accent} />
        <Title text={title} id={d.display} x={12} y={14} w={112} h={62} lines={2} fill={accent} />
        <Art b={at(0)} x={12} y={82} w={22} h={30} c={paper} />
        <Art b={at(1)} x={39} y={82} w={22} h={30} c={paper} />
        <g opacity={0.4}>
          <Art b={at(2)} x={66} y={82} w={22} h={30} c={paper} />
          <Art b={at(3)} x={93} y={82} w={22} h={30} c={paper} />
        </g>
      </>
    ),
    sunday: () => (
      <>
        <path d="M10 9h148M10 34h148M10 36.500h148" stroke={ink} strokeWidth={0.9} />
        <Title text={title} id={d.display} x={20} y={11} w={128} h={21} fill={ink} mid />
        <Art b={at(0)} x={10} y={42} w={96} h={60} c={accent} />
        <Lines x={112} y={44} w={46} n={12} c={ink} gap={4.9} />
      </>
    ),
    photocopy: () => {
      const roll = dice(seed(title) + 3),
        n = Math.min(14, title.length),
        s = Math.min(24, 146 / n)
      return (
        <>
          {[...title.slice(0, n)].map((ch, i) => {
            const dark = roll() > 0.6,
              tint = roll() > 0.6
            return ch === ' ' ? null : (
              <g key={i} transform={`rotate(${(roll() - 0.5) * 14} ${14 + i * s} 24)`}>
                <rect
                  x={11 + i * s}
                  y={24 - s * 0.62}
                  width={s * 0.98}
                  height={s * 1.24}
                  fill={dark ? '#111' : tint ? accent : paper}
                />
                <text
                  x={11 + i * s + s / 2}
                  y={24 + s * 0.33}
                  textAnchor="middle"
                  fontSize={s * 0.95}
                  fill={dark ? '#fff' : '#111'}
                  style={{ fontFamily: font(['boom', 'elite', 'gloock', 'bowlby'][i % 4]).css }}
                >
                  {ch}
                </text>
              </g>
            )
          })}
          <path d="M10 48 60 46l98 3-2 54-60-2-85 3z" fill={accent} />
          <Art b={at(0)} x={20} y={54} w={36} h={42} c={ink} gray />
          <rect x={66} y={62} width={78} height={13} fill="#111" transform="rotate(-1.500 100 68)" />
          <rect x={66} y={81} width={30} height={9} fill="#111" />
        </>
      )
    },
    splash: () => (
      <>
        <Art b={at(0)} x={0} y={0} w={W} h={H} c={accent} />
        <path d="M0 84 168 62v50H0z" fill={back} />
        <Title text={title} id={d.display} x={12} y={44} w={126} h={46} lines={2} fill={ink} stroke="#14121a" />
        <path d="M122 94h34l-2 11h-34z" fill={accent} />
      </>
    ),
    scroll: () => (
      <>
        <Title text={title} id={d.display} x={48} y={8} w={72} h={18} fill={ink} mid />
        <Art b={at(0)} x={48} y={32} w={72} h={46} c={accent} />
        <rect x={48} y={82} width={72} height={9} rx={2.5} fill={accent} />
        <Art b={at(1)} x={48} y={97} w={72} h={30} c={paper} />
      </>
    ),
    cube: () => (
      <>
        <Title text={title} id={d.display} x={12} y={8} w={60} h={9} fill={ink} />
        {[
          [12, 26, 66, 66],
          [102, 46, 46, 46],
        ].map(([x, y, w, h], i) => (
          <g key={i}>
            <rect x={x} y={y} width={w} height={h} fill="#18171b" />
            <rect x={x + 1.8} y={y + 1.8} width={w - 3.6} height={h - 3.6} fill="#fdfdfb" />
            <Art b={at(i)} x={x + w * 0.16} y={y + h * 0.16} w={w * 0.68} h={h * 0.68} c={some[i]} />
            <rect x={x + w - 15} y={y + h + 4} width={15} height={6} fill={paper} stroke="#0002" strokeWidth={0.5} />
          </g>
        ))}
      </>
    ),
  }
  return (
    <svg viewBox={`0 0 ${W} ${H}`} aria-hidden="true" style={{ background: back }}>
      {draw[d.id]?.()}
    </svg>
  )
}
