import type { CSSProperties, ReactNode } from 'react'
import { AbsoluteFill, Img, useCurrentFrame } from 'remotion'
import './fonts'
import { C } from './colors'
import { clamp, dice, drawing, knock, land, type P, pathOf, pop, prog, rush, spread, star } from './lib'

// MARK: Printed backgrounds

const made = new Map<string, string>()
/** Halftone: rows of dots whose size follows `r` (0 to 1) across the sheet. Drawn once, then used as a picture. */
export const halftone = (
  key: string,
  color: string,
  pitch: number,
  r: (x: number, y: number) => number,
  w = 1920,
  h = 1080,
) => {
  const id = `${key}${color}${pitch}${w}${h}`
  let url = made.get(id)
  if (!url) {
    let d = ''
    for (let j = 0, y = 0; y <= h + pitch; j++, y += pitch * 0.866)
      for (let x = j % 2 ? pitch / 2 : 0; x <= w + pitch; x += pitch) {
        const q = clamp(r(x / w, y / h)) * pitch * 0.62
        if (q > pitch * 0.045)
          d += `M${(x - q).toFixed(1)} ${y.toFixed(1)}a${q.toFixed(1)} ${q.toFixed(1)} 0 1 0 ${(q * 2).toFixed(1)} 0a${q.toFixed(1)} ${q.toFixed(1)} 0 1 0 ${(-q * 2).toFixed(1)} 0`
      }
    url = `data:image/svg+xml,${encodeURIComponent(`<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}"><path d="${d}" fill="${color}"/></svg>`)}`
    made.set(id, url)
  }
  return url
}

const falls = {
  corner: (x: number, y: number) => (x * 0.62 + y * 0.72 - 0.42) * 1.0,
  down: (_: number, y: number) => 0.92 - y * 0.95,
  up: (_: number, y: number) => y * 1.0 - 0.22,
  edges: (x: number, y: number) => Math.hypot((x - 0.5) * 1.25, (y - 0.5) * 1.15) * 1.25 - 0.22,
  flat: () => 0.42,
}
export const Sheet = ({
  color,
  dots,
  fall = 'corner',
  pitch = 34,
  children,
  style,
}: {
  color: string
  dots?: string
  fall?: keyof typeof falls
  pitch?: number
  children?: ReactNode
  style?: CSSProperties
}) => (
  <AbsoluteFill style={{ background: color, overflow: 'hidden', ...style }}>
    {dots && (
      <Img
        src={halftone(fall, dots, pitch, falls[fall])}
        style={{ position: 'absolute', inset: 0, width: 1920, height: 1080 }}
      />
    )}
    {children}
  </AbsoluteFill>
)

export const Rays = ({
  x = 960,
  y = 540,
  n = 18,
  color,
  turn = 0,
  reach = 2300,
  width = 0.5,
}: {
  x?: number
  y?: number
  n?: number
  color: string
  turn?: number
  reach?: number
  width?: number
}) => {
  let d = ''
  for (let i = 0; i < n; i++) {
    const a = ((i + turn) / n) * Math.PI * 2,
      h = (Math.PI / n) * width
    d += `M${x} ${y}L${x + Math.cos(a - h) * reach} ${y + Math.sin(a - h) * reach}L${x + Math.cos(a + h) * reach} ${y + Math.sin(a + h) * reach}Z`
  }
  return (
    <svg width={1920} height={1080} style={{ position: 'absolute', inset: 0, overflow: 'hidden' }}>
      <path d={d} fill={color} />
    </svg>
  )
}

