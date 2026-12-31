/** Writes public/sound/film.wav: the music and every noise of the film, on the same clock as its pictures. Run it with `npm run sound`. */
import { mkdirSync } from 'node:fs'
import {
  again,
  at,
  cut,
  drop,
  end,
  FPS,
  klang as K,
  looks,
  noise as N,
  open,
  read,
  S,
  script,
  SCRIPT,
  share,
  title,
  TOTAL,
} from '../src/timing.ts'
import * as band from './band.ts'
import {
  both,
  duck,
  even,
  filter,
  gain,
  limit,
  pitch,
  place,
  rnd,
  room,
  squeeze,
  stereo,
  sum,
  wav,
  type Mono,
  type Stereo,
} from './dsp.ts'

const LENGTH = TOTAL / FPS + 0.02,
  T = (frame: number) => frame / FPS,
  B = (bar: number, beat = 0) => T(at(bar, beat)),
  BEAT = B(0, 1),
  SIX = BEAT / 4
const bus = {
  drums: stereo(LENGTH),
  low: stereo(LENGTH),
  strings: stereo(LENGTH),
  horns: stereo(LENGTH),
  keys: stereo(LENGTH),
  fx: stereo(LENGTH),
  big: stereo(LENGTH),
  air: stereo(LENGTH),
}
const play = (to: Stereo, b: Mono, t: number, g = 1, pan = 0) => {
  const loose = to === bus.drums || to === bus.low || to === bus.strings || to === bus.keys
  place(to, b, loose ? t + (rnd() - 0.4) * 0.006 : t, loose ? g * (0.93 + rnd() * 0.14) : g, pan)
}
const p = pitch

// MARK: The band's parts

/** Sixteen steps a bar: x hard, o softer, . nothing. */
const steps = (row: string, bar: number, f: (t: number, hard: number, k: number) => void) =>
  [...row.replace(/ /g, '')].forEach((c, k) => {
    if (c !== '.') f(B(bar, k / 4), c === 'x' ? 1 : c === 'o' ? 0.6 : 0.32, k)
  })
type Beat = { kick?: string; snare?: string; hat?: string; open?: string; snap?: string; shake?: string }
const beats: Record<string, Beat> = {
  surf: {
    kick: 'x... ..o. x.x. ....',
    snare: '...- x.x. ...- x..-',
    hat: 'x.o. x.o. x.o. x.o.',
    shake: '..o. ..o. ..o. ..o.',
  },
  cool: { kick: 'x... .... x.o. ....', snap: '.... x... .... x...', hat: 'o.-. o.-. o.-. o.--' },
  walk: { kick: 'o... .... o... ....', snap: '.... x... .... x...', hat: 'o... o.-o o... o.-o' },
  think: { kick: 'x... .... .... ....', snap: '.... o... .... o...', hat: '-.-. -.-. -.-. -.-.' },
  push: { kick: 'x... x... x... x...', snare: 'o.o. o.o. o.o. x.x.', hat: '..x. ..x. ..x. ..x.' },
}
const drums = (name: keyof typeof beats, from: number, to: number, g = 1) => {
  for (let bar = from; bar < to; bar++) {
    const b = beats[name]
    steps(b.kick ?? '', bar, (t, h) => play(bus.drums, band.kick(h), t, 0.95 * g))
    steps(b.snare ?? '', bar, (t, h) => play(bus.drums, band.snare(h), t, 0.62 * g, 0.04))
    steps(b.hat ?? '', bar, (t, h) => play(bus.drums, band.hat(), t, 0.36 * h * g, 0.28))
    steps(b.shake ?? '', bar, (t, h) => play(bus.drums, band.shaker(), t, 0.24 * h * g, -0.35))
    steps(b.snap ?? '', bar, (t, h) => play(bus.drums, band.snap(), t, 0.62 * h * g, -0.12))
  }
}
const crash = (t: number, g = 1, pan = -0.2) => play(bus.drums, band.crash(), t, 0.42 * g, pan)
/** Notes on a grid of eighths: [place, note, length in eighths]. */
type Line = [number, string, number?][]
const E8 = BEAT / 2
const bassLine = (bar: number, line: Line, g = 1) =>
  line.forEach(([k, n, l = 1]) => play(bus.low, even(band.bass(p(n), l * E8 * 0.92), 0.3), B(bar) + k * E8, 0.62 * g))
const twang = (
  bar: number,
  line: Line,
  g = 1,
  o: { mute?: boolean; hard?: number; slide?: number } = {},
  pan = -0.22,
) =>
  line.forEach(([k, n, l = 1]) =>
    play(bus.strings, even(band.guitar(p(n), l * E8 * 0.95, o), 0.26), B(bar) + k * E8, 0.62 * g, pan),
  )
/** The organ on the off-beats: one chord for each half of the bar. */
const chop = (bar: number, one: string[], two = one, g = 1) =>
  [1, 3, 5, 7].forEach((k) =>
    (k < 4 ? one : two).forEach((n) => play(bus.keys, band.organ(p(n), E8 * 0.42), B(bar) + k * E8, 0.15 * g, 0.3)),
  )
const stab = (t: number, notes: string[], length = 0.16, g = 1, o: { bite?: number; fall?: number } = {}) =>
  play(bus.horns, even(band.brass(notes.map(p), length, o), 0.28), t, 0.8 * g, 0.12)
const roll = (from: number, to: number, a: number, b: number, step = SIX) => {
  for (let t = from; t < to - 0.001; t += step)
    play(bus.drums, band.snare(0.7), t, 0.5 * (a + ((b - a) * (t - from)) / (to - from)), 0.04)
}

const RIFF_A: Line = [
    [0, 'E3', 2],
    [2, 'E3'],
    [3, 'G3', 2],
    [5, 'A3'],
    [6, 'Bb3'],
    [7, 'A3'],
  ],
  RIFF_B: Line = [
    [0, 'G3', 2],
    [2, 'E3'],
    [3, 'D3'],
    [4, 'E3', 4],
  ]
