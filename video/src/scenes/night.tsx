import { AbsoluteFill, Img, staticFile, useCurrentFrame } from 'remotion'
import wordsJson from '../../public/film/words.json'
import { page } from '../book'
import { C } from '../colors'
import { Balloon, Narrator, Noise, slammed, Speed, Svg, type BalloonData, type NoiseData } from '../ink'
import { clamp, glide, knock, land, lerp, pathOf, pop, prog, rush, shake, soft, star } from '../lib'
import { klang, open, S } from '../timing'

export const words = wordsJson as unknown as {
  said: Record<string, BalloonData>
  noises: NoiseData[]
  title: NoiseData
}

/** Bars 1 to 3. Toys on a table, twelve pictures a second. */
export const Night = () => {
  const f = useCurrentFrame(),
    n = Math.min(58, Math.floor(f / 5)),
    near = 1.0 + 0.045 * prog(f, 0, open.word, soft),
    jolt = knock(f, open.word, 0.12) * (f >= open.word ? 1 : 0)
  return (
    <AbsoluteFill style={{ background: '#04060F' }}>
      <AbsoluteFill style={{ transform: `scale(${near + jolt * 0.02})`, transformOrigin: '22% 62%' }}>
        <Img src={staticFile(`opening/${String(n).padStart(3, '0')}.jpg`)} style={{ width: 1920, height: 1080 }} />
      </AbsoluteFill>
      <AbsoluteFill style={{ background: '#03050D', opacity: 0.5 * (1 - prog(f, 0, 26)) }} />
      <Narrator
        text="It was an ordinary night."
        x={96}
        y={78}
        from={open.caption}
        to={open.gone}
        size={62}
        every={11}
        first={10}
      />
      <Narrator text="*SUDDENLY,*" x={96} y={78} from={open.word} size={150} turn={-2.4} first={0} />
    </AbsoluteFill>
  )
}

const LAMP = { x: 1412, y: 178 }

/** The noise fills the picture from the cat's whiskers to the right edge, whatever burst the app drew around it. */
const big = page.effects[0],
  [left0, , wide] = big.reach!,
  SIZE = (1905 - 500) / wide,
  MIDDLE = 500 - left0 * SIZE

/** Bars 4 and 5. The lamp comes on, and ink runs out of it over the whole picture. */
export const Klang = () => {
  const f = useCurrentFrame(),
    t = f - klang.flash
  const blot = 2500 * prog(f, klang.flash + 7, klang.flash + 34, (x) => x * x * (2 - x)),
    shape = star(LAMP.x, LAMP.y, blot, 0.78, 15, 5, 0.1)
  const [sx, sy] = shake(f, [
    { at: klang.flash, by: 26 },
    { at: klang.cat + 8, by: 20 },
  ])
  // Then close to the one who saw it.
  const go = prog(f, klang.cat - 10, klang.cat + 14, glide),
    drift = prog(f, klang.cat + 14, S.title, (x) => x) * 0.07,
    k = lerp(1.05 + 0.03 * prog(f, klang.flash, klang.cat, soft), 2.05 + drift, go)
  const px = lerp(960, 640, go),
    py = lerp(540, 640, go),
    cx = lerp(960, 318, go),
    cy = lerp(540, 598, go)
  const view = `translate(${px + sx}px, ${py + sy}px) scale(${k}) translate(${-cx}px, ${-cy}px)`
  const out = clamp((f - klang.cat + 10) / 13),
    left = out <= 0 ? 1 : (1 + 0.24 * Math.sin(Math.min(1, out * 2) * Math.PI)) * (1 - rush(out))
  return (
    <AbsoluteFill style={{ background: C.black }}>
      <div
        style={{
          position: 'absolute',
          left: 0,
          top: 0,
          width: 1920,
          height: 1080,
          transformOrigin: '0 0',
          transform: view,
        }}
      >
        {blot < 2300 && (
          <Img src={staticFile('photos/lit.jpg')} style={{ position: 'absolute', width: 1920, height: 1080 }} />
        )}
        {blot > 0 && (
          <Img
            src={staticFile('film/lit-ink.jpg')}
            style={{
              position: 'absolute',
              width: 1920,
              height: 1080,
              clipPath: blot < 2300 ? `polygon(${shape.map(([x, y]) => `${x}px ${y}px`).join(',')})` : undefined,
            }}
          />
        )}
        {blot > 0 && blot < 2400 && (
          <Svg>
            <path d={pathOf(shape)} fill="none" stroke={C.white} strokeWidth={46} strokeLinejoin="miter" />
            <path d={pathOf(shape)} fill="none" stroke={C.black} strokeWidth={24} strokeLinejoin="miter" />
            <path
              d={pathOf(star(LAMP.x, LAMP.y, blot * 0.93, 0.78, 15, 5, 0.1))}
              fill="none"
              stroke={C.yellow}
              strokeWidth={20}
              strokeLinejoin="miter"
            />
          </Svg>
        )}
      </div>
      {t < 26 && (
        <Speed x={LAMP.x} y={LAMP.y} color={C.white} inner={300} n={70} opacity={1 - clamp((t - 8) / 18)} thick={1.4} />
      )}
      {left > 0.01 && (
        <Svg style={{ transformOrigin: '0 0', transform: view }}>
          <g transform={`translate(${MIDDLE} 510) rotate(${out * out * 22}) scale(${SIZE * left})`}>
            <Noise
              e={big}
              burst={pop(f, klang.letters[0] - 1, 1.1)}
              pose={slammed(f, (i) => klang.letters[i], 2.2, 20)}
            />
          </g>
        </Svg>
      )}
      {f >= klang.balloon && (
        <Svg>
          <g transform={`translate(${1432 + sx * 0.5} ${424 + sy * 0.5}) scale(8.8)`}>
            <Balloon b={words.said.comic} t={pop(f, klang.balloon, 1.15)} words={f > klang.balloon + 2 ? 1 : 0} />
          </g>
        </Svg>
      )}
      {t < 5 && <AbsoluteFill style={{ background: C.white, opacity: 1 - land(t / 5) }} />}
    </AbsoluteFill>
  )
}