/** Lines rushing to a point, a new drawing of them every few frames. */
export const Speed = ({
  x = 960,
  y = 540,
  color = C.black,
  inner = 520,
  n = 60,
  hold = 4,
  opacity = 1,
  thick = 1,
}: {
  x?: number
  y?: number
  color?: string
  inner?: number
  n?: number
  hold?: number
  opacity?: number
  thick?: number
}) => {
  const f = useCurrentFrame(),
    s = drawing(f, hold)
  let d = ''
  for (let i = 0; i < n; i++) {
    const a = ((i + dice(i + s * 91) * 0.9) / n) * Math.PI * 2,
      w = (0.003 + dice(i * 3 + s * 17) * 0.016) * thick,
      r = inner * (0.85 + dice(i * 5 + s * 31) * 0.6)
    d += `M${(x + Math.cos(a) * r).toFixed(1)} ${(y + Math.sin(a) * r).toFixed(1)}L${(x + Math.cos(a - w) * 2300).toFixed(1)} ${(y + Math.sin(a - w) * 2300).toFixed(1)}L${(x + Math.cos(a + w) * 2300).toFixed(1)} ${(y + Math.sin(a + w) * 2300).toFixed(1)}Z`
  }
  return (
    <svg width={1920} height={1080} style={{ position: 'absolute', inset: 0, opacity }}>
      <path d={d} fill={color} />
    </svg>
  )
}

// MARK: Lettering

/** Words with *stress* on some, the way the app writes them. */
export const Rich = ({
  text,
  shown = 1e9,
  at,
}: {
  text: string
  shown?: number
  at?: (k: number) => CSSProperties
}) => {
  let k = 0
  return (
    <>
      {text
        .split(/(\*[^*]+\*)/)
        .filter(Boolean)
        .flatMap((bit, i) => {
          const stress = bit.startsWith('*'),
            body = stress ? bit.slice(1, -1) : bit
          return body.split(/(\s+)/).map((w, j) => {
            if (!w.trim()) return w
            const n = k++
            return (
              <span
                key={`${i}.${j}`}
                style={{
                  display: 'inline-block',
                  whiteSpace: 'pre',
                  fontWeight: stress ? 700 : undefined,
                  fontStyle: stress ? 'italic' : undefined,
                  visibility: n < shown ? 'visible' : 'hidden',
                  ...(at?.(n) ?? {}),
                }}
              >
                {w}
              </span>
            )
          })
        })}
    </>
  )
}

/** The narrator: a yellow box, as in any comic. It is slapped on, and its words follow one after the other. */
export const Narrator = ({
  text,
  x,
  y,
  from,
  to = 1e9,
  size = 58,
  turn = -1.4,
  anchor = 'left',
  every = 3,
  first = 3,
  fill = C.yellow,
  ink = C.black,
  bold = true,
}: {
  text: string
  x: number
  y: number
  from: number
  to?: number
  size?: number
  turn?: number
  anchor?: 'left' | 'center' | 'right'
  every?: number
  first?: number
  fill?: string
  ink?: string
  bold?: boolean
}) => {
  const f = useCurrentFrame()
  if (f < from || f > to + 9) return null
  const s = 0.55 + 0.45 * pop(f, from),
    out = prog(f, to, to + 9, rush),
    n = drawing(f, 10)
  const shown = Math.floor((f - from - first) / every) + 1
  return (
    <div
      style={{
        position: 'absolute',
        left: x,
        top: y,
        transform: `translate(${anchor === 'left' ? 0 : anchor === 'center' ? '-50%' : '-100%'}, 0)`,
      }}
    >
      <div
        style={{
          transform: `translate(${-out * (x + 1500)}px, ${out * -40}px) rotate(${turn + spread(n + from, 0.22) - out * 5}deg) scale(${s})`,
          transformOrigin: anchor === 'left' ? '8% 50%' : '50% 50%',
          background: fill,
          border: `${size * 0.092}px solid ${ink}`,
          boxShadow: `${size * 0.13}px ${size * 0.15}px 0 ${ink}`,
          padding: `${size * 0.3}px ${size * 0.52}px ${size * 0.26}px`,
          font: `${bold ? 700 : 400} ${size}px/1.08 Letters`,
          color: ink,
          whiteSpace: 'pre',
          letterSpacing: '0.005em',
        }}
      >
        <Rich
          text={text}
          shown={shown}
          at={(k) => {
            const t = f - from - first - k * every
            return {
              transform: `translateY(${-12 * Math.exp(-0.4 * Math.max(0, t))}px) scale(${1 + 0.25 * Math.exp(-0.5 * Math.max(0, t))})`,
            }
          }}
        />
      </div>
    </div>
  )
}