// The bass walks with the guitar, an octave below.
const LOW_A: Line = [
    [0, 'E2', 2],
    [2, 'E2'],
    [3, 'G2', 2],
    [5, 'A2'],
    [6, 'Bb2'],
    [7, 'A2'],
  ],
  LOW_B: Line = [
    [0, 'G2', 2],
    [2, 'E2'],
    [3, 'D2'],
    [4, 'E2', 2],
    [6, 'D2', 2],
  ]
const up = (l: Line, o: number): Line =>
  l.map(([k, n, len]) => [k, n.replace(/\d$/, (d) => String(Number(d) + o)), len])
const SPY = ['E3', 'G3', 'B3', 'D#4', 'F#4']

// Bars 1 to 3: a night by the sea. Toy piano, far away.
play(bus.air, band.sea(5.4), 0, 0.5)
;(
  [
    [0, 1, 'E5'],
    [0, 2, 'B4'],
    [0, 3, 'G4'],
    [1, 1, 'F#5'],
    [1, 2, 'B4'],
    [1, 3, 'G4'],
  ] as const
).forEach(([b, k, n]) => play(bus.keys, band.toy(p(n), 1.4), B(b, k), 0.32, 0.25))
// SUDDENLY, and everybody holds their breath.
stab(T(open.word), ['E2', 'Bb2', 'E3', 'G3', 'C#4'], 0.5, 1.05, { bite: 3000 })
play(bus.low, band.kettle(p('E2'), 1.6), T(open.word), 0.8)
for (let t = T(open.word) + 0.42, k = 0; t < T(K.flash) - 0.02; t += SIX / 2, k++)
  play(bus.low, band.kettle(p('B1'), 0.5), t, 0.05 + 0.013 * k)
play(bus.air, band.riser(1.15), T(K.flash) - 1.15, 0.5)

// Bars 4 and 5: KLANG! The band falls through the door.
crash(T(K.flash), 1.5)
crash(T(K.flash), 1.1, 0.4)
drums('surf', 3, 5)
stab(B(3), SPY, 0.42, 1.2, { fall: 5 })
bassLine(3, LOW_A, 1.1)
bassLine(4, LOW_B, 1.1)
twang(3, RIFF_A, 1.15)
twang(4, RIFF_B, 1.15)
twang(3, up(RIFF_A, 1), 0.5, {}, 0.35)
twang(4, up(RIFF_B, 1), 0.5, {}, 0.35)
stab(B(4, 2), ['E4', 'G4', 'B4'], 0.1, 0.8)
stab(B(4, 3.5), ['D4', 'F#4', 'A4'], 0.1, 0.8)

// Bars 6 and 7: the name, a note for each letter.
const RUN = ['E4', 'G4', 'A4', 'Bb4', 'B4', 'D5', 'E5', 'G5']
title.letters.forEach((f, k) => {
  play(bus.strings, even(band.guitar(p(RUN[k]), 0.12), 0.3), T(f), 0.46, -0.3)
  play(bus.horns, band.brass([p(RUN[k])], 0.075, { bite: 5200 }), T(f), 0.42, 0.3)
  play(bus.drums, band.tom(110 + k * 16, 0.8), T(f), 0.4, -0.4 + k * 0.1)
})
crash(T(title.letters[7]), 1.3)
play(bus.drums, band.kick(), T(title.letters[7]), 1)
stab(T(title.letters[7]), ['E3', 'B3', 'E4', 'G4', 'B4', 'D5'], 0.34, 1.3, { fall: 4 })
stab(B(5, 3.5), ['E4', 'G4', 'B4', 'D5'], 0.1, 1)
play(bus.drums, band.snare(), B(5, 3), 0.6)
bassLine(
  5,
  [
    [0, 'E2', 4],
    [4, 'E2', 2],
    [6, 'G2'],
    [7, 'A2'],
  ],
  1.1,
)
drums('surf', 6, 7)
bassLine(6, LOW_A)
twang(6, RIFF_A, 1.05)
chop(6, ['G4', 'B4', 'E5'])

// Bars 8 to 10: cool, on tiptoe. The knife falls on two and four.
drums('cool', 7, 10)
bassLine(7, LOW_A)
bassLine(8, LOW_B)
bassLine(9, LOW_A)
twang(
  7,
  [
    [2, 'E3'],
    [3, 'E3'],
    [6, 'E3'],
    [7, 'D3'],
  ],
  0.8,
  { mute: true },
)
twang(
  8,
  [
    [1, 'E3'],
    [3, 'G3'],
    [5, 'E3'],
    [7, 'F#3'],
  ],
  0.8,
  { mute: true },
)
twang(
  9,
  [
    [3, 'G3', 2],
    [5, 'A3'],
    [6, 'Bb3'],
    [7, 'A3'],
  ],
  0.95,
  { mute: true },
)
;(
  [
    ['E3', 'G3', 'B3', 'D4'],
    ['G3', 'B3', 'D4', 'F4'],
    ['A3', 'C#4', 'E4', 'G4'],
  ] as const
).forEach((c, k) => stab(T(cut.slashes[k]), [...c], 0.12, 0.9))

// Bars 11 to 13: a picture on every beat, each a step higher.
drums('surf', 10, 12, 0.9)
drums('cool', 12, 13)
chop(10, ['G4', 'B4', 'E5'])
chop(11, ['G4', 'A4', 'C#5'], ['G4', 'B4', 'E5'])
chop(12, ['A4', 'C#5', 'E5'], ['A4', 'B4', 'D#5'])
bassLine(10, LOW_A)
bassLine(11, [
  [0, 'A2', 2],
  [2, 'A2'],
  [3, 'G2'],
  [4, 'E2', 2],
  [6, 'D2'],
  [7, 'E2'],
])
bassLine(12, [
  [0, 'A2', 2],
  [2, 'A2'],
  [3, 'C#3'],
  [4, 'B2', 2],
  [6, 'B2'],
  [7, 'D#2'],
])
;(['B4', 'D5', 'E5', 'G5'] as const).forEach((n, k) => {
  play(bus.strings, even(band.guitar(p(n), 0.3, { slide: -2 }), 0.3), T(drop.lands[k]), 0.5, -0.25)
  play(bus.keys, band.vibes(p(n), 0.8), T(drop.lands[k]), 0.35, 0.3)
})
stab(T(drop.lands[3]), ['A3', 'C#4', 'E4', 'G4'], 0.14, 0.9)
twang(
  11,
  [
    [4, 'E3'],
    [5, 'G3'],
    [6, 'A3'],
    [7, 'B3'],
  ],
  0.9,
)
twang(
  12,
  up(
    [
      [0, 'A2', 3],
      [3, 'C#3'],
      [4, 'D#3', 2],
      [6, 'F#3'],
      [7, 'A3'],
    ],
    1,
  ),
  0.75,
)

