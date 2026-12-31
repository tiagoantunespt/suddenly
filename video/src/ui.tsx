import type { CSSProperties, ReactNode } from 'react'
import { Img, staticFile, useCurrentFrame } from 'remotion'
import { IN_WINDOW, type Cam } from './book'
import { C } from './colors'
import { UI } from './fonts'
import { card, pressed } from './ink'
import { clamp, pop, prog, rush, soft } from './lib'

// MARK: The real window, photographed from the running app

export const MacWindow = ({
  c,
  shot,
  title = 'The Keeper',
  edited = false,
}: {
  c: Cam
  shot: string
  title?: string
  edited?: boolean
}) => {
  const u = c.k / IN_WINDOW.k,
    left = c.sx - (IN_WINDOW.x + c.x * IN_WINDOW.k) * u,
    top = c.sy - (IN_WINDOW.y + c.y * IN_WINDOW.k) * u,
    w = IN_WINDOW.w * u,
    h = IN_WINDOW.h * u
  const img: CSSProperties = { position: 'absolute', left: 0, top: 0, width: 1440, height: 880 }
  return (
    <div
      style={{
        position: 'absolute',
        left,
        top,
        width: w,
        height: h,
        borderRadius: 25 * u,
        boxShadow: `0 0 0 ${3.4 * u}px ${C.black}, ${12 * u}px ${14 * u}px 0 ${3.4 * u}px ${C.black}`,
      }}
    >
      {/* The app was photographed in the background, so its toolbar is gray. This gives it back what it has in front. */}
      <svg width={0} height={0} style={{ position: 'absolute' }}>
        <filter id="front" colorInterpolationFilters="sRGB">
          <feComponentTransfer>
            {(['R', 'G', 'B'] as const).map((x) => {
              const F = `feFunc${x}` as 'feFuncR'
              return <F key={x} type="table" tableValues="0 0 0.02 0.04 0.06 0.09 0.13 0.34 0.80 0.95 1" />
            })}
          </feComponentTransfer>
        </filter>
      </svg>
      <div
        style={{
          position: 'absolute',
          left: 0,
          top: 0,
          width: 1440,
          height: 880,
          transform: `scale(${u})`,
          transformOrigin: '0 0',
          borderRadius: 25,
          overflow: 'hidden',
        }}
      >
        <Img src={staticFile(`window/${shot}.png`)} style={img} />
        <div
          style={{
            position: 'absolute',
            left: 0,
            top: 0,
            width: 1440,
            height: 52,
            overflow: 'hidden',
            filter: 'url(#front)',
          }}
        >
          <Img src={staticFile(`window/${shot}.png`)} style={img} />
        </div>
        {['#FF5F57', '#FEBC2E', '#28C840'].map((x, i) => (
          <div
            key={x}
            style={{
              position: 'absolute',
              left: 26 + i * 23 - 7,
              top: 26 - 7,
              width: 14,
              height: 14,
              borderRadius: 7,
              background: x,
              boxShadow: 'inset 0 0 0 0.5px rgba(0,0,0,.18)',
            }}
          />
        ))}
        <div style={{ position: 'absolute', left: 222, top: 6, width: 120, height: 40, background: '#FFF' }} />
        <div
          style={{
            position: 'absolute',
            left: 228,
            top: edited ? 11 : 18,
            font: `700 13.5px/16px ${UI}`,
            color: '#1d1d1f',
          }}
        >
          {title}
          {edited && <div style={{ font: `400 11px/14px ${UI}`, color: '#7a7a7e' }}>Edited</div>}
        </div>
      </div>
    </div>
  )
}

// MARK: The tools

export const icons: Record<string, ReactNode> = {
  arrow: <path d="M7 3.2L7 19L10.7 15.6L13.1 21L15.9 19.8L13.6 14.6L18.4 14.2Z" fill="currentColor" />,
  scissors: (
    <g fill="none" stroke="currentColor" strokeWidth={2} strokeLinecap="round">
      <circle cx={5.6} cy={6.6} r={2.9} />
      <circle cx={5.6} cy={17.4} r={2.9} />
      <path d="M8.1 8.2L21.5 16.9M8.1 15.8L21.5 7.1" />
    </g>
  ),
  balloon: (
    <path
      d="M5.5 4H18.5A3 3 0 0 1 21.500 7V13.500A3 3 0 0 1 18.500 16.500H12L7.600 20.800V16.500H5.500A3 3 0 0 1 2.500 13.500V7A3 3 0 0 1 5.500 4Z"
      fill="none"
      stroke="currentColor"
      strokeWidth={2}
      strokeLinejoin="round"
    />
  ),
  caption: (
    <g>
      <rect x={2.5} y={4.5} width={19} height={15} rx={1.5} fill="none" stroke="currentColor" strokeWidth={2} />
      <path
        d="M8.600 16L12 7.800L15.400 16M9.800 13.300H14.200"
        fill="none"
        stroke="currentColor"
        strokeWidth={1.9}
        strokeLinecap="round"
        strokeLinejoin="round"
      />
    </g>
  ),
  burst: (
    <path
      d="M12 2.2L13.900 7.400L18.600 4.700L16.900 9.700L22 11.400L17.200 13.700L19.600 18.600L14.700 16.900L12.700 22L10.500 17L5.600 19.400L7.300 14.500L2 12.800L6.800 10.400L4.400 5.500L9.500 7.300Z"
      fill="none"
      stroke="currentColor"
      strokeWidth={1.8}
      strokeLinejoin="round"
    />
  ),
}
export const TOOLS = ['arrow', 'scissors', 'balloon', 'caption', 'burst']

