import type { ReactNode } from 'react'
import { AbsoluteFill, Img, staticFile, useCurrentFrame } from 'remotion'
import { camera, Page, Shade } from '../book'
import { C } from '../colors'
import { Balloon, Hit, Narrator, Noise, Rays, Sheet, slammed, Speed, Svg, type NoiseData, type Pose } from '../ink'
import { clamp, knock, land, lerp, pathOf, pop, prog, shake, soft, spread, star } from '../lib'
import { again, noise, read, S, share } from '../timing'
import { Key } from '../ui'
import { words } from './night'

// MARK: Bars 27 and 28

/** What each sound looks like: the ground it stands on, and how its letters behave. */
const looks: {
  back: string
  rays: string
  dots: string
  wide: number
  turn?: number
  pose: (t: number, k: number, n: number) => Pose
}[] = [
  {
    back: C.cyan,
    rays: '#45BEF0',
    dots: '#0E8FC4',
    wide: 1360,
    pose: (t, k) => ({ y: Math.sin(t * 0.9 + k) * 5 * Math.exp(-0.12 * t) }),
  },
  {
    back: C.violet,
    rays: '#6D4DBA',
    dots: '#472F85',
    wide: 1420,
    pose: (t, k, n) => ({
      x: (k - (n - 1) / 2) * 5 * (1 - Math.exp(-0.25 * t)),
      s: 1 + 0.12 * Math.exp(-0.1 * t) * Math.cos(t * 0.8),
    }),
  },
  {
    back: C.orange,
    rays: '#FFA44F',
    dots: '#E0701A',
    wide: 1500,
    pose: (t, k, n) => ({
      x: -230 * Math.exp(-0.24 * (t + (n - k) * 0.7)) + t * 0.55,
      sx: 1 + 0.5 * Math.exp(-0.3 * t),
      sy: 1 - 0.2 * Math.exp(-0.3 * t),
    }),
  },
  {
    back: C.yellow,
    rays: '#FFE268',
    dots: '#FFC21A',
    wide: 1400,
    pose: (t, k) => ({
      y: Math.sin(t * 0.33 - k * 0.9) * 9 * Math.exp(-0.05 * t),
      r: Math.cos(t * 0.33 - k * 0.9) * 6 * Math.exp(-0.05 * t),
    }),
  },
  {
    back: C.magenta,
    rays: '#F2479A',
    dots: '#BF1766',
    wide: 1380,
    pose: (t, k) => ({
      x: spread(Math.floor(t / 2) * 9 + k, 3.4),
      y: spread(Math.floor(t / 2) * 5 + k * 3, 4.6),
      r: spread(Math.floor(t / 2) * 3 + k * 7, 5),
    }),
  },
  {
    back: C.green,
    rays: '#59C466',
    dots: '#2F9140',
    wide: 1180,
    pose: (t, k) => ({
      r: Math.sin(t * 1.5 + k * 0.7) * 11 * Math.exp(-0.04 * t),
      y: Math.abs(Math.sin(t * 0.75)) * -3,
    }),
  },
  {
    back: C.navy,
    rays: '#25397A',
    dots: '#15224C',
    wide: 820,
    pose: (t, k) => ({
      y: -t * (0.35 + k * 0.28),
      x: Math.sin(t * 0.12 + k * 1.4) * 4,
      s: 0.82 + k * 0.14 + t * 0.004,
    }),
  },
  {
    back: C.red,
    rays: '#FF5A48',
    dots: '#C62517',
    wide: 1660,
    pose: (t) => ({ y: spread(Math.floor(t / 2), 5) * Math.exp(-0.07 * t) }),
  },
]

