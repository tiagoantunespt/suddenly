import type { CSSProperties } from 'react'
import { AbsoluteFill, Img, staticFile, useCurrentFrame } from 'remotion'
import { camera, grip, knife, onScreen, Page, PRINT, page, photos, quiet, spots, tilts } from '../book'
import { C } from '../colors'
import { UI } from '../fonts'
import { Cursor, card, Hit, Narrator, pressed, Sheet, Svg, Tick } from '../ink'
import { clamp, dice, knock, lerp, type P, pathOf, pop, prog, rush, spread } from '../lib'
import { cut, drop, type Look, looks, noise, S, SCRIPT, script } from '../timing'
import { along, Button, MacWindow, Tools, toolAt } from '../ui'

/** The table everything lies on. */
export const Table = ({ color = C.cyan, dots = '#0E8FC4' }: { color?: string; dots?: string }) => (
  <Sheet color={color} dots={dots} fall="edges" pitch={40} />
)

/** Big printed words, for names. */
export const Boom = ({
  text,
  x,
  y,
  size,
  at,
  fill = C.white,
  depth = 9,
  line = 0.13,
  turn = -4,
  anchor = 'start',
  f,
}: {
  text: string
  x: number
  y: number
  size: number
  at: number
  fill?: string
  depth?: number
  line?: number
  turn?: number
  anchor?: 'start' | 'middle' | 'end'
  f: number
}) => {
  const t = f - at
  if (t < 0) return null
  const s = 1 + 1.1 * Math.exp(-0.5 * t) - 0.12 * Math.exp(-0.18 * t) * Math.sin(0.5 * t),
    base: CSSProperties = { fontFamily: 'Boom', fontSize: size }
  return (
    <g
      transform={`translate(${x} ${y}) rotate(${turn + spread(at, 5) * Math.exp(-0.4 * t)}) scale(${s})`}
      textAnchor={anchor}
      strokeLinejoin="round"
    >
      {Array.from({ length: depth }, (_, i) => (
        <text
          key={i}
          style={base}
          x={(depth - i) * 1.1}
          y={(depth - i) * 1.1}
          fill={C.black}
          stroke={C.black}
          strokeWidth={size * line}
        >
          {text}
        </text>
      ))}
      <text style={base} fill={C.black} stroke={C.black} strokeWidth={size * line}>
        {text}
      </text>
      <text style={base} fill={fill}>
        {text}
      </text>
    </g>
  )
}

// MARK: Bars 8 to 10

const px = (p: P): P => [p[0] * 2, p[1] * 2]
const Slash = ({ at, a, b, seed, color }: { at: number; a: P; b: P; seed: number; color: string }) => {
  const f = useCurrentFrame(),
    t = f - at,
    [x0, y0] = px(a),
    [x1, y1] = px(b),
    l = Math.hypot(x1 - x0, y1 - y0),
    ux = (x1 - x0) / l,
    uy = (y1 - y0) / l
  if (t < -11 || t > 34) return null
  const go = prog(f, at - 10, at, (x) => x * x),
    tip: P = [lerp(x0, x1, go), lerp(y0, y1, go)]
  // Before: the app's dashed guide. After: the blade, and what it threw up.
  const s = clamp(t / 13),
    from = lerp(-0.08, 1.04, s ** 2.2),
    to = 1.09,
    A: P = [x0 + ux * l * from, y0 + uy * l * from],
    B: P = [x0 + ux * l * to, y0 + uy * l * to]
  const blade = (w: number, m: number): string => {
      const M: P = [lerp(A[0], B[0], m), lerp(A[1], B[1], m)]
      return pathOf([A, [M[0] - uy * w, M[1] + ux * w], B, [M[0] + uy * w, M[1] - ux * w]])
    },
    wide = 96 * Math.exp(-0.13 * Math.max(0, t))
  return (
    <Svg>
      {t < 0 && (
        <>
          <line x1={x0} y1={y0} x2={tip[0]} y2={tip[1]} stroke={C.white} strokeWidth={18} />
          <line x1={x0} y1={y0} x2={tip[0]} y2={tip[1]} stroke={C.pencil} strokeWidth={5} strokeDasharray="18 12" />
        </>
      )}
      {t >= 0 && t < 13 && (
        <g strokeLinejoin="miter" strokeMiterlimit={12} stroke={C.black}>
          <path d={blade(wide, 0.68)} fill={color} strokeWidth={9} />
          <path d={blade(wide * 0.42, 0.8)} fill={C.white} stroke="none" />
        </g>
      )}
      {t >= 0 &&
        Array.from({ length: 16 }, (_, i) => {
          const q = dice(seed * 40 + i),
            side = i % 2 ? 1 : -1,
            v = 9 + dice(seed * 50 + i) * 17,
            X = x0 + ux * l * q + (-uy * side * v + ux * 6) * t,
            Y = y0 + uy * l * q + (ux * side * v + uy * 6) * t + 0.75 * t * t,
            r = 14 + dice(i + seed) * 20
          return (
            <path
              key={i}
              d="M-1 -0.7L1.1 -0.2L-0.3 0.9Z"
              transform={`translate(${X} ${Y}) rotate(${t * (12 + i * 3)}) scale(${r})`}
              fill={[C.white, color, C.sky][i % 3]}
              stroke={C.black}
              strokeWidth={0.24}
              strokeLinejoin="round"
            />
          )
        })}
    </Svg>
  )
}

