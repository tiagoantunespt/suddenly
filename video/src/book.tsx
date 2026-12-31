import type { CSSProperties, ReactNode } from 'react'
import { Img, staticFile, useCurrentFrame } from 'remotion'
import pageJson from '../public/film/page.json'
import cutsJson from '../public/film/cuts.json'
import { C } from './colors'
import { Balloon, Noise, slammed, type BalloonData, type NoiseData } from './ink'
import {
  knock,
  land,
  lerp,
  linear,
  mix,
  pathOf,
  poly,
  pop,
  prog,
  shake,
  soft,
  star,
  travel,
  type P,
  type Stop,
} from './lib'
import { cut, drop, looks, noise, script, S, type Look } from './timing'

/** The page of the film, exactly as the app saved it, and everything that happens to it between the blank sheet and the last balloon. */
type PanelData = { outline: number[][]; bounds: number[]; picture: number[]; asset: string }
export const page = pageJson as unknown as {
  size: number[]
  border: number
  panels: PanelData[]
  balloons: BalloonData[]
  effects: NoiseData[]
  quiet: { center: number[]; size: number }
}
const stages = (cutsJson as unknown as { outline: number[][] }[][]).map((s) => s.map((p) => square(p.outline as P[])))
export const outlines = page.panels.map((p) => square(p.outline as P[]))
export const photos = ['night', 'lamp', 'startled', 'door']

/** Corners from the top left, clockwise. */
function square(o: P[]): P[] {
  const s = [...o].sort((a, b) => a[1] - b[1]),
    top = s.slice(0, 2).sort((a, b) => a[0] - b[0]),
    low = s.slice(2).sort((a, b) => b[0] - a[0])
  return [...top, ...low]
}

// MARK: The camera

/** The point x, y of the page is at sx, sy on the screen, k pixels to a point. */
export type Cam = { x: number; y: number; k: number; sx: number; sy: number; r: number }
/** One point of the real window is this much of a point of the page. */
export const IN_WINDOW = { x: 232.2, y: 192.4, k: 0.9579, w: 1440, h: 880 }
const W = 1.08
export const inWindow: Cam = {
  x: 480,
  y: 270,
  k: W * IN_WINDOW.k,
  sx: 960 + (IN_WINDOW.x + 480 * IN_WINDOW.k - 720) * W,
  sy: 540 + (IN_WINDOW.y + 270 * IN_WINDOW.k - 440) * W,
  r: 0,
}
const full: Cam = { x: 480, y: 270, k: 2, sx: 960, sy: 540, r: 0 }
const cam = (x: number, y: number, k: number, r = 0): Cam => ({ x, y, k, sx: 960, sy: 540, r })

const fit = (i: number): Cam => {
  const [x, y, w, h] = page.panels[i].bounds
  return cam(x + w / 2, y + h / 2, Math.min((1920 * 0.92) / w, (1080 * 0.92) / h))
}
export const reader = [0, 1, 2, 3].map(fit)