// Bars 14 to 17: a different player for every look.
drums('surf', 13, 16, 0.85)
bassLine(13, [
  [0, 'E2', 2],
  [2, 'E2'],
  [3, 'G2'],
  [4, 'C2', 2],
  [6, 'C2'],
  [7, 'E2'],
])
bassLine(14, [
  [0, 'A2', 2],
  [2, 'A2'],
  [3, 'C3'],
  [4, 'B2', 2],
  [6, 'A2'],
  [7, 'F#2'],
])
bassLine(15, [
  [0, 'E2', 2],
  [2, 'E2'],
  [3, 'F#2'],
  [4, 'E2', 2],
  [6, 'G2'],
  [7, 'A2'],
])
twang(
  13,
  [
    [0, 'E4'],
    [1, 'G4'],
    [2, 'A4'],
    [3, 'B4'],
  ],
  1.05,
)
;(['C5', 'B4', 'G4', 'E4'] as const).forEach((n, k) =>
  play(bus.keys, band.organ(p(n), E8 * 0.8), T(looks.picks[0].f) + k * E8, 0.36, 0.25),
)
;(['A4', 'C5', 'E5', 'A5'] as const).forEach((n, k) => {
  play(bus.keys, band.toy(p(n), 0.7), T(looks.picks[1].f) + k * E8, 0.52, 0.2)
  play(bus.drums, band.snap(), T(looks.picks[1].f) + k * E8, 0.34, 0.3)
})
play(bus.horns, even(band.wah(p('F#4'), 0.36), 0.24), T(looks.picks[2].f), 0.75, -0.1)
play(bus.horns, even(band.wah(p('A4'), 0.34, 2), 0.24), T(looks.picks[2].f) + 2 * E8, 0.75, -0.1)
;(['B4', 'C5', 'E5', 'F#5', 'B5', 'F#5', 'E5', 'C5'] as const).forEach((n, k) =>
  play(bus.strings, even(band.guitar(p(n), 0.1, { hard: 0.7 }), 0.3), T(looks.picks[3].f) + (k * E8) / 2, 0.34, 0.3),
)
twang(15, [[4, 'E4', 4]], 1.1, { slide: -5 })
twang(
  15,
  [
    [4, 'B3', 4],
    [4, 'G4', 4],
  ],
  0.7,
  { slide: -5 },
)
looks.page.forEach(({ f }, k) => {
  stab(
    T(f),
    [
      ['E3', 'G#3', 'B3', 'E4'],
      ['F3', 'A3', 'C4', 'F4'],
      ['F#3', 'A#3', 'C#4', 'F#4'],
      ['G3', 'B3', 'D4', 'G4'],
      ['G#3', 'C4', 'D#4', 'G#4'],
    ][k],
    0.09,
    0.85 + k * 0.08,
  )
  play(bus.drums, band.snare(), T(f), 0.4 + k * 0.05)
  play(bus.drums, band.kick(), T(f), 0.7)
  play(bus.low, even(band.bass(p(['E2', 'F2', 'F#2', 'G2', 'G#2'][k]), 0.14), 0.3), T(f), 0.6)
})
stab(B(16, 3), ['A3', 'C#4', 'E4', 'A4'], 0.1, 1.2)
play(bus.drums, band.kick(), B(16, 3), 0.9)
play(bus.low, even(band.bass(p('A2'), 0.15), 0.3), B(16, 3), 0.6)
;[0, 1, 2, 3].forEach((k) => play(bus.drums, band.tom(190 - k * 30), B(16, 3) + k * SIX, 0.5, 0.3 - k * 0.2))

// Bars 18 to 20: somebody is writing.
drums('think', 17, 20, 0.9)
bassLine(
  17,
  [
    [0, 'E2', 3],
    [3, 'G2'],
    [4, 'E2', 3],
    [7, 'D2'],
  ],
  0.9,
)
bassLine(
  18,
  [
    [0, 'C2', 3],
    [3, 'E2'],
    [4, 'C2', 3],
    [7, 'C2'],
  ],
  0.9,
)
bassLine(
  19,
  [
    [0, 'B1', 3],
    [3, 'D#2'],
    [4, 'F#2', 2],
    [6, 'A2'],
    [7, 'B2'],
  ],
  0.95,
)
;(
  [
    [17, ['G4', 'B4', 'D5']],
    [18, ['G4', 'Bb4', 'E5']],
    [19, ['F#4', 'A4', 'D#5']],
  ] as const
).forEach(([b, c]) => c.forEach((n, k) => play(bus.keys, band.vibes(p(n), 1.3), B(b) + k * 0.018, 0.24, 0.25)))