/** The app's row of tools, on its own. `on` is the one in hand. */
export const Tools = ({
  from,
  to,
  on,
  y = 972,
}: {
  from: number
  to: number
  on: (f: number) => string
  y?: number
}) => {
  const f = useCurrentFrame()
  if (f < from || f > to + 12) return null
  const s = pop(f, from),
    out = prog(f, to, to + 12, rush),
    now = on(f),
    i = TOOLS.indexOf(now)
  return (
    <div
      style={{
        position: 'absolute',
        left: 960,
        top: y,
        transform: `translate(-50%, -50%) translateY(${(1 - s) * 220 + out * 260}px)`,
      }}
    >
      <div style={{ ...card(56, 5), display: 'flex', padding: 11, gap: 4, position: 'relative' }}>
        <div
          style={{
            position: 'absolute',
            left: 11 + i * 98,
            top: 11,
            width: 94,
            height: 78,
            borderRadius: 40,
            background: C.yellow,
          }}
        />
        {TOOLS.map((t) => (
          <div
            key={t}
            style={{
              width: 94,
              height: 78,
              position: 'relative',
              display: 'grid',
              placeItems: 'center',
              color: C.black,
            }}
          >
            <svg width={48} height={48} viewBox="0 0 24 24">
              {icons[t]}
            </svg>
          </div>
        ))}
      </div>
    </div>
  )
}
/** Where a tool is on the screen. */
export const toolAt = (t: string, y = 972): [number, number] => [960 + (TOOLS.indexOf(t) - 2) * 98 + 4, y + 8]

export const Button = ({
  children,
  at,
  f,
  wide,
  tone = '#ECECEE',
}: {
  children: ReactNode
  at?: number
  f: number
  wide?: boolean
  tone?: string
}) => {
  const p = at === undefined ? 0 : pressed(f, at)
  return (
    <div
      style={{
        font: `600 27px/1 ${UI}`,
        color: '#1d1d1f',
        background: p > 0.4 ? C.yellow : tone,
        borderRadius: 40,
        padding: '19px 30px 20px',
        textAlign: 'center',
        width: wide ? '100%' : undefined,
        transform: `scale(${1 - p * 0.05})`,
        boxSizing: 'border-box',
      }}
    >
      {children}
    </div>
  )
}

/** A key of the keyboard. */
export const Key = ({
  x,
  y,
  label,
  f,
  hits,
  from,
}: {
  x: number
  y: number
  label: string
  f: number
  hits: number[]
  from: number
}) => {
  const p = Math.max(0, ...hits.map((h) => pressed(f, h))),
    s = clamp(pop(f, from), 0, 2)
  return (
    <div style={{ position: 'absolute', left: x, top: y, transform: `translate(-50%, -50%) scale(${s})` }}>
      <div
        style={{
          width: 112,
          height: 104,
          borderRadius: 22,
          background: C.white,
          border: `5px solid ${C.black}`,
          boxShadow: `0 ${13 - 11 * p}px 0 ${C.black}`,
          transform: `translateY(${11 * p}px)`,
          display: 'grid',
          placeItems: 'center',
          font: `600 50px/1 ${UI}`,
          color: C.black,
        }}
      >
        {label}
      </div>
    </div>
  )
}

/** A path for the pointer: [frame, x, y]. It rests between stops that are the same. */
export const along = (f: number, stops: [number, number, number][], ease = soft): [number, number] => {
  if (f <= stops[0][0]) return [stops[0][1], stops[0][2]]
  for (let i = 1; i < stops.length; i++)
    if (f <= stops[i][0]) {
      const a = stops[i - 1],
        b = stops[i],
        t = prog(f, a[0], b[0], ease),
        dx = b[1] - a[1],
        dy = b[2] - a[2],
        bow = Math.sin(t * Math.PI) * 0.09
      // Hands move in arcs.
      return [a[1] + dx * t + dy * bow, a[2] + dy * t - dx * bow]
    }
  const l = stops[stops.length - 1]
  return [l[1], l[2]]
}
