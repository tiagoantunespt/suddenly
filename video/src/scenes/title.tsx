import type { ReactNode } from 'react'
import { AbsoluteFill, Img, staticFile, useCurrentFrame } from 'remotion'
import { C } from '../colors'
import { Narrator, Noise, type Pose, Rays, Sheet, Svg, slammed } from '../ink'
import { glide, lerp, type P, pathOf, pop, prog, rush, shake } from '../lib'
import { end, S, title } from '../timing'
import { words } from './night'

/** The balloon of the app's icon, point by point, around its middle. It is 1024 wide. */
const long = [1, 0.9, 1.04, 0.92, 1, 0.94, 1.05, 0.9, 1, 0.93, 1.03, 0.9, 1.02, 0.94]
const burst = (k: number): P => {
  if (k === 17) return [286 - 512, 880 - 512]
  const a = ((k - 0.5) / 28) * 2 * Math.PI - Math.PI / 2,
    r = k % 2 ? 352 * long[(k - 1) / 2] : 264
  return [Math.cos(a) * r * 1.02, 486 - 512 + Math.sin(a) * r * 0.96]
}
/** In the icon even points are the inner ones. */
const icon: P[] = Array.from({ length: 28 }, (_, k) => burst(k))
const wide: P[] = icon.map(([x, y], k) => (k === 17 ? [-560, 392] : [x * 2.36, (y + 26) * 1.12 - 40]))

const Bang = ({ s }: { s: number }) => (
  <g transform={`translate(0 0) scale(${s})`} strokeLinejoin="round">
    {[
      ['translate(-499 -499)', C.black, 16],
      ['translate(-512 -512)', C.red, 16],
    ].map(([t, c, w], i) => (
      <g key={i} transform={t as string} fill={c as string} stroke={C.black} strokeWidth={w as number}>
        <path d="M450 326L580 312L550 532L480 540Z" strokeWidth={26 + 16} stroke={C.black} />
        <path d="M450 326L580 312L550 532L480 540Z" stroke={c as string} strokeWidth={26} />
        <ellipse cx={514} cy={631} rx={47} ry={47} />
      </g>
    ))}
  </g>
)

const SIDE = 360 * (824 / 1024) // the icon's plate on the screen

/** The name of the thing: letters land one after the other in a shout balloon, and the whole card is the app's icon seen from close by. */
const Card = ({
  letters,
  fold,
  children,
  spin,
  y = 486,
  size = 1,
}: {
  letters: (k: number) => number
  fold: number
  children?: ReactNode
  spin: number
  y?: number
  size?: number
}) => {
  const f = useCurrentFrame(),
    first = letters(0),
    t = glide(fold),
    k = lerp(1, SIDE / 1080, t),
    cut = lerp(0, 420, t)
  const [sx, sy] = shake(
    f,
    Array.from({ length: 8 }, (_, i) => ({ at: letters(i), by: 5 + i })),
  )
  const grow =
      0.55 +
      0.45 * pop(f, first - 2) +
      0.012 * Math.min(8, Array.from({ length: 8 }, (_, i) => letters(i)).filter((x) => f >= x).length),
    pts = wide.map((p, i) => [lerp(p[0], icon[i][0] * 1.31, t), lerp(p[1], icon[i][1] * 1.31, t)] as P)
  const hit = slammed(f, letters, 2.1, 16)
  const pose = (i: number): Pose => {
    const p = hit(i),
      b = words.title.boxes[i],
      x = b[0] + b[2] / 2,
      sway = Math.sin((f - letters(i)) / 13 + i * 0.8) * 1.3
    return { ...p, r: (p.r ?? 0) + sway * 0.5, y: (p.y ?? 0) + sway, x: -x * t * 0.95, s: (p.s ?? 1) * (1 - t * 0.9) }
  }
  return (
    <div style={{ position: 'absolute', inset: 0, transform: `scale(${k})` }}>
      <div
        style={{
          position: 'absolute',
          inset: 0,
          clipPath: `inset(0px ${cut}px 0px ${cut}px round ${lerp(0, 244, t)}px)`,
        }}
      >
        <Sheet color="#FFD02C" dots={C.orange} fall="corner" pitch={38}>
          <div style={{ position: 'absolute', inset: 0, opacity: 1 - t }}>
            <Rays color="#FFDF57" n={16} turn={spin} y={520} width={0.62} />
          </div>
          <Sheet color="transparent" dots={C.orange} fall="corner" pitch={38} />
          <Svg>
            <g transform={`translate(${960 + sx} ${lerp(y, 540, t) + sy}) scale(${lerp(grow * size, 1, t)})`}>
              <path
                d={pathOf(pts)}
                transform="translate(15 18)"
                fill={C.black}
                stroke={C.black}
                strokeWidth={26}
                strokeLinejoin="miter"
                strokeMiterlimit={6}
                opacity={1 - t}
              />
              <path
                d={pathOf(pts)}
                fill={C.white}
                stroke={C.black}
                strokeWidth={lerp(22, 42, t)}
                strokeLinejoin="miter"
                strokeMiterlimit={6}
              />
              {t < 0.97 && (
                <g transform={`translate(0 ${lerp(-22, 0, t)}) scale(${lerp(3.18, 2.2, t)})`}>
                  <Noise e={words.title} pose={pose} />
                </g>
              )}
              {t > 0.3 && <Bang s={1.31 * pop(prog(fold, 0.42, 1, (x) => x) * 26, 0)} />}
            </g>
          </Svg>
        </Sheet>
        {children}
      </div>
      {t > 0 && (
        <div
          style={{
            position: 'absolute',
            left: cut,
            top: 0,
            right: cut,
            bottom: 0,
            borderRadius: lerp(0, 244, t),
            boxShadow: `inset 0 0 0 ${34 * t}px ${C.black}, ${36 * t}px ${40 * t}px 0 ${C.black}`,
          }}
        />
      )}
    </div>
  )
}