// Bars 21 to 25: the page speaks, the band plays under it.
drums('surf', 20, 24, 0.72)
bassLine(20, LOW_A, 0.95)
bassLine(21, LOW_B, 0.95)
bassLine(
  22,
  [
    [0, 'A2', 2],
    [2, 'A2'],
    [3, 'C3'],
    [4, 'A2', 2],
    [6, 'G2'],
    [7, 'F#2'],
  ],
  0.95,
)
bassLine(
  23,
  [
    [0, 'B1', 2],
    [2, 'B1'],
    [3, 'D#2'],
    [4, 'F#2', 2],
    [6, 'A2'],
    [7, 'B2'],
  ],
  0.95,
)
twang(
  20,
  [
    [0, 'B3', 2],
    [2, 'E4', 2],
    [4, 'G4', 3],
    [7, 'F#4'],
  ],
  0.8,
)
twang(
  21,
  [
    [0, 'E4', 4],
    [4, 'D4', 1],
  ],
  0.8,
)
twang(
  22,
  [
    [0, 'C4', 2],
    [2, 'E4', 2],
  ],
  0.8,
)
twang(
  23,
  [
    [2, 'F#4'],
    [3, 'D#4'],
    [4, 'B3', 2],
    [6, 'D#4'],
    [7, 'F#4'],
  ],
  0.7,
)
chop(20, ['G4', 'B4', 'E5'], ['E4', 'B4', 'E5'], 0.7)
chop(21, ['G4', 'B4', 'D5'], undefined, 0.7)
chop(22, ['A4', 'C5', 'E5'], undefined, 0.7)
chop(23, ['A4', 'B4', 'D#5'], undefined, 0.7)
drums('cool', 24, 25)
bassLine(24, [
  [0, 'E2', 3],
  [3, 'G2'],
  [4, 'A2'],
  [5, 'Bb2'],
  [6, 'B2', 2],
])
twang(
  24,
  [
    [3, 'G3'],
    [4, 'A3'],
    [5, 'Bb3'],
    [6, 'B3', 2],
  ],
  0.8,
)

// Bar 26: held back.
;[0, 1, 2, 3, 4, 5, 6, 7].forEach((k) => {
  play(bus.low, even(band.bass(p('E2'), E8 * 0.6), 0.3), B(25) + k * E8, 0.42 + k * 0.02)
  play(bus.drums, band.hat(), B(25) + k * E8, 0.2 + k * 0.02, 0.28)
})
roll(B(25, 3), B(26), 0.3, 1.1)
stab(B(25, 3), ['E3', 'G#3', 'D4', 'G4'], 0.1, 0.8)

// Bars 27 and 28: one noise a beat. The band is one of them, except when somebody sleeps.
;(
  [
    ['E3', 'G3', 'B3', 'E4'],
    ['G2', 'D3', 'G3', 'B3'],
    ['A3', 'C#4', 'E4', 'A4'],
    ['Bb3', 'D4', 'F4', 'Bb4'],
    ['B3', 'D#4', 'F#4', 'B4'],
    ['D4', 'F#4', 'A4', 'D5'],
    null,
    ['E2', 'B2', 'E3', 'G3', 'D4'],
  ] as (string[] | null)[]
).forEach((c, k) => {
  const t = T(N.hits[k])
  if (!c) return
  stab(t, c, k === 7 ? 0.5 : 0.17, k === 7 ? 1.2 : 0.95, { fall: k === 7 ? 6 : 0 })
  play(bus.drums, band.kick(), t, 1)
  play(bus.drums, band.snare(), t, 0.55)
  crash(t, k === 0 || k === 7 ? 1.2 : 0.45, k % 2 ? 0.4 : -0.4)
  play(bus.low, even(band.bass(p(['E2', 'G2', 'A2', 'Bb2', 'B2', 'D2', 'E2', 'E1'][k]), 0.26), 0.3), t, 0.75)
})
play(bus.keys, band.toy(p('E5'), 0.7), T(N.hits[6]), 0.2, -0.3)
play(bus.keys, band.toy(p('B4'), 0.7), T(N.hits[6]) + E8, 0.16, 0.3)

// Bars 29 and 30: a good chair, a good comic.
drums('walk', 28, 30)
bassLine(28, [
  [0, 'E2', 2],
  [2, 'G2', 2],
  [4, 'A2', 2],
  [6, 'Bb2', 2],
])
bassLine(29, [
  [0, 'B2', 2],
  [2, 'A2', 2],
  [4, 'F#2', 2],
  [6, 'D#2', 1],
  [7, 'B1', 1],
])
;(
  [
    [28, 0, ['G4', 'B4', 'D5', 'F#5']],
    [28, 2, ['G4', 'C#5', 'E5']],
    [29, 0, ['G4', 'B4', 'D5', 'F#5']],
    [29, 2, ['F#4', 'A4', 'D#5']],
  ] as const
).forEach(([b, k, c]) =>
  c.forEach((n, i) => play(bus.keys, band.vibes(p(n), 1.2), B(b, k) + i * 0.02, 0.3, -0.2 + i * 0.12)),
)
twang(
  29,
  [
    [5, 'E4'],
    [6, 'D#4'],
    [7, 'B3'],
  ],
  0.5,
  { hard: 0.7 },
)

// Bars 31 and 32: faster and faster.
drums('push', 30, 31, 0.9)
drums('push', 31, 32)
bassLine(30, [
  [0, 'C2'],
  [1, 'C2'],
  [2, 'C3'],
  [3, 'C2'],
  [4, 'D2'],
  [5, 'D2'],
  [6, 'D3'],
  [7, 'D2'],
])
bassLine(31, [
  [0, 'E2'],
  [1, 'E2'],
  [2, 'E3'],
  [3, 'E2'],
  [4, 'B1'],
  [5, 'B1'],
  [6, 'B2'],
  [7, 'D#2'],
])
chop(30, ['G4', 'C5', 'E5'], ['F#4', 'A4', 'D5'])
chop(31, ['G4', 'B4', 'E5'], ['A4', 'B4', 'D#5'])
;(
  [
    ['D4', 'F#4', 'A4'],
    ['F#4', 'A4', 'D5'],
    ['G4', 'B4', 'E5'],
    ['B4', 'E5', 'G5'],
  ] as const
).forEach((c, k) => stab(T(share.chips[k]), [...c], 0.15, 1))
stab(B(31, 2), ['B3', 'D#4', 'F#4', 'A4'], 0.72, 0.9, { bite: 5200 })
roll(B(31, 2), B(32), 0.25, 1.2)
play(bus.air, band.riser(0.8), B(31, 2), 0.42)