export const Cutting = () => {
  const f = useCurrentFrame(),
    c = camera(f),
    open = f - cut.window,
    s = open < 0 ? 0 : lerp(0.16, 1, 1 - Math.exp(-0.2 * open) * Math.cos(0.17 * open)),
    diving = f < cut.dive + 36,
    tap = pressed(f, cut.click),
    pick = at768
  const pen = along(f, [
    [676, 1560, 1190],
    [692, 982, 566],
    [cut.window + 6, 982, 566],
    [762, ...toolAt('scissors')],
    [770, ...toolAt('scissors')],
    [782, ...px(knife[0][0])],
  ])
  let hand: [number, number] = pen
  knife.forEach(([a, b], k) => {
    const at = cut.slashes[k],
      A = px(a),
      B = px(b),
      next = knife[k + 1] ? px(knife[k + 1][0]) : ([1330, 1220] as P)
    if (f > at - 10) {
      const go = prog(f, at - 10, at, (x) => x * x)
      hand = [lerp(A[0], B[0], go), lerp(A[1], B[1], go)]
    }
    if (f > at + 3)
      hand = along(f, [
        [at + 3, ...B],
        [knife[k + 1] ? cut.slashes[k + 1] - 13 : at + 42, ...next],
      ])
  })
  return (
    <AbsoluteFill>
      {diving && <Table />}
      {f < cut.window + 14 && (
        <div
          style={{
            position: 'absolute',
            left: 960 - 180,
            top: 540 - 180,
            width: 360,
            height: 360,
            transform: `scale(${1 - tap * 0.09})`,
          }}
        >
          <div
            style={{
              position: 'absolute',
              left: 35 + 9.7,
              top: 35 + 10.7,
              width: 290,
              height: 290,
              borderRadius: 66,
              background: C.black,
            }}
          />
          <Img src={staticFile('film/icon.png')} style={{ position: 'absolute', width: 360, height: 360 }} />
        </div>
      )}
      <Tick at={cut.click} x={972} y={556} r={46} />
      {open >= 0 && (
        <div style={{ position: 'absolute', inset: 0, transform: `scale(${s})`, transformOrigin: '960px 540px' }}>
          {diving && <MacWindow c={c} shot="blank" title="Untitled" />}
          <Page bare={diving} bleed={!diving} />
        </div>
      )}
      {knife.map(([a, b], k) => (
        <Slash key={k} at={cut.slashes[k]} a={a} b={b} seed={k + 1} color={[C.yellow, C.cyan, C.magenta][k]} />
      ))}
      <Tools from={750} to={S.drop - 44} on={(g) => (g < pick ? 'arrow' : 'scissors')} />
      <Tick at={pick} x={toolAt('scissors')[0]} y={toolAt('scissors')[1]} r={52} />
      <Narrator text="Cut a page into panels." x={96} y={78} from={cut.caption + 12} to={S.drop - 26} size={66} />
      <Cursor x={hand[0]} y={hand[1]} press={Math.max(tap, pressed(f, pick), f > cut.slashes[0] - 12 ? 0.35 : 0)} />
    </AbsoluteFill>
  )
}
const at768 = cut.dive + 24

// MARK: Bars 11 to 13

const Print = ({ i, x, y, turn, lift = 1 }: { i: number; x: number; y: number; turn: number; lift?: number }) => {
  const [, , pw, ph] = page.panels[i].picture,
    w = PRINT * 2,
    h = (w * ph) / pw
  return (
    <div
      style={{
        position: 'absolute',
        left: x - w / 2 - 13,
        top: y - h / 2 - 13,
        padding: 13,
        background: C.white,
        transform: `rotate(${turn}deg)`,
        boxShadow: `0 0 0 3.5px ${C.black}, ${12 * lift}px ${16 * lift}px 0 3px rgba(20,18,26,.9)`,
      }}
    >
      <Img src={staticFile(`photos/${photos[i]}.jpg`)} style={{ width: w, height: h, display: 'block' }} />
    </div>
  )
}