const moves: Stop<Cam>[] = [
  { from: cut.dive - 8, to: cut.dive + 34, v: full },
  { from: drop.dive - 6, to: S.looks + 2, v: cam(211, 384, 5.82) },
  { from: S.looks + 2, to: looks.back, v: cam(209, 386, 6.35), ease: linear },
  { from: looks.back - 4, to: looks.back + 34, v: full },
  { from: S.script - 10, to: S.script + 32, v: { x: 480, y: 270, k: 1.235, sx: 1258, sy: 574, r: 1.1 } },
  { from: script.night - 20, to: script.night + 12, v: cam(262, 142, 3.42, -0.4) },
  { from: script.night + 12, to: script.lamp - 14, v: cam(272, 138, 3.6, 0.3), ease: linear },
  { from: script.lamp - 20, to: script.lamp + 10, v: cam(740, 138, 3.7, 0.6) },
  { from: script.lamp + 10, to: script.cat - 14, v: cam(748, 134, 3.9, 0.2), ease: linear },
  { from: script.cat - 20, to: script.cat + 10, v: cam(184, 392, 3.9, -0.8) },
  { from: script.cat + 10, to: script.door - 12, v: cam(184, 388, 4.1, -0.4), ease: linear },
  { from: script.door - 18, to: script.door + 14, v: cam(560, 382, 3.5, 0.3) },
  { from: script.door + 14, to: script.fish - 20, v: cam(572, 380, 3.66, 0), ease: linear },
  { from: script.fish - 26, to: script.fish + 8, v: cam(690, 380, 3.66, 0) },
  { from: script.fish + 8, to: script.back - 6, v: cam(698, 377, 3.8, -0.3), ease: linear },
  // Back to the whole app, then in again.
  { from: script.back - 12, to: script.back + 22, v: inWindow },
  { from: S.noise - 8, to: noise.click + 4, v: cam(738, 126, 3.9, 0) },
  { from: noise.click + 4, to: noise.hits[0], v: cam(740, 128, 3.75, 0), ease: linear },
]
const bumps = [
  ...cut.slashes.map((at) => ({ at, by: 15 })),
  ...drop.lands.map((at) => ({ at, by: 9 })),
  { at: script.klang + 2, by: 30 },
  { at: script.huh, by: 16 },
  ...looks.picks.map((p) => ({ at: p.f, by: 5 })),
]
export const camera = (f: number): Cam => {
  if (f >= S.read) {
    // The app's reader: from panel to panel, a little over half a second each.
    const c = [1, 2, 3].reduce((now, i) => {
      const at = READ[i]
      return travel(f, now, [{ from: at - 16, to: at + 14, v: reader[i], ease: soft }])
    }, reader[0])
    return c
  }
  const c = travel(f, inWindow, moves),
    [sx, sy] = shake(f, bumps),
    punch = 1 + 0.035 * drop.lands.reduce((s, at) => s + knock(f, at, 0.3), 0) * 0.4
  return { ...c, k: c.k * punch, sx: c.sx + sx, sy: c.sy + sy }
}
const READ = [S.read, S.read + 48, S.read + 96, S.read + 144]

export const Placed = ({ c, children, style }: { c: Cam; children: ReactNode; style?: CSSProperties }) => (
  <div
    style={{
      position: 'absolute',
      left: 0,
      top: 0,
      width: 960,
      height: 540,
      transformOrigin: '0 0',
      transform: `translate(${c.sx}px, ${c.sy}px) rotate(${c.r}deg) scale(${c.k}) translate(${-c.x}px, ${-c.y}px)`,
      ...style,
    }}
  >
    {children}
  </div>
)
/** Where a point of the page is on the screen. */
export const onScreen = (c: Cam, p: P): P => {
  const a = (c.r * Math.PI) / 180,
    x = (p[0] - c.x) * c.k,
    y = (p[1] - c.y) * c.k
  return [c.sx + x * Math.cos(a) - y * Math.sin(a), c.sy + x * Math.sin(a) + y * Math.cos(a)]
}

const over: CSSProperties = { position: 'absolute', left: 0, top: 0, width: 960, height: 540 }
export const PageSvg = ({ children, clip }: { children: ReactNode; clip?: string }) => (
  <svg viewBox="0 0 960 540" style={{ ...over, overflow: 'visible', clipPath: clip }}>
    {children}
  </svg>
)

// MARK: Pictures

const file = (look: Look, close: boolean) => staticFile(`film/${close ? 'close' : 'page'}-${look}.jpg`)
/** A panel's picture in one look. The third panel has a finer one, since the camera goes in there. */
const Picture = ({ i, look }: { i: number; look: Look }) => {
  const [x, y, w, h] = page.panels[i].picture
  return i === 2 ? (
    <Img src={file(look, true)} style={{ position: 'absolute', left: x, top: y, width: w, height: h }} />
  ) : (
    <Img src={file(look, false)} style={over} />
  )
}