// MARK: Balloons, exactly as the app draws them

export type BalloonData = {
  kind: string
  words: string
  center: number[]
  size: number[]
  bounds: number[]
  outline: string
  puffs: number[][]
  lines: string[]
  fill: string
  stroke: number
  tips: number[][]
}

/** `t` runs from 0 to 1 and past it: how far it has popped up. */
export const Balloon = ({
  b,
  t = 1,
  words = 1,
  puffs = 1,
}: {
  b: BalloonData
  t?: number
  words?: number
  puffs?: number
}) => {
  if (t <= 0 && puffs <= 0) return null
  const w = b.stroke,
    sharp = b.kind === 'shout' || b.kind === 'electric' || b.kind === 'caption',
    join = sharp ? 'miter' : 'round'
  const tip = b.tips[0] ?? b.center,
    from =
      b.kind === 'thought' || b.kind === 'caption' ? b.center : [(tip[0] + b.center[0]) / 2, (tip[1] + b.center[1]) / 2]
  const n = b.puffs.length
  return (
    <g strokeLinejoin={join} strokeMiterlimit={6}>
      {b.puffs.map(([x, y, pw, ph], i) => {
        // The bubbles of a thought rise from the one who has it.
        const s = clamp((puffs * n - (n - 1 - i)) * 1.0, 0, 1.15)
        return (
          s > 0 && (
            <ellipse
              key={i}
              cx={x + pw / 2}
              cy={y + ph / 2}
              rx={(pw / 2) * s}
              ry={(ph / 2) * s}
              fill={b.fill}
              stroke={C.black}
              strokeWidth={w}
            />
          )
        )
      })}
      {t > 0 && (
        <g transform={`translate(${from[0]} ${from[1]}) scale(${t}) translate(${-from[0]} ${-from[1]})`}>
          <path
            d={b.outline}
            transform={`translate(${w * 0.42} ${w * 0.5})`}
            fill={C.black}
            stroke={C.black}
            strokeWidth={w * 0.9}
          />
          <path d={b.outline} fill={b.fill} stroke={C.black} strokeWidth={w} />
          {b.lines.map((d, i) => (
            <path key={i} d={d} fill={C.black} opacity={clamp(words * b.lines.length - i + 0.001) > 0.35 ? 1 : 0} />
          ))}
        </g>
      )}
    </g>
  )
}

// MARK: Sound effects, exactly as the app draws them

export type NoiseData = {
  words: string
  center: number[]
  turn: number
  size: number
  bounds: number[]
  reach?: number[]
  letters: string[]
  boxes: number[][]
  top: string
  bottom: string
  outline: string
  outlineWidth: number
  depth: number
  halo?: string
  burst?: string
  star?: string
  bends?: { letters: string[]; bounds: number[] }[]
}
export type Pose = { x?: number; y?: number; s?: number; sx?: number; sy?: number; r?: number; show?: boolean }

let ids = 0
const names = new WeakMap<object, string>()
const nameOf = (o: object) => {
  let n = names.get(o)
  if (!n) {
    n = `n${ids++}`
    names.set(o, n)
  }
  return n
}