// Bars 33 to 35: the name again, and what matters about it.
end.letters.forEach((f, k) => {
  play(bus.strings, even(band.guitar(p(RUN[k]), 0.09), 0.3), T(f), 0.44, -0.3)
  play(bus.horns, band.brass([p(RUN[k])], 0.05, { bite: 5200 }), T(f), 0.36, 0.3)
})
crash(B(32, 1), 1.5)
stab(B(32, 1), ['E3', 'B3', 'E4', 'G4', 'B4', 'D5'], 0.36, 1.3, { fall: 4 })
play(bus.drums, band.kick(), B(32), 0.9)
steps('.... x.x. x.x. x...', 32, (t) => play(bus.drums, band.snare(), t, 0.5, 0.04))
steps('.... x... ..x. ....', 32, (t) => play(bus.drums, band.kick(), t, 0.9))
steps('.... x.o. x.o. x.o.', 32, (t, h) => play(bus.drums, band.hat(), t, 0.36 * h, 0.28))
bassLine(
  32,
  [
    [0, 'E2'],
    [2, 'E2', 2],
    [4, 'G2'],
    [5, 'A2'],
    [6, 'Bb2'],
    [7, 'A2'],
  ],
  1.1,
)
twang(
  32,
  [
    [3, 'E3'],
    [4, 'G3'],
    [5, 'A3'],
    [6, 'Bb3'],
    [7, 'A3'],
  ],
  1.15,
)
twang(
  32,
  up(
    [
      [3, 'E3'],
      [4, 'G3'],
      [5, 'A3'],
      [6, 'Bb3'],
      [7, 'A3'],
    ],
    1,
  ),
  0.5,
  {},
  0.35,
)
;(
  [
    ['G3', 'B3', 'D4', 'G4'],
    ['A3', 'C#4', 'E4', 'A4'],
    ['B3', 'D#4', 'F#4', 'A4', 'B4'],
  ] as const
).forEach((c, k) => {
  stab(T(end.chips[k]), [...c], 0.2, 1.15)
  play(bus.drums, band.kick(), T(end.chips[k]), 1)
  play(bus.drums, band.tom(150 + k * 30), T(end.chips[k]), 0.6)
  play(bus.drums, band.snare(), T(end.chips[k]) + E8, 0.45)
  play(bus.low, even(band.bass(p(['G2', 'A2', 'B2'][k]), 0.34), 0.3), T(end.chips[k]), 0.7)
})
;[0, 1, 2, 3].forEach((k) => play(bus.drums, band.snare(0.7 + k * 0.1), B(33, 3) + k * SIX, 0.5))
twang(
  33,
  [
    [6, 'B3'],
    [7, 'D#4'],
  ],
  1,
)
crash(B(34), 1.6)
crash(B(34), 1.2, 0.4)
play(bus.drums, band.kick(), B(34), 1.1)
play(bus.low, even(band.bass(p('E2'), 1.4), 0.3), B(34), 0.8)
play(bus.low, band.kettle(p('E2'), 1.6), B(34), 0.6)
stab(B(34), ['E3', 'B3', 'E4', 'G4', 'B4'], 0.3, 1.35, { fall: 0 })
// The chord every spy film ends on, strummed once.
;['E3', 'B3', 'D#4', 'F#4', 'G4', 'B4'].forEach((n, k) =>
  play(bus.strings, even(band.guitar(p(n), 1.5, { hard: 0.9 }), 0.3), B(34, 1) + k * 0.026, 0.36, -0.3 + k * 0.12),
)

// Bars 36 and 37: the same tune, on a toy.
;(
  [
    [0, 'E5'],
    [2, 'E5'],
    [3, 'G5'],
    [5, 'A5'],
  ] as const
).forEach(([k, n]) => play(bus.keys, band.toy(p(n), 1), B(35) + k * E8, 0.4, 0.2))
;(
  [
    [1, 'Bb5'],
    [2, 'A5'],
    [3, 'G5'],
    [4, 'E5'],
    [5, 'D5'],
    [6, 'E5'],
  ] as const
).forEach(([k, n]) => play(bus.keys, band.toy(p(n), 1), B(36) + k * E8, 0.36, 0.2))

// MARK: Noises, each on the frame where it is seen

const heard: [number, string][] = []
const fx = (b: Mono, frame: number, g = 1, pan = 0) => (
    heard.push([frame, 'fx ' + g.toFixed(2)]), play(bus.fx, even(b, 0.24), T(frame), g, pan)
  ),
  big = (b: Mono, frame: number, g = 1, pan = 0) => (
    heard.push([frame, 'BIG ' + g.toFixed(2)]), play(bus.big, even(b, 0.4), T(frame), g, pan)
  )
const word = (frame: number, text: string, every = 3, first = 3, g = 0.5, pan = -0.35) => {
  fx(band.slap(0.8), frame, g, pan)
  text.split(' ').forEach((_, k) => fx(band.block(620 + (k % 3) * 90), frame + first + k * every, g * 0.3, pan))
}
const flick = (frame: number, g = 0.4, a = 600, b = 2400, len = 0.3, pan = 0) =>
  fx(band.whoosh(len, a, b, 0.55), frame - Math.round(len * FPS * 0.55), g, pan)
const tap = (frame: number, g = 0.5, pan = 0) => {
  fx(band.click(), frame, g, pan)
  fx(band.click(true), frame + 5, g * 0.6, pan)
}
/** The cat talks like a trumpet with a hat over it. */
const meow = (frame: number, note: string, length: number, down = 0, g = 0.8) =>
  fx(band.wah(p(note), length, down), frame, g, 0.3)
const pops = (frame: number, a = 260, b = 720, g = 0.5, pan = 0) => fx(band.bloop(a, b), frame, g, pan)