/** The slanted edge that pulls a new look over the old one. `t` from 0 to 1 across the box. */
const edge = (t: number, [x0, y0, w, h]: number[], lean = 0.24): P[] => {
  const l = h * lean,
    x = lerp(x0 - l - 8, x0 + w + 8, t)
  return [
    [x0 - 400, y0 - 20],
    [x + l, y0 - 20],
    [x, y0 + h + 20],
    [x0 - 400, y0 + h + 20],
  ]
}

/** Which look is up, and which one is being pulled over it. */
const lookAt = (
  f: number,
  picks: { f: number; look: Look }[],
  first: Look,
  len: number,
): { under: Look; top?: Look; t: number } => {
  let under = first
  for (const p of picks) {
    if (f < p.f) break
    if (f < p.f + len) return { under, top: p.look, t: land((f - p.f + 1) / len) }
    under = p.look
  }
  return { under, t: 0 }
}

const landed = (f: number, i: number) => prog(f, drop.lands[i], drop.lands[i] + 9, land)
export const PRINT = 176 // how wide a loose print is, in points of the page
/** Where each print is let go. */
export const spots: P[] = [
  [250, 140],
  [724, 126],
  [176, 396],
  [640, 392],
]
export const tilts = [-5, 4, -4, 5]

const Panel = ({ f, i }: { f: number; i: number }) => {
  const t = landed(f, i),
    out = outlines[i],
    [px, py, pw, ph] = page.panels[i].picture
  if (f < drop.lands[i]) return null
  // Opens up until the picture fills the screen, and closes again.
  const open = i === 2 ? prog(f, drop.dive + 34, S.looks + 4) - prog(f, looks.back + 2, looks.back + 26) : 0
  const all: P[] = [
    [px, py],
    [px + pw, py],
    [px + pw, py + ph],
    [px, py + ph],
  ]
  const w = PRINT,
    h = (PRINT * ph) / pw,
    [cx, cy] = spots[i],
    loose: P[] = [
      [cx - w / 2, cy - h / 2],
      [cx + w / 2, cy - h / 2],
      [cx + w / 2, cy + h / 2],
      [cx - w / 2, cy + h / 2],
    ]
  const shape = out.map((p, k) => mix(mix(loose[k], p, t), all[k], open)) as P[]
  const inked = f - drop.lands[i] - drop.inks,
    r = 660 * prog(inked, 0, 17, soft),
    blot = star(cx, cy, r, 0.8, 16, i * 7 + 3, i)
  const close = i === 2 && f > drop.dive && f < looks.back + 8
  const now = i === 2 && f < looks.back + 10 ? lookAt(f, looks.picks, 'ink', 13) : lookAt(f, looks.page, 'ink', 10)
  const box = close ? [px, py, pw, ph] : [0, 0, 960, 540],
    sweep = now.top ? edge(now.t, box) : null
  const plain = inked < 18,
    line = page.border * lerp(1, 0.4, open)
  return (
    <div
      style={{
        ...over,
        zIndex: open > 0 ? 2 : 0,
        transformOrigin: `${cx}px ${cy}px`,
        transform: t < 1 ? `rotate(${tilts[i] * (1 - t)}deg)` : undefined,
      }}
    >
      {t < 1 && (
        <PageSvg>
          <path d={pathOf(shape)} fill={C.white} stroke={C.white} strokeWidth={12 * (1 - t)} strokeLinejoin="miter" />
        </PageSvg>
      )}
      <div style={{ ...over, clipPath: poly(shape) }}>
        {plain && (
          <Img
            src={staticFile(`photos/${photos[i]}.jpg`)}
            style={{
              position: 'absolute',
              left: lerp(cx - w / 2, px, t),
              top: lerp(cy - h / 2, py, t),
              width: lerp(w, pw, t),
              height: lerp(h, ph, t),
            }}
          />
        )}
        {inked > 0 && (
          <div style={{ ...over, clipPath: plain ? poly(blot) : undefined }}>
            <Picture i={i} look={now.under} />
          </div>
        )}
        {sweep && now.top && (
          <div style={{ ...over, clipPath: poly(sweep) }}>
            <Picture i={i} look={now.top} />
          </div>
        )}
        <PageSvg>
          {plain && inked > 0 && (
            <>
              <path d={pathOf(blot)} fill="none" stroke={C.white} strokeWidth={11} strokeLinejoin="miter" />
              <path d={pathOf(blot)} fill="none" stroke={C.black} strokeWidth={5} strokeLinejoin="miter" />
            </>
          )}
          {sweep && (
            <>
              <line
                x1={sweep[1][0]}
                y1={sweep[1][1]}
                x2={sweep[2][0]}
                y2={sweep[2][1]}
                stroke={C.black}
                strokeWidth={close ? 6 : 11}
              />
              <line
                x1={sweep[1][0]}
                y1={sweep[1][1]}
                x2={sweep[2][0]}
                y2={sweep[2][1]}
                stroke={C.white}
                strokeWidth={close ? 3.4 : 7}
              />
            </>
          )}
        </PageSvg>
      </div>
      <PageSvg>
        <path d={pathOf(shape)} fill="none" stroke={C.black} strokeWidth={line} strokeLinejoin="miter" />
      </PageSvg>
    </div>
  )
}