/** Drawn around zero. `pose` moves each letter by itself. */
export const Noise = ({
  e,
  pose,
  burst = 1,
  turn,
  letters = e.letters,
  bounds = e.bounds,
}: {
  e: NoiseData
  pose?: (k: number) => Pose
  burst?: number
  turn?: number
  letters?: string[]
  bounds?: number[]
}) => {
  const id = nameOf(letters),
    a = turn ?? e.turn,
    [bx, by, bw, bh] = bounds
  const away: P = [Math.cos(-a) * 0.8 - Math.sin(-a) * 0.75, Math.sin(-a) * 0.8 + Math.cos(-a) * 0.75],
    steps = e.depth > 0 ? Math.max(1, Math.floor(e.depth / 0.8)) : 0
  const place = (k: number) => {
    const p = pose?.(k)
    if (!p) return undefined
    const b = e.boxes[k],
      cx = b[0] + b[2] / 2,
      cy = b[1] + b[3] / 2
    return `translate(${cx + (p.x ?? 0)} ${cy + (p.y ?? 0)}) rotate(${p.r ?? 0}) scale(${(p.s ?? 1) * (p.sx ?? 1)} ${(p.s ?? 1) * (p.sy ?? 1)}) translate(${-cx} ${-cy})`
  }
  const seen = (k: number) => pose?.(k)?.show !== false
  const block = (width: number, color: string, key: string) =>
    letters.map(
      (d, k) =>
        seen(k) && (
          <g key={key + k} transform={place(k)} fill={color} stroke={color} strokeWidth={width}>
            {Array.from({ length: steps + 1 }, (_, i) => {
              const t = steps ? (e.depth * (steps - i)) / steps : 0
              return <path key={i} d={d} transform={`translate(${away[0] * t} ${away[1] * t})`} />
            })}
          </g>
        ),
    )
  let dots = ''
  if (e.top !== e.bottom) {
    const pitch = Math.max(3, e.size * 0.085),
      mid = by + bh / 2
    for (let y = mid - bh * 0.05, row = 0; y <= by + bh; y += pitch * 0.86, row++) {
      const r = (pitch * 0.78 * Math.max(0, 1 - (y - mid + bh * 0.05) / (bh * 0.5))) / 2
      if (r > 0.2)
        for (let x = bx + (row % 2 ? pitch / 2 : 0); x <= bx + bw; x += pitch)
          dots += `M${(x - r).toFixed(2)} ${y.toFixed(2)}a${r.toFixed(2)} ${r.toFixed(2)} 0 1 0 ${(2 * r).toFixed(2)} 0a${r.toFixed(2)} ${r.toFixed(2)} 0 1 0 ${(-2 * r).toFixed(2)} 0`
    }
  }
  return (
    <g transform={`rotate(${(a * 180) / Math.PI})`} strokeLinejoin="round">
      <defs>
        <linearGradient id={`${id}g`} gradientUnits="userSpaceOnUse" x1={0} x2={0} y1={by} y2={by + bh}>
          <stop offset={0.12} stopColor={e.top} />
          <stop offset={0.88} stopColor={e.bottom} />
        </linearGradient>
        {letters.map((d, k) => (
          <clipPath key={k} id={`${id}c${k}`}>
            <path d={d} clipRule="nonzero" />
          </clipPath>
        ))}
      </defs>
      {e.star && burst > 0 && (
        <path
          d={e.star}
          transform={`scale(${burst})`}
          fill={e.burst}
          stroke={e.outline}
          strokeWidth={Math.max(1.5, e.outlineWidth * 0.8)}
          strokeLinejoin="round"
        />
      )}
      {e.halo && block(e.outlineWidth * 2 + Math.max(4, e.size * 0.09), e.halo, 'h')}
      {block(e.outlineWidth * 2, e.outline, 'o')}
      {letters.map(
        (d, k) =>
          seen(k) && (
            <g key={k} transform={place(k)}>
              <path d={d} fill={`url(#${id}g)`} />
              {dots && (
                <g clipPath={`url(#${id}c${k})`}>
                  <path d={dots} fill={e.top} />
                </g>
              )}
            </g>
          ),
      )}
    </g>
  )
}

/** Letters that hit the page one after the other. */
export const slammed =
  (f: number, at: (k: number) => number, big = 1.6, tilt = 14) =>
  (k: number): Pose => {
    const t = f - at(k)
    if (t < 0) return { show: false }
    const s = 1 + big * Math.exp(-0.55 * t) - 0.14 * Math.exp(-0.17 * t) * Math.sin(0.5 * t)
    return { s, r: spread(k * 3 + 5, tilt) * Math.exp(-0.42 * t), y: -26 * Math.exp(-0.7 * t) }
  }