word(open.caption, 'It was an ordinary night.', 11, 10, 0.5)
fx(band.toy(p('B6'), 0.2), 47, 0.12, -0.4)
fx(band.toy(p('B6'), 0.2), 52, 0.09, -0.4) // the cat blinks
big(band.slap(1), open.word, 0.95)
big(band.thud(70, 0.7, 0.2), open.word, 0.6)
fx(band.buzz(0.05), 260, 0.4, 0.45)
fx(band.buzz(0.09), 275, 0.55, 0.45)
fx(band.key(), 260, 0.5, 0.45)
fx(band.key(), 275, 0.5, 0.45)
big(band.klang(), K.flash, 1.15, 0.12)
big(band.thud(64, 1.1, 0.5), K.flash, 0.9)
K.letters.forEach((f, k) => fx(band.thud(150 + k * 14, 0.16, 0.6), f, 0.34, -0.3 + k * 0.12))
fx(band.whoosh(0.5, 500, 5200, 0.6, 0.8), K.flash + 6, 0.55, 0.2)
fx(band.splat(), K.flash + 24, 0.5, -0.2)
flick(K.cat, 0.5, 400, 1800, 0.36)
pops(K.balloon, 220, 760, 1.1, 0.3)
fx(band.slap(0.6), K.balloon, 0.35, 0.3)
flick(S.title - 2, 0.6, 500, 4200, 0.3)
word(title.line, 'The comic maker for your Mac.', 3, 3, 0.55, 0)
pops(title.cast, 180, 520, 1, 0.5)
pops(title.cast + 8, 210, 640, 1, -0.5)
fx(band.slidewhistle(1500, 320, 0.36), title.fold, 0.12)
fx(band.whoosh(0.42, 3800, 400, 0.7), title.fold - 2, 0.5)
pops(S.cut - 2, 520, 180, 0.7)
tap(cut.click, 0.75)
fx(band.whoosh(0.36, 400, 2600, 0.5), cut.window - 2, 0.55)
pops(cut.window, 200, 900, 0.4)
flick(cut.dive + 8, 0.5, 300, 1500, 0.6)
pops(752, 300, 620, 0.35)
tap(cut.dive + 24, 0.6)
word(cut.caption + 12, 'Cut a page into panels.')
cut.slashes.forEach((f, k) => {
  fx(band.slash(), f - 5, 0.95, [0.1, 0.1, -0.35][k])
  big(band.thud(120, 0.25, 0.3), f, 0.45)
})
flick(S.drop - 14, 0.35, 700, 2600, 0.4, 0.5)
word(drop.caption, 'Drop in your pictures.')
;[0, 1, 2, 3].forEach((k) => fx(band.slap(0.5), S.drop - 12 + k * 4, 0.2, 0.5 - k * 0.1)) // the prints, fanned out
drop.lands.forEach((f, k) => {
  const pan = [-0.45, 0.4, -0.5, 0.25][k]
  big(band.slap(1), f, 0.75, pan)
  fx(band.splat(), f + drop.inks, 0.62, pan)
  fx(band.whoosh(0.28, 900, 4200, 0.4), f + drop.inks - 2, 0.3, pan)
})
tap(drop.dive - 6, 0.6, -0.4)
fx(band.whoosh(0.95, 260, 1900, 0.62), drop.dive - 6, 0.6)
flick(looks.card + 8, 0.4, 500, 1500, 0.35, 0.6)
word(looks.caption, 'Give them a look.')
looks.picks.forEach(({ f }) => {
  tap(f, 0.55, 0.5)
  fx(band.whoosh(0.26, 700, 4800, 0.45), f - 3, 0.6, 0.1)
  fx(band.slap(0.9), f + 1, 0.5, -0.4)
})
fx(band.whoosh(0.6, 1900, 300, 0.4), looks.back - 6, 0.5)
looks.page.forEach(({ f }, k) => fx(band.whoosh(0.18, 900 + k * 300, 4800, 0.4), f - 2, 0.45))
flick(S.script, 0.5, 500, 1600, 0.4, -0.4)
word(script.caption, 'Write a script.', 3, 3, 0.45, 0.1)
// Typing keeps time: a key on every sixteenth, a harder one where a line begins.
{
  const [a, b] = script.typing,
    length = SCRIPT.map((l) => l.cue.length + 1 + l.words.replace(/\*/g, '').length),
    all = length.reduce((x, y) => x + y, 0)
  let done = 0
  const starts = length.map((l) => {
    const f = a + ((b - a) * done) / all
    done += l
    return f
  })
  for (let f = a, k = 0; f < b; f += 3, k++)
    if (k % 2 === 0 || rnd() < 0.5) fx(band.key(), f, (k % 4 ? 0.42 : 0.62) * (0.8 + rnd() * 0.3), -0.45 + rnd() * 0.2)
  starts.slice(1).forEach((f) => fx(band.slap(0.4), Math.round(f / 6) * 6, 0.22, -0.4))
}
fx(band.bell(p('E7'), 1.2), script.typing[1], 0.34, -0.3)
tap(script.click, 0.8, -0.4)
fx(band.whoosh(0.5, 400, 2200, 0.6), script.click + 2, 0.55)
word(script.caption2 + 22, 'It letters the page.')
pops(script.ordinary, 240, 520, 0.6, -0.4)
script.puffs.forEach((f, k) => pops(f, 420 + k * 130, 700 + k * 200, 0.42, -0.2))
pops(script.thought, 170, 560, 0.65)
flick(script.lamp - 4, 0.45, 350, 1300, 0.45, 0.3)
big(band.klang(), script.klang, 0.5, 0.35)
fx(band.thud(110, 0.4, 0.4), script.klang, 0.4)
flick(script.cat - 4, 0.45, 1300, 350, 0.45, -0.3)
pops(script.huh, 300, 1500, 0.65, -0.1)
fx(band.slidewhistle(520, 1250, 0.2), script.huh + 1, 0.2, -0.1)
flick(script.door - 3, 0.45, 350, 1300, 0.45, 0.3)
;(
  [
    [0, 'E5', 0.07],
    [6, 'B5', 0.06],
    [11, 'G5', 0.07],
    [18, 'A5', 0.05],
    [23, 'E5', 0.06],
    [28, 'D6', 0.09],
    [37, 'B5', 0.13],
  ] as const
).forEach(([d, n, l]) => fx(band.beep(p(n), l), script.robot + d, 0.4, -0.1))
pops(script.robot, 200, 600, 0.5, -0.2)
flick(script.fish - 8, 0.3, 400, 1100, 0.4, 0.3)
pops(script.fish, 260, 640, 0.6, 0.3)
meow(script.fish + 6, 'B4', 0.15)
meow(script.fish + 17, 'E5', 0.26)
fx(band.whoosh(0.7, 1800, 260, 0.45), script.back - 12, 0.5)
fx(band.whoosh(0.5, 300, 1800, 0.6), S.noise - 6, 0.5)
tap(N.click, 0.7, 0.2)
word(N.caption, 'Make some noise!')
fx(band.click(), N.grab, 0.6, 0.4)
fx(band.slidewhistle(300, 980, T(N.let - N.grab)), N.grab + 2, 0.26, 0.2)
big(band.klang(), N.let, 0.42, 0.2)
fx(band.click(true), N.let + 2, 0.5, 0.4)
{
  const [kapow, boom, whoosh, splash, zzzap, ring, zzz, thoom] = N.hits
  big(band.thud(130, 0.42, 1), kapow, 1)
  big(band.slap(1), kapow, 0.9)
  big(band.thud(62, 1.2, 1), boom, 1.25)
  big(band.whoosh(0.44, 350, 5200, 0.5, 0.9), whoosh - 6, 1.2, -0.1)
  big(band.splash(), splash, 0.95)
  big(band.zap(), zzzap, 0.6, 0.1)
  big(band.ring(), ring, 0.6, -0.1)
  big(band.snore(0.5), zzz + 1, 0.8)
  big(band.thud(48, 1.5, 0.9), thoom, 1.45)
  big(band.thud(90, 0.5, 1), thoom, 0.6)
}
word(read.caption, 'Read it.')
read.stops.slice(1).forEach((f) => {
  fx(band.key(), f - 14, 0.9, 0.5)
  flick(f, 0.34, 500, 1700, 0.42)
})
fx(band.whoosh(0.7, 1900, 300, 0.4), S.share - 8, 0.55)
word(share.caption, 'Print it. Share it.', 7, 3, 0.55, 0)
share.chips.forEach((f, k) => {
  const pan = [-0.5, 0.5, -0.45, 0.45][k]
  big(band.slap(1), f, 0.8, pan)
  fx(band.thud(140, 0.2, 0.5), f + 1, 0.4, pan)
  flick(f - 1, 0.35, 700, 2600, 0.2, pan)
})
fx(band.whoosh(0.4, 500, 4800, 0.6), S.end - 14, 0.65)
pops(end.letters[7] + 6, 180, 520, 1, 0.5)
pops(end.letters[7] + 14, 210, 640, 1, -0.5)
end.chips.forEach((f, k) => big(band.slap(1), f, 0.75, [-0.35, 0.1, 0][k]))
fx(band.whoosh(0.5, 2400, 500, 0.5), S.again - 16, 0.55)
// He reads aloud. She has one thing to say about it.
;(
  [
    [8, 'E5', 0.07],
    [14, 'G5', 0.05],
    [19, 'B5', 0.07],
    [27, 'A5', 0.05],
    [32, 'E5', 0.05],
    [37, 'D5', 0.08],
  ] as const
).forEach(([d, n, l]) => fx(band.beep(p(n), l), S.again + d, 0.42, -0.35))
pops(again.balloon, 220, 560, 0.8, 0.35)
meow(again.balloon + 4, 'E4', 0.15)
meow(again.balloon + 15, 'D4', 0.13)
meow(again.balloon + 26, 'G4', 0.44, 5)
fx(band.slidewhistle(1400, 260, T(again.closed - 8 - again.iris)), again.iris, 0.17)
fx(band.block(300), again.closed, 0.8)
fx(band.thud(80, 0.3, 0.2), again.closed, 0.5)
big(band.slap(0.8), again.icon, 0.5)
pops(again.icon, 220, 900, 0.9)
play(bus.keys, band.bell(p('E6'), 1.6), T(again.icon), 0.34)
;['E4', 'B4', 'E5'].forEach((n, k) =>
  play(bus.keys, band.toy(p(n), 1.2), T(again.icon) + k * 0.012, 0.3, -0.2 + k * 0.2),
)
play(bus.low, even(band.bass(p('E2'), 0.7), 0.3), T(again.icon), 0.5)