const One = ({ e, k }: { e: NoiseData; k: number }) => {
  const f = useCurrentFrame(),
    at = noise.hits[k],
    t = f - at,
    l = looks[k],
    n = e.letters.length,
    calm = k === 6
  const hit = calm ? undefined : slammed(f, (i) => at - 3 + i * 1.2, k === 7 ? 3.4 : 1.5, k === 7 ? 6 : 24)
  const [sx, sy] = calm ? [0, 0] : shake(f, [{ at, by: k === 7 ? 46 : 20 }]),
    s = l.wide / e.bounds[2]
  return (
    <Sheet color={l.back} dots={l.dots} fall="edges" pitch={calm ? 52 : 40}>
      <Rays color={l.rays} n={calm ? 12 : 20} turn={(calm ? 0.004 : 0.012) * t + k * 0.3} />
      {!calm && (
        <Speed color={C.black} inner={700 + t * 6} n={k === 7 ? 90 : 46} opacity={0.95} thick={k === 7 ? 1.9 : 1.1} />
      )}
      {k === 6 &&
        [0, 1, 2, 3, 4, 5, 6, 7, 8].map((i) => (
          <div
            key={i}
            style={{
              position: 'absolute',
              left: 150 + i * 210 + spread(i, 60),
              top: 170 + ((i * 397) % 760),
              width: 12,
              height: 12,
              borderRadius: 9,
              background: C.white,
              opacity: 0.8,
            }}
          />
        ))}
      <Svg>
        <g transform={`translate(${960 + sx} ${548 + sy}) scale(${s * (1 + 0.05 * (1 - Math.exp(-0.05 * t)))})`}>
          <Noise
            e={e}
            burst={pop(f, at - 3, 1.3)}
            pose={(i) => {
              const a = hit?.(i) ?? { s: pop(f, at + i * 5) },
                b = l.pose(Math.max(0, t), i, n)
              return {
                show: a.show,
                s: (a.s ?? 1) * (b.s ?? 1),
                sx: b.sx,
                sy: b.sy,
                r: (a.r ?? 0) + (b.r ?? 0),
                x: (a.x ?? 0) + (b.x ?? 0),
                y: (a.y ?? 0) + (b.y ?? 0),
              }
            }}
          />
        </g>
      </Svg>
    </Sheet>
  )
}
export const Noises = () => {
  const f = useCurrentFrame(),
    k = clamp(noise.hits.filter((at) => f >= at).length - 1, 0, 7)
  return <One key={k} e={words.noises[k]} k={k} />
}

// MARK: Bars 29 and 30

export const Reading = () => {
  const f = useCurrentFrame()
  return (
    <AbsoluteFill style={{ background: C.navy }}>
      <Page c={camera(f)} />
      <Shade />
      <Narrator text="*Read* it." x={96} y={928} from={read.caption} to={S.share - 14} size={72} />
      <Key x={1780} y={962} label="→" f={f} from={S.read + 10} hits={read.stops.slice(1).map((at) => at - 14)} />
    </AbsoluteFill>
  )
}

// MARK: Bars 31 and 32

/** A finished sheet: the page as the app exports it. */
const SheetOfPaper = ({
  x,
  y,
  w,
  turn,
  look = 'ink',
  children,
}: {
  x: number
  y: number
  w: number
  turn: number
  look?: string
  children?: ReactNode
}) => (
  <div
    style={{
      position: 'absolute',
      left: x - w / 2,
      top: y - (w * 9) / 32,
      width: w,
      height: (w * 9) / 16,
      transform: `rotate(${turn}deg)`,
      boxShadow: `0 0 0 4px ${C.black}, 13px 15px 0 4px ${C.black}`,
      background: C.white,
    }}
  >
    <Img src={staticFile(`film/whole-${look}.jpg`)} style={{ width: '100%', height: '100%', display: 'block' }} />
    {children}
  </div>
)
const Badge = ({
  text,
  x,
  y,
  at,
  color,
  seed,
}: {
  text: string
  x: number
  y: number
  at: number
  color: string
  seed: number
}) => {
  const f = useCurrentFrame(),
    t = f - at
  if (t < 0) return null
  const s = 1 + 1.3 * Math.exp(-0.5 * t) - 0.14 * Math.exp(-0.18 * t) * Math.sin(0.5 * t),
    r = 62 + text.length * 24,
    size = 92
  return (
    <g transform={`translate(${x} ${y}) rotate(${-7 + spread(seed, 5)}) scale(${s})`}>
      <path
        d={pathOf(star(0, 0, r, 0.8, 15, seed))}
        transform="translate(8 9)"
        fill={C.black}
        stroke={C.black}
        strokeWidth={7}
      />
      <path
        d={pathOf(star(0, 0, r, 0.8, 15, seed))}
        fill={color}
        stroke={C.black}
        strokeWidth={7}
        strokeLinejoin="miter"
      />
      <g fontFamily="Boom" fontSize={size} textAnchor="middle" strokeLinejoin="round">
        {[7, 5, 3, 0].map((d) => (
          <text key={d} x={d} y={size * 0.36 + d} fill={C.black} stroke={C.black} strokeWidth={15}>
            {text}
          </text>
        ))}
        <text y={size * 0.36} fill={C.white}>
          {text}
        </text>
      </g>
    </g>
  )
}
const pile = [
  { text: 'PDF', look: 'pop', x: 560, y: 470, turn: -7, color: C.magenta, bx: 300, by: 300 },
  { text: 'CBZ', look: 'newsprint', x: 1370, y: 452, turn: 6, color: C.violet, bx: 1640, by: 268 },
  { text: 'PNG', look: 'manga', x: 640, y: 716, turn: 4, color: C.green, bx: 372, by: 890 },
  { text: 'PRINT', look: 'ink', x: 1290, y: 724, turn: -4, color: C.cyan, bx: 1592, by: 872 },
]
export const Sharing = () => {
  const f = useCurrentFrame(),
    back = prog(f, S.share - 6, share.chips[0] - 14, soft),
    [sx, sy] = shake(
      f,
      share.chips.map((at) => ({ at, by: 13 })),
    )
  return (
    <AbsoluteFill>
      <Sheet color={C.red} dots="#C62517" fall="edges" pitch={40}>
        <Rays color="#F4503F" n={18} turn={f / 260} width={0.55} />
      </Sheet>
      <AbsoluteFill style={{ transform: `translate(${sx}px, ${sy}px)` }}>
        <SheetOfPaper x={960} y={lerp(540, 590, back)} w={lerp(2050, 1020, back)} turn={lerp(0, -1.5, back)} />
        {pile.map((p, i) => {
          const t = f - share.chips[i]
          if (t < -7) return null
          const s = land(clamp((t + 7) / 9)),
            k = 1 + 0.05 * knock(f, share.chips[i], 0.3) * (t >= 0 ? 1 : 0)
          return (
            <SheetOfPaper
              key={p.text}
              look={p.look}
              x={lerp(i % 2 ? 2500 : -600, p.x, s)}
              y={lerp(i < 2 ? -200 : 1500, p.y, s)}
              w={860 * k}
              turn={lerp(p.turn * 6, p.turn, s)}
            />
          )
        })}
        <Svg>
          {pile.map((p, i) => (
            <Badge
              key={p.text}
              text={p.text}
              x={p.bx}
              y={p.by}
              at={share.chips[i] + 1}
              color={p.color}
              seed={i * 11 + 4}
            />
          ))}
        </Svg>
      </AbsoluteFill>
      <Narrator text="Print it. *Share* it." x={960} y={74} anchor="center" from={share.caption} size={78} every={7} />
    </AbsoluteFill>
  )
}

