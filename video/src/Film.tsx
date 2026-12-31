import type { ReactNode } from 'react'
import { AbsoluteFill, Audio, staticFile, useCurrentFrame } from 'remotion'
import { C } from './colors'
import { Svg } from './ink'
import { type P, pathOf, poly, prog, star } from './lib'
import { Again, Noises, Reading, Sharing } from './scenes/loud'
import { Cutting, Dropping, Looks, Louder, Writing } from './scenes/making'
import { Klang, Night } from './scenes/night'
import { End, Title } from './scenes/title'
import { klang, noise, S, TOTAL } from './timing'

const Shot = ({ from, to, children }: { from: number; to: number; children: ReactNode }) => {
  const f = useCurrentFrame()
  return f >= from && f < to ? <AbsoluteFill>{children}</AbsoluteFill> : null
}

/** The next shot bursts through the one before it. */
const Burst = ({
  at,
  len = 20,
  x = 960,
  y = 540,
  children,
}: {
  at: number
  len?: number
  x?: number
  y?: number
  children: ReactNode
}) => {
  const f = useCurrentFrame(),
    t = prog(f, at, at + len, (v) => v * v * (3 - 2 * v)),
    pts = star(x, y, 1700 * t, 0.76, 16, 9, 0.12)
  if (f < at) return null
  if (t >= 1) return <AbsoluteFill>{children}</AbsoluteFill>
  return (
    <>
      <Svg>
        <path d={pathOf(star(x, y, 1700 * t + 34, 0.76, 16, 9, 0.12))} fill={C.black} />
        <path d={pathOf(star(x, y, 1700 * t + 18, 0.76, 16, 9, 0.12))} fill={C.white} />
      </Svg>
      <AbsoluteFill style={{ clipPath: poly(pts) }}>{children}</AbsoluteFill>
    </>
  )
}

/** Or it is the next panel, and we move over to it. */
const Next = ({
  at,
  len = 26,
  before,
  children,
}: {
  at: number
  len?: number
  before: ReactNode
  children: ReactNode
}) => {
  const f = useCurrentFrame(),
    t = prog(f, at, at + len, (v) => (v < 0.5 ? 4 * v ** 3 : 1 - (-2 * v + 2) ** 3 / 2)),
    gap = 46,
    lean = 150,
    w = 1920 + gap + lean
  if (f < at) return <AbsoluteFill>{before}</AbsoluteFill>
  if (t >= 1) return <AbsoluteFill>{children}</AbsoluteFill>
  const side = (x: number, right: boolean): P[] =>
      right
        ? [
            [x + lean, 0],
            [2200, 0],
            [2200, 1080],
            [x, 1080],
          ]
        : [
            [-200, 0],
            [x + lean, 0],
            [x, 1080],
            [-200, 1080],
          ],
    line = (x: number) => <line x1={x + lean} y1={0} x2={x} y2={1080} stroke={C.black} strokeWidth={9} />,
    x = 1920 - w * t
  return (
    <AbsoluteFill style={{ background: C.white }}>
      <AbsoluteFill style={{ clipPath: poly(side(x, false)) }}>
        <AbsoluteFill style={{ transform: `translateX(${-w * t * 0.35}px)` }}>{before}</AbsoluteFill>
      </AbsoluteFill>
      <AbsoluteFill style={{ clipPath: poly(side(x + gap, true)) }}>
        <AbsoluteFill style={{ transform: `translateX(${w * (1 - t) * 0.35}px)` }}>{children}</AbsoluteFill>
      </AbsoluteFill>
      <Svg>
        {line(x)}
        {line(x + gap)}
      </Svg>
    </AbsoluteFill>
  )
}

export const Film = ({ quiet = false }: { quiet?: boolean }) => (
  <AbsoluteFill style={{ background: C.black }}>
    <Shot from={0} to={klang.flash}>
      <Night />
    </Shot>
    <Shot from={klang.flash} to={S.title + 18}>
      <Klang />
    </Shot>
    <Shot from={S.title - 4} to={S.cut}>
      <Burst at={S.title - 4} len={16} x={1290} y={392}>
        <Title />
      </Burst>
    </Shot>
    <Shot from={S.cut} to={S.drop - 18}>
      <Cutting />
    </Shot>
    <Shot from={S.drop - 18} to={S.looks - 14}>
      <Dropping />
    </Shot>
    <Shot from={S.looks - 14} to={S.script - 10}>
      <Looks />
    </Shot>
    <Shot from={S.script - 10} to={S.noise - 14}>
      <Writing />
    </Shot>
    <Shot from={S.noise - 14} to={noise.hits[0]}>
      <Louder />
    </Shot>
    <Shot from={noise.hits[0]} to={S.read}>
      <Noises />
    </Shot>
    <Shot from={S.read} to={S.share - 6}>
      <Reading />
    </Shot>
    <Shot from={S.share - 6} to={S.end + 14}>
      <Sharing />
    </Shot>
    <Shot from={S.end - 14} to={S.again - 14}>
      <Burst at={S.end - 14}>
        <End />
      </Burst>
    </Shot>
    <Shot from={S.again - 14} to={TOTAL}>
      <Next at={S.again - 14} before={<End />}>
        <Again />
      </Next>
    </Shot>
    {!quiet && <Audio src={staticFile('sound/film.wav')} />}
  </AbsoluteFill>
)