export const Dropping = () => {
  const f = useCurrentFrame(),
    s = spots.map(px),
    c = camera(f),
    cat = onScreen(c, [186, 400])
  const hand = along(f, [
    [drop.stack - 16, 1880, 1300],
    [drop.lands[0], ...s[0]],
    [drop.lands[0] + 3, ...s[0]],
    [drop.lands[1], ...s[1]],
    [drop.lands[1] + 3, ...s[1]],
    [drop.lands[2], ...s[2]],
    [drop.lands[2] + 3, ...s[2]],
    [drop.lands[3], ...s[3]],
    [drop.lands[3] + 14, s[3][0] + 26, s[3][1] + 30],
    [drop.dive - 14, 372, 800],
    [drop.dive - 4, 372, 800],
  ])
  const at = f > drop.dive - 4 ? cat : hand,
    before = along(f - 3, [
      [drop.stack - 16, 1880, 1300],
      [drop.lands[0], ...s[0]],
      [drop.lands[1], ...s[1]],
      [drop.lands[2], ...s[2]],
      [drop.lands[3], ...s[3]],
    ]),
    lean = clamp((hand[0] - before[0]) / 14, -12, 12)
  return (
    <AbsoluteFill>
      <Page bleed />
      {drop.lands.map((l, i) => (
        <Hit
          key={i}
          at={l}
          x={s[i][0]}
          y={s[i][1]}
          r={420}
          ring={0.8}
          color={[C.yellow, C.cyan, C.yellow, C.magenta][i]}
          n={15}
        />
      ))}
      {[3, 2, 1, 0].map((i) => {
        if (f >= drop.lands[i]) return null
        // What is still in the hand is fanned out behind the next one.
        const top = drop.lands.findIndex((l) => f < l),
          n = i - top,
          since = top ? f - drop.lands[top - 1] : 99,
          m = n + Math.exp(-0.35 * since)
        return (
          <Print
            key={i}
            i={i}
            x={hand[0] + m * 26}
            y={hand[1] + m * 20}
            turn={lerp(tilts[i], tilts[i] + (n ? 9 * (i % 2 ? 1 : -1) : 0), clamp(m)) + lean}
            lift={1.2}
          />
        )
      })}
      <Narrator text="Drop in your pictures." x={96} y={78} from={drop.caption} to={drop.dive - 6} size={66} />
      {f < S.looks + 12 && (
        <Cursor
          x={at[0]}
          y={at[1]}
          press={Math.max(
            ...drop.lands.map((l) => pressed(f, l)),
            pressed(f, drop.dive - 6),
            f < drop.lands[3] ? 0.3 : 0,
          )}
        />
      )}
      <Tick at={drop.dive - 6} x={372} y={800} r={46} color={C.white} />
    </AbsoluteFill>
  )
}

// MARK: Bars 14 to 17

const tiles: { look: Look; name: string }[] = [
  { look: 'original', name: 'Untouched' },
  { look: 'ink', name: 'Ink' },
  { look: 'newsprint', name: 'Newsprint' },
  { look: 'pop', name: 'Pop' },
  { look: 'noir', name: 'Noir' },
  { look: 'manga', name: 'Manga' },
]
const PAL = { x: 1332, y: 196, w: 214, h: 143 }
const tileAt = (look: Look): P => {
  const i = tiles.findIndex((t) => t.look === look)
  return [PAL.x + 36 + PAL.w / 2 + (i % 2) * (PAL.w + 24), PAL.y + 98 + PAL.h / 2 + Math.floor(i / 2) * (PAL.h + 54)]
}
const shout: Partial<Record<Look, string>> = {
  ink: C.white,
  newsprint: C.yellow,
  pop: '#FFFDF2',
  noir: C.white,
  manga: C.white,
}

