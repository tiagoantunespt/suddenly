/** Checks that every instrument plays the note it is asked for. `node sound/tuning.ts` */
import * as band from './band.ts'
import { type Mono, pitch, SR } from './dsp.ts'

/** The strongest pitch near `f`, to a fraction of a cent, from the middle of the note. */
const heard = (b: Mono, f: number, from = 0.08, length = b.length / SR > 2 ? 2.2 : 0.5) => {
  const a = Math.round(from * SR),
    n = Math.min(b.length - a, Math.round(length * SR))
  const power = (g: number) => {
    let re = 0,
      im = 0
    for (let i = 0; i < n; i++) {
      const w = 0.5 - 0.5 * Math.cos((2 * Math.PI * i) / n),
        x = b[a + i] * w,
        q = (2 * Math.PI * g * i) / SR
      re += x * Math.cos(q)
      im += x * Math.sin(q)
    }
    return re * re + im * im
  }
  let best = f,
    top = -1
  for (let c = -60; c <= 60; c += 2) {
    const g = f * 2 ** (c / 1200),
      p = power(g)
    if (p > top) {
      top = p
      best = g
    }
  }
  for (let c = -4; c <= 4; c += 0.5) {
    const g = best * 2 ** (c / 1200),
      p = power(g)
    if (p > top) {
      top = p
      best = g
    }
  }
  return 1200 * Math.log2(best / f)
}
const all: [string, (f: number, s: number) => Mono, string[]][] = [
  ['guitar', (f, s) => band.guitar(f, s), ['E3', 'B3', 'G4', 'E5']],
  ['bass', (f, s) => band.bass(f, s), ['B1', 'E2', 'A2', 'B2']],
  ['brass', (f) => band.brass([f], 2.4), ['E3', 'B3', 'G4', 'E5']],
  ['wah', (f, s) => band.wah(f, s), ['B3', 'F#4', 'E5']],
  ['organ', (f, s) => band.organ(f, s), ['E4', 'C5']],
  ['vibes', (f, s) => band.vibes(f, s), ['G4', 'F#5']],
  ['toy', (f, s) => band.toy(f, s), ['B4', 'E5']],
  ['beep', (f, s) => band.beep(f, s), ['E5']],
]
let worst = 0
for (const [name, play, notes] of all)
  console.log(
    name.padEnd(7),
    notes
      .map((n) => {
        const c = heard(play(pitch(n), 0.8), pitch(n))
        worst = Math.max(worst, Math.abs(c))
        return `${n} ${c > 0 ? '+' : ''}${c.toFixed(1)}`
      })
      .join('   '),
    ' cents',
  )
console.log(worst < 9 ? 'In tune.' : 'OUT OF TUNE.')