export const Svg = ({
  children,
  box = '0 0 1920 1080',
  style,
}: {
  children: ReactNode
  box?: string
  style?: CSSProperties
}) => (
  <svg
    viewBox={box}
    width={1920}
    height={1080}
    style={{ position: 'absolute', inset: 0, overflow: 'visible', ...style }}
  >
    {children}
  </svg>
)

// MARK: Pieces that move

/** The white star of a hit, gone in a few frames. */
export const Hit = ({
  at,
  x,
  y,
  r = 170,
  color = C.white,
  n = 11,
  ring = 0,
}: {
  at: number
  x: number
  y: number
  r?: number
  color?: string
  n?: number
  ring?: number
}) => {
  const f = useCurrentFrame(),
    t = f - at
  if (t < 0 || t > 11) return null
  const q = land(clamp((t + 1) / 8)),
    hole = Math.max(ring, prog(t, 2, 11))
  return (
    <Svg>
      <path
        fillRule="evenodd"
        d={pathOf(star(x, y, r * q, 0.55, n, at, at)) + pathOf(star(x, y, r * q * hole, 0.55, n, at, at))}
        fill={color}
        stroke={C.black}
        strokeWidth={5 * (1 - hole) + 1}
        strokeLinejoin="miter"
      />
    </Svg>
  )
}

/** Short strokes around a click. */
export const Tick = ({
  at,
  x,
  y,
  r = 34,
  color = C.black,
}: {
  at: number
  x: number
  y: number
  r?: number
  color?: string
}) => {
  const f = useCurrentFrame(),
    t = f - at
  if (t < 0 || t > 12) return null
  const a = r + 30 * land(t / 12),
    l = 26 * (1 - t / 12)
  return (
    <Svg>
      {Array.from({ length: 7 }, (_, k) => {
        const q = (k / 7) * Math.PI * 2 + 0.4
        return (
          <line
            key={k}
            x1={x + Math.cos(q) * a}
            y1={y + Math.sin(q) * a}
            x2={x + Math.cos(q) * (a + l)}
            y2={y + Math.sin(q) * (a + l)}
            stroke={color}
            strokeWidth={7}
            strokeLinecap="round"
          />
        )
      })}
    </Svg>
  )
}

/** The pointer, as big as the story needs it. Its tip is at x, y. */
export const Cursor = ({
  x,
  y,
  size = 3.6,
  press = 0,
  show = 1,
  turn = 0,
}: {
  x: number
  y: number
  size?: number
  press?: number
  show?: number
  turn?: number
}) =>
  show > 0 ? (
    <svg width={1} height={1} style={{ position: 'absolute', left: x, top: y, overflow: 'visible', opacity: show }}>
      <g transform={`rotate(${turn}) scale(${size * (1 - press * 0.16)})`}>
        <path
          d="M0 0L0 17.2L3.9 13.6L6.5 19.7L9.4 18.4L6.9 12.5L12.2 12.2Z"
          transform="translate(1.6 1.9)"
          fill={C.black}
          opacity={0.28}
          stroke={C.black}
          strokeWidth={2.2}
          strokeLinejoin="round"
        />
        <path
          d="M0 0L0 17.2L3.9 13.6L6.5 19.7L9.4 18.4L6.9 12.5L12.2 12.2Z"
          fill={C.black}
          stroke={C.white}
          strokeWidth={1.7}
          strokeLinejoin="round"
          paintOrder="stroke"
        />
      </g>
    </svg>
  ) : null

/** A piece of interface that floats over the art: white card, drawn outline, printed shadow. */
export const card = (r = 26, w = 5): CSSProperties => ({
  background: C.white,
  border: `${w}px solid ${C.black}`,
  borderRadius: r,
  boxShadow: `9px 11px 0 ${C.black}`,
})

export const pressed = (f: number, at: number) => (f < at - 4 ? 0 : f < at ? (f - at + 4) / 4 : knock(f, at, 0.35))