export const Looks = () => {
  const f = useCurrentFrame(),
    s = pop(f, looks.card, 0.7),
    out = prog(f, looks.back - 10, looks.back + 6, rush),
    last = [...looks.picks].reverse().find((p) => f >= p.f),
    now = last?.look ?? 'ink'
  const start = onScreen(camera(f), [186, 400])
  const hand = along(f, [
    [S.looks + 12, ...start],
    [looks.picks[0].f - 5, ...tileAt('newsprint')],
    ...looks.picks.flatMap((p, i): [number, number, number][] => {
      const [x, y] = tileAt(p.look),
        n = looks.picks[i + 1]
      return n
        ? [
            [p.f + 10, x, y],
            [n.f - 5, ...tileAt(n.look)],
          ]
        : [
            [p.f + 16, x, y],
            [p.f + 50, 2080, 1000],
          ]
    }),
  ])
  const tap = Math.max(...looks.picks.map((p) => pressed(f, p.f)))
  return (
    <AbsoluteFill>
      {f >= looks.back - 6 && <Table />}
      <Page />
      <Narrator text="Give them a *look*." x={96} y={78} from={looks.caption} to={looks.page[4].f + 16} size={66} />
      {f < looks.back && (
        <Svg>
          {last ? (
            <Boom
              key={last.f}
              f={f}
              text={tiles.find((t) => t.look === now)!.name.toUpperCase() + '!'}
              x={92}
              y={974}
              size={196}
              at={last.f + 1}
              fill={shout[now]}
              depth={11}
            />
          ) : (
            <Boom f={f} text="INK!" x={92} y={974} size={196} at={S.looks + 14} depth={11} />
          )}
        </Svg>
      )}
      <div
        style={{
          position: 'absolute',
          left: PAL.x,
          top: PAL.y,
          transform: `translateX(${(1 - s) * 720 + out * 800}px) rotate(${(1 - s) * 6 + 0.8}deg)`,
          transformOrigin: '100% 50%',
        }}
      >
        <div style={{ ...card(30, 5), padding: 31, width: PAL.w * 2 + 24, boxSizing: 'content-box' }}>
          <div style={{ font: `700 36px/1 ${UI}`, height: 62, color: C.black }}>Look</div>
          <div style={{ display: 'grid', gridTemplateColumns: `${PAL.w}px ${PAL.w}px`, columnGap: 24, rowGap: 14 }}>
            {tiles.map(({ look, name }) => {
              const on = look === now,
                k = on && last ? knock(f, last.f, 0.3) : 0
              return (
                <div key={look} style={{ height: PAL.h + 40, transform: `scale(${1 - k * 0.07})` }}>
                  <div
                    style={{
                      width: PAL.w,
                      height: PAL.h,
                      borderRadius: 12,
                      overflow: 'hidden',
                      boxShadow: on ? `0 0 0 7px ${C.pencil}` : `0 0 0 3px ${C.black}`,
                    }}
                  >
                    <Img
                      src={staticFile(`film/tile-${look}.jpg`)}
                      style={{ width: PAL.w, height: PAL.h, display: 'block' }}
                    />
                  </div>
                  <div
                    style={{
                      font: `${on ? 700 : 500} 24px/1 ${UI}`,
                      textAlign: 'center',
                      marginTop: 13,
                      color: on ? C.black : '#66646e',
                    }}
                  >
                    {name}
                  </div>
                </div>
              )
            })}
          </div>
        </div>
      </div>
      {f > S.looks + 12 && <Cursor x={hand[0]} y={hand[1]} press={tap} />}
      {looks.picks.map((p) => (
        <Tick key={p.f} at={p.f} x={tileAt(p.look)[0]} y={tileAt(p.look)[1]} r={42} />
      ))}
    </AbsoluteFill>
  )
}

// MARK: Bars 18 to 25

const tone = { panel: C.black, caption: '#8A5C00', say: '#056699', effect: '#C22414' } as const
const flat = SCRIPT.map((l) => l.cue.length + 1 + l.words.replace(/\*/g, '').length),
  total = flat.reduce((a, b) => a + b, 0)
const Typed = ({ n }: { n: number }) => {
  let left = n
  return (
    <>
      {SCRIPT.map((l, i) => {
        const have = left
        left -= flat[i]
        if (have <= 0) return null
        const cue = l.cue.slice(0, have),
          rest = Math.max(0, have - l.cue.length - 1),
          caret = have < flat[i] || (i === SCRIPT.length - 1 && have <= flat[i])
        let k = rest // Counts letters through the stressed words too.
        const bits = l.words
          .split(/(\*[^*]+\*)/)
          .filter(Boolean)
          .map((b, j) => {
            const stress = b.startsWith('*'),
              body = stress ? b.slice(1, -1) : b,
              part = body.slice(0, Math.max(0, k))
            k -= body.length
            return stress ? (
              <b key={j}>
                <i>{part}</i>
              </b>
            ) : (
              <span key={j}>{part}</span>
            )
          })
        return (
          <div
            key={i}
            style={{
              marginTop: l.kind === 'panel' && i ? 17 : 5,
              paddingLeft: l.kind === 'panel' ? 0 : 0,
              color: l.kind === 'panel' ? '#6b6972' : C.black,
            }}
          >
            <span style={{ fontWeight: 700, color: tone[l.kind] }}>{cue}</span> {bits}
            {caret && (
              <span
                style={{
                  display: 'inline-block',
                  width: 4,
                  height: 34,
                  background: C.pencil,
                  verticalAlign: '-6px',
                  marginLeft: 2,
                }}
              />
            )}
          </div>
        )
      })}
    </>
  )
}