// MARK: The mix

const master = stereo(LENGTH),
  send = (s: Stereo, g: number) => sum(stereo(LENGTH), s, g)
const report = (name: string, s: Stereo) => {
  let peak = 0,
    sq = 0,
    n = 0
  for (let i = 0; i < s.L.length; i++) {
    const v = Math.max(Math.abs(s.L[i]), Math.abs(s.R[i]))
    peak = Math.max(peak, v)
    if (v > 0.001) {
      sq += (s.L[i] ** 2 + s.R[i] ** 2) / 2
      n++
    }
  }
  console.log(
    name.padEnd(8),
    'peak',
    (20 * Math.log10(peak + 1e-9)).toFixed(1).padStart(6),
    'dB   rms while playing',
    (10 * Math.log10(sq / Math.max(1, n) + 1e-12)).toFixed(1).padStart(6),
    'dB',
  )
}

// Spring reverb and tremolo belong to the guitar.
{
  const s = bus.strings
  for (let i = 0; i < s.L.length; i++) {
    const w = 1 - 0.16 * (0.5 + 0.5 * Math.sin((2 * Math.PI * 7.5 * i) / 48000))
    s.L[i] *= w
    s.R[i] *= w
  }
  const wet = room(s, 0.8, 0.18, 1.5, 0.03)
  both(wet, (b) => {
    filter(b, 'band', 1700, 0.5)
  })
  sum(s, wet, 0.5)
}
both(bus.low, (b) => filter(b, 'high', 34))
both(bus.keys, (b) => filter(b, 'high', 180))
both(bus.horns, (b) => filter(b, 'high', 150))
squeeze(bus.drums, 0.42, 3, 0.004, 0.09)
const hall = room(
    sum(sum(sum(send(bus.horns, 0.5), bus.keys, 0.7), bus.big, 0.42), bus.fx, 0.3),
    0.84,
    0.32,
    1.5,
    0.018,
  ),
  booth = room(sum(send(bus.drums, 0.4), bus.strings, 0.12), 0.7, 0.4, 1.4, 0.006)