// MARK: Cutting

const pairs = [
    [0, 1],
    [0, 1],
    [2, 3],
  ],
  ways: P[] = [
    [0, 1],
    [1, 0],
    [1, 0],
  ]
/** The lines the knife is pulled along. */
export const knife: [P, P][] = [
  [
    [14, 266],
    [946, 238],
  ],
  [
    [556, 14],
    [524, 244],
  ],
  [
    [316, 262],
    [350, 526],
  ],
]
const Blank = ({ f }: { f: number }) => {
  const n = cut.slashes.filter((at) => f >= at).length
  return (
    <PageSvg>
      {stages[n].map((o, i) => {
        // A cut springs open, further than it stays.
        const t = n ? f - cut.slashes[n - 1] : 99,
          side = n ? pairs[n - 1].indexOf(i) : -1,
          by =
            side < 0 ? 0 : (side ? 1 : -1) * (-4.6 * Math.exp(-0.5 * t) + 13 * Math.exp(-0.15 * t) * Math.sin(0.4 * t)),
          way = ways[Math.max(0, n - 1)]
        const mx = o.reduce((s, p) => s + p[0], 0) / 4,
          my = o.reduce((s, p) => s + p[1], 0) / 4,
          u = 5
        if (f >= drop.lands[i] + 9 && n === 3) return null
        return (
          <g key={`${n}.${i}`} transform={`translate(${way[0] * by} ${way[1] * by})`}>
            <path d={pathOf(o)} fill="#F1FAFD" stroke={C.black} strokeWidth={page.border} strokeLinejoin="miter" />
            <path
              d={`M${mx - u} ${my}H${mx + u}M${mx} ${my - u}V${my + u}`}
              stroke={C.pencil}
              strokeWidth={1.1}
              opacity={0.7}
              strokeLinecap="round"
            />
          </g>
        )
      })}
    </PageSvg>
  )
}

// MARK: Lettering

const klang = page.effects[0]
/** Before anyone made it louder: as the app placed it. */
export const quiet = { x: page.quiet.center[0], y: page.quiet.center[1], k: page.quiet.size / klang.size }
export const loud = (f: number) => prog(f, noise.grab + 2, noise.let, soft)
const Letters = ({ f }: { f: number }) => {
  const [said, thought, huh, robot, fish] = page.balloons,
    s = script
  if (f < s.ordinary) return null
  const l = loud(f),
    k = lerp(quiet.k, 1, l) * (1 + 0.05 * knock(f, noise.let, 0.25) * (f >= noise.let ? 1 : 0))
  return (
    <PageSvg>
      <Balloon b={said} t={pop(f, s.ordinary)} />
      <Balloon
        b={thought}
        t={pop(f, s.thought)}
        puffs={f < s.puffs[0] ? 0 : (s.puffs.filter((at) => f >= at).length / 3) * 1.0}
      />
      {f >= s.klang && (
        <g
          transform={`translate(${lerp(quiet.x, klang.center[0], l)} ${lerp(quiet.y, klang.center[1], l)}) scale(${k})`}
        >
          <Noise
            e={klang}
            burst={pop(f, s.klang)}
            pose={f < s.klang + 50 ? slammed(f, (i) => s.klang + 2 + i * 3, 1.8) : undefined}
          />
        </g>
      )}
      <Balloon b={huh} t={pop(f, s.huh, 1.2)} />
      <Balloon b={robot} t={pop(f, s.robot)} />
      <Balloon b={fish} t={pop(f, s.fish)} />
    </PageSvg>
  )
}