// MARK: Bars 36 and 37

export const Again = () => {
  const f = useCurrentFrame(),
    n = clamp(Math.floor((f - S.again) / 5), 0, 47),
    near = 1.02 + 0.05 * prog(f, S.again, again.closed, soft)
  // An old way to say goodbye, with a new shape for the hole.
  const shut = prog(f, again.iris, again.closed - 6, (x) => x * x * (3 - 2 * x)),
    hold = 190 * (1 - prog(f, again.closed - 6, again.closed + 4, (x) => x * x)),
    r = f < again.closed - 6 ? lerp(1500, 190, shut) : hold
  return (
    <AbsoluteFill style={{ background: C.black }}>
      <AbsoluteFill style={{ transform: `scale(${near})`, transformOrigin: '62% 46%' }}>
        <Img src={staticFile(`closing/${String(n).padStart(3, '0')}.jpg`)} style={{ width: 1920, height: 1080 }} />
      </AbsoluteFill>
      {f >= again.balloon && (
        <Svg>
          <g transform="translate(1560 300) scale(6.4)">
            <Balloon b={words.said.again} t={pop(f, again.balloon)} />
          </g>
        </Svg>
      )}
      {f >= again.iris && (
        <Svg>
          <path
            fillRule="evenodd"
            d={`M-100 -100H2020V1180H-100Z${r > 1 ? pathOf(star(1190, 452, r, 0.82, 16, 8, f / 120)) : ''}`}
            fill={C.black}
          />
        </Svg>
      )}
      {f >= again.icon - 1 && <Goodbye />}
    </AbsoluteFill>
  )
}

/** The hole was the app all along. */
const Goodbye = () => {
  const f = useCurrentFrame(),
    s = pop(f, again.icon - 1, 0.95),
    name = prog(f, again.icon + 7, again.icon + 17, land)
  return (
    <AbsoluteFill>
      <Hit at={again.icon - 1} x={960} y={490} r={430} ring={0.72} color={C.yellow} n={16} />
      <Img
        src={staticFile('film/icon.png')}
        style={{
          position: 'absolute',
          left: 960 - 220,
          top: 490 - 220,
          width: 440,
          height: 440,
          transform: `scale(${s}) rotate(${(1 - s) * -14}deg)`,
        }}
      />
      <div
        style={{
          position: 'absolute',
          left: 0,
          right: 0,
          top: 716,
          textAlign: 'center',
          font: '700 84px/1 Letters',
          color: C.white,
          opacity: name > 0 ? 1 : 0,
          transform: `translateY(${(1 - name) * 40}px) scale(${0.8 + 0.2 * name})`,
        }}
      >
        Suddenly
      </div>
    </AbsoluteFill>
  )
}