export const Writing = () => {
  const f = useCurrentFrame(),
    s = pop(f, script.card, 0.62),
    out = prog(f, script.click + 5, script.click + 22, rush),
    n = Math.round(total * prog(f, script.typing[0], script.typing[1], (x) => x))
  const button: P = [352, 918],
    c = camera(f)
  const hand =
    f < S.noise - 14
      ? along(f, [
          [script.typing[1] - 30, 760, 1240],
          [script.click - 8, ...button],
          [script.click + 12, ...button],
          [script.click + 40, 300, 1300],
        ])
      : [0, 0]
  return (
    <AbsoluteFill>
      {f < script.back - 14 ? (
        <Table />
      ) : (
        <>
          <Table />
          <MacWindow c={c} shot="lettered" edited />
        </>
      )}
      <Page c={c} bare={f >= script.back - 14} />
      <Narrator text="Write a *script*." x={705} y={82} from={script.caption} to={script.click - 6} size={66} />
      <Narrator
        text="It *letters* the page."
        x={96}
        y={928}
        from={script.caption2 + 22}
        to={script.lamp - 18}
        size={66}
      />
      {out < 1 && (
        <div
          style={{
            position: 'absolute',
            left: 66,
            top: 74,
            transform: `translateX(${(s - 1) * 760 - out * 900}px) rotate(${-0.9 - (1 - s) * 7 - out * 6}deg)`,
          }}
        >
          <div
            style={{
              ...card(30, 5),
              width: 560,
              height: 918,
              padding: '34px 36px',
              boxSizing: 'border-box',
              font: `400 31px/41px ${UI}`,
              position: 'relative',
            }}
          >
            <div style={{ font: `700 42px/1 ${UI}`, color: C.black }}>The Keeper</div>
            <div style={{ font: `700 25px/1 ${UI}`, color: '#6b6972', margin: '22px 0 4px', letterSpacing: '0.02em' }}>
              PAGE 1
            </div>
            <Typed n={n} />
            <div style={{ position: 'absolute', left: 38, right: 38, bottom: 34 }}>
              <Button f={f} at={script.click} wide tone={f > script.typing[1] ? C.yellow : undefined}>
                Letter Pages
              </Button>
            </div>
          </div>
        </div>
      )}
      {f > script.typing[1] - 30 && f < script.click + 40 && (
        <Cursor x={hand[0]} y={hand[1]} press={pressed(f, script.click)} />
      )}
      <Tick at={script.click} x={button[0]} y={button[1]} r={54} />
    </AbsoluteFill>
  )
}

/** The first two beats of bars 26 to 28: one sound effect is made louder by hand. */
export const Louder = () => {
  const f = useCurrentFrame(),
    c = camera(f),
    mid = onScreen(c, [quiet.x, quiet.y]),
    g = onScreen(c, grip(f)),
    held = f >= noise.grab
  const hand = held
    ? f < noise.let + 3
      ? g
      : along(f, [
          [noise.let + 3, ...onScreen(camera(noise.let + 3), grip(noise.let + 3))],
          [noise.hits[0] + 6, 2100, 1000],
        ])
    : along(f, [
        [S.noise - 6, 1500, 1240],
        [noise.click - 4, mid[0] + 20, mid[1] + 14],
        [noise.click + 5, mid[0] + 20, mid[1] + 14],
        [noise.grab - 3, ...g],
      ])
  return (
    <AbsoluteFill>
      <Table />
      <MacWindow c={c} shot="lettered" edited />
      <Page bare />
      <Narrator text="Make some *noise!*" x={96} y={78} from={noise.caption} size={84} />
      <Cursor x={hand[0]} y={hand[1]} press={Math.max(pressed(f, noise.click), held && f < noise.let ? 0.6 : 0)} />
      <Tick at={noise.click} x={mid[0] + 20} y={mid[1] + 14} r={50} />
    </AbsoluteFill>
  )
}