/** The two of them, cut out by the app. */
const Toy = ({
  who,
  x,
  y,
  w,
  at,
  turn,
  away,
}: {
  who: string
  x: number
  y: number
  w: number
  at: number
  turn: number
  away?: number
}) => {
  const f = useCurrentFrame(),
    s = pop(f, at, 0.85),
    out = away === undefined ? 0 : prog(f, away, away + 14, rush)
  if (f < at) return null
  return (
    <Img
      src={staticFile(`film/${who}.png`)}
      style={{
        position: 'absolute',
        left: x - w / 2,
        top: y - w + (1 - s) * 700 + out * 800,
        width: w,
        transformOrigin: '50% 100%',
        transform: `rotate(${turn + Math.sin((f - at) / 15) * 1.4}deg) scale(${1 + (1 - Math.min(s, 1)) * 0}, ${0.8 + 0.2 * s})`,
        filter: 'drop-shadow(10px 12px 0 #14121A)',
      }}
    />
  )
}

export const Title = () => {
  const f = useCurrentFrame(),
    fold = prog(f, title.fold, S.cut, (x) => x)
  return (
    <Sheet color={C.cyan} dots="#0E8FC4" fall="edges" pitch={40}>
      <Card letters={(k) => title.letters[k]} fold={fold} spin={(f - S.title) / 190}>
        <Narrator
          text="The comic maker for your Mac."
          x={960}
          y={866}
          anchor="center"
          from={title.line}
          to={title.fold - 6}
          size={70}
          turn={-1.2}
          every={3}
        />
        <Toy who="robot" x={1655} y={1130} w={620} at={title.cast} turn={5} away={title.fold - 8} />
        <Toy who="cat" x={262} y={1110} w={560} at={title.cast + 8} turn={-3} away={title.fold - 8} />
      </Card>
    </Sheet>
  )
}

const Chip = ({
  text,
  x,
  y,
  at,
  color,
  turn,
}: {
  text: string
  x: number
  y: number
  at: number
  color: string
  turn: number
}) => {
  const f = useCurrentFrame(),
    t = f - at
  if (t < 0) return null
  const s = 1 + 0.9 * Math.exp(-0.5 * t) - 0.12 * Math.exp(-0.2 * t) * Math.sin(0.5 * t)
  return (
    <div
      style={{
        position: 'absolute',
        left: x,
        top: y,
        transform: `translate(-50%, -50%) rotate(${turn}deg) scale(${s})`,
        font: '700 62px/1 Letters',
        color: C.white,
        background: color,
        border: `6px solid ${C.black}`,
        boxShadow: `9px 10px 0 ${C.black}`,
        borderRadius: 18,
        padding: '20px 34px 16px',
        whiteSpace: 'pre',
      }}
    >
      {text}
    </div>
  )
}

export const End = () => {
  const f = useCurrentFrame()
  return (
    <AbsoluteFill>
      <Card letters={(k) => end.letters[k]} fold={0} spin={(f - S.end) / 190} y={428} size={0.93}>
        <Toy who="robot" x={1655} y={1130} w={620} at={end.letters[7] + 6} turn={5} />
        <Toy who="cat" x={262} y={1110} w={560} at={end.letters[7] + 14} turn={-3} />
        <Chip text="Free" x={664} y={866} at={end.chips[0]} color={C.red} turn={-3} />
        <Chip text="Open source" x={1070} y={862} at={end.chips[1]} color={C.violet} turn={1.5} />
        <Chip text="Made for the Mac" x={944} y={982} at={end.chips[2]} color={C.cyan} turn={-1.5} />
      </Card>
    </AbsoluteFill>
  )
}