const music = stereo(LENGTH)
sum(music, bus.drums, 0.72)
sum(music, bus.low, 0.78)
sum(music, bus.strings, 1)
sum(music, bus.horns, 0.78)
sum(music, bus.keys, 1.05)
sum(music, booth, 0.6)
// How loud the band is, in decibels, from bar to bar.
const plan: [number, number][] = [
  [0, 0],
  [2, 0],
  [3, 1],
  [4.9, 0],
  [5, 1],
  [6.9, 0],
  [7, -4],
  [9.9, -4],
  [10, -2.5],
  [12.5, -2.5],
  [13, -1.5],
  [15.9, -1],
  [16, 0],
  [17, -6],
  [20, -5.5],
  [20.3, -4],
  [24, -4],
  [24.6, -3],
  [25, -6],
  [25.9, -1],
  [26, 0.5],
  [28, 0],
  [28.02, -5],
  [30, -4.5],
  [30.05, -3],
  [32, 0.5],
  [35, 0],
  [35.1, 0],
  [40, 0],
]
{
  let k = 0
  for (let i = 0; i < music.L.length; i++) {
    const bar = i / 48000 / B(1)
    while (bar > plan[k + 1][0]) k++
    const [a, x] = plan[k],
      [b, y] = plan[k + 1],
      g = 10 ** ((x + ((y - x) * (bar - a)) / (b - a)) / 20)
    music.L[i] *= g
    music.R[i] *= g
  }
}
const room4 = heard
  .filter(([f, n]) => Number(n.split(' ')[1]) >= 0.44 && f > S.title)
  .map(([f]) => ({ at: T(f), amount: 0.3, hold: 0.07, back: 0.07 }))
duck(music, [
  ...room4,
  { at: T(K.flash), amount: 0.45, hold: 0.22, back: 0.35 },
  ...N.hits.filter((_, k) => k !== 6).map((f) => ({ at: T(f), amount: 0.32, hold: 0.12, back: 0.1 })),
  { at: T(script.klang), amount: 0.3, hold: 0.1, back: 0.2 },
])
sum(master, music)
sum(master, bus.fx, 1.2)
sum(master, bus.big, 1.12)
sum(master, bus.air, 0.8)
sum(master, hall, 0.75)
for (const [n, s] of Object.entries(bus)) report(n, s)
if (process.env.TONE) {
  const part = (name: string, a: number, b: number) => {
    const x = new Float32Array(Math.round((b - a) * 48000))
    for (let i = 0; i < x.length; i++)
      x[i] = (master.L[i + Math.round(a * 48000)] + master.R[i + Math.round(a * 48000)]) / 2
    console.log(
      name.padEnd(9) +
        [45, 90, 180, 355, 710, 1400, 2800, 5600, 11300]
          .map((f) => {
            const y = filter(filter(Float32Array.from(x), 'band', f, 1.41), 'band', f, 1.41)
            let q = 0
            for (const v of y) q += v * v
            return (10 * Math.log10(q / y.length + 1e-9)).toFixed(0).padStart(6)
          })
          .join(''),
    )
  }
  console.log(
    'octave   ' + [45, 90, 180, 355, 710, '1.4k', '2.8k', '5.6k', '11k'].map((f) => String(f).padStart(6)).join(''),
  )
  part('night', 0, T(open.word))
  part('klang', B(3), B(5))
  part('title', B(5), B(7))
  part('cut', B(7), B(10))
  part('looks', B(13), B(17))
  part('script', B(17), B(20))
  part('letters', B(20), B(24))
  part('noise', B(26), B(28))
  part('read', B(28), B(30))
  part('end', B(32), B(35))
}
if (process.env.HEARD) {
  const ear = (x: Stereo) => {
      const m = new Float32Array(x.L.length)
      for (let i = 0; i < m.length; i++) m[i] = (x.L[i] + x.R[i]) / 2
      return filter(filter(m, 'high', 500), 'low', 7000)
    },
    m = ear(music),
    q = ear(sum(send(bus.fx, 1.2), bus.big, 1.12))
  const level = (b: Mono, t: number, s = 0.09) => {
    let v = 0
    const a = Math.round(t * 48000),
      n = Math.round(s * 48000)
    for (let i = a; i < a + n && i < b.length; i++) v += b[i] * b[i]
    return 10 * Math.log10(v / n + 1e-9)
  }
  for (const [f, name] of heard) {
    const d = level(q, T(f)) - level(m, T(f))
    if (d < Number(process.env.HEARD))
      console.log(String(f).padStart(5), name.padEnd(12), d.toFixed(1), 'dB against the band')
  }
}
both(master, (b) => filter(b, 'high', 28))
squeeze(master, 0.62, 1.7, 0.015, 0.2)
const level = Number(process.env.LEVEL ?? 0.62)
both(master, (b) => {
  gain(b, level)
  for (let i = 0; i < b.length; i++) b[i] = b[i] / (1 + Math.max(0, Math.abs(b[i]) - 0.7) * 0.35)
})
limit(master, 0.8)
report('film', master)
if (process.env.BARS) {
  // How loud every bar is, for each part of the mix.
  const loud = (s: Stereo, a: number, b: number) => {
    let q = 0
    const i = Math.round(a * 48000),
      j = Math.min(s.L.length, Math.round(b * 48000))
    for (let k = i; k < j; k++) q += (s.L[k] ** 2 + s.R[k] ** 2) / 2
    return 10 * Math.log10(q / Math.max(1, j - i) + 1e-9)
  }
  const parts = {
    drums: bus.drums,
    low: bus.low,
    strings: bus.strings,
    horns: bus.horns,
    keys: bus.keys,
    fx: bus.fx,
    big: bus.big,
    MUSIC: music,
    FILM: master,
  }
  console.log(
    'bar   ' +
      Object.keys(parts)
        .map((k) => k.padStart(8))
        .join(''),
  )
  for (let bar = 0; bar < 37.5; bar++)
    console.log(
      String(bar + 1).padEnd(6) +
        Object.values(parts)
          .map((s) => {
            const v = loud(s, B(bar), Math.min(LENGTH, B(bar + 1)))
            return (v < -70 ? '.' : v.toFixed(0)).padStart(8)
          })
          .join(''),
    )
}
both(master, (b) => {
  const n = 1200
  for (let i = 0; i < n; i++) b[b.length - 1 - i] *= i / n
})
mkdirSync(new URL('../public/sound/', import.meta.url), { recursive: true })
wav(master, new URL('../public/sound/film.wav', import.meta.url).pathname)