/** What the app shows around a selected sound effect. */
const Grips = ({ f }: { f: number }) => {
  if (f < noise.click || f >= noise.hits[0]) return null
  const l = loud(f),
    k = lerp(quiet.k, 1, l),
    [x, y, w, h] = klang.reach!,
    u = 1 / camera(f).k,
    r = 13 * u
  const pts: P[] = [
    [x, y],
    [x + w, y],
    [x + w, y + h],
    [x, y + h],
  ].map(([a, b]) => [a * k, b * k])
  const top: P = [(x + w / 2) * k, y * k - 46 * u]
  return (
    <PageSvg>
      <g
        transform={`translate(${lerp(quiet.x, klang.center[0], l)} ${lerp(quiet.y, klang.center[1], l)}) rotate(${(klang.turn * 180) / Math.PI})`}
      >
        <path d={pathOf(pts)} fill="none" stroke={C.pencil} strokeWidth={5 * u} />
        {[...pts, top].map(([a, b], i) => (
          <circle key={i} cx={a} cy={b} r={r} fill={C.white} stroke={C.pencil} strokeWidth={5 * u} />
        ))}
      </g>
    </PageSvg>
  )
}
/** The lower right corner, on the page. */
export const grip = (f: number): P => {
  const l = loud(f),
    k = lerp(quiet.k, 1, l),
    [x, y, w, h] = klang.reach!,
    a = klang.turn,
    X = (x + w) * k,
    Y = (y + h) * k
  return [
    lerp(quiet.x, klang.center[0], l) + X * Math.cos(a) - Y * Math.sin(a),
    lerp(quiet.y, klang.center[1], l) + X * Math.sin(a) + Y * Math.cos(a),
  ]
}

// MARK: Put together

/** The page at a frame of the film, seen by the film's camera or another one. */
/** `bare`: without its shadow. `bleed`: the paper goes on past the edge of the screen, so nothing shows behind it when the page is hit. */
export const Page = ({
  at,
  c,
  bare = false,
  bleed = false,
}: {
  at?: number
  c?: Cam
  bare?: boolean
  bleed?: boolean
}) => {
  const now = useCurrentFrame(),
    f = at ?? now,
    k = c ?? camera(f)
  return (
    <Placed c={k}>
      {!bare && !bleed && <div style={{ ...over, background: C.black, transform: 'translate(7px, 8px)' }} />}
      <div
        style={{ ...over, background: C.white, ...(bleed ? { left: -40, top: -40, width: 1040, height: 620 } : {}) }}
      />
      {f < drop.lands[3] + 9 && <Blank f={f} />}
      {[0, 1, 2, 3].map((i) => (
        <Panel key={i} f={f} i={i} />
      ))}
      <Letters f={f} />
      <Grips f={f} />
    </Placed>
  )
}

/** Everything around one panel goes dark, as in the app's reader. */
export const Shade = () => {
  const f = useCurrentFrame(),
    c = camera(f)
  let shape = outlines[0]
  for (const i of [1, 2, 3]) {
    const t = prog(f, READ[i] - 16, READ[i] + 14, soft)
    shape = shape.map((p, k) => mix(p, outlines[i][k], t))
  }
  const dark = 0.82 * prog(f, S.read, S.read + 8, linear)
  return (
    <Placed c={c}>
      <PageSvg>
        <path fillRule="evenodd" d={`M-3000 -3000H4000V4000H-3000Z${pathOf(shape)}`} fill="#08070C" opacity={dark} />
      </PageSvg>
    </Placed>
  )
}
