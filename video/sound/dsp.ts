/** The workshop: noise, filters, envelopes, a room, and a way to write it all down as a WAV file. No samples are used anywhere. */
import { writeFileSync } from 'node:fs'

export const SR = 48000
export type Mono = Float32Array
export type Stereo = { L: Mono; R: Mono }
export const seconds = (s: number) => Math.max(1, Math.round(s * SR))
export const silence = (s: number): Mono => new Float32Array(seconds(s))
export const stereo = (s: number): Stereo => ({ L: silence(s), R: silence(s) })

let seed = 20261229
/** Always the same luck. */
export const rnd = () => {
  seed = (seed * 1664525 + 1013904223) >>> 0
  return seed / 4294967296
}
export const noise = () => rnd() * 2 - 1
export const hz = (note: number) => 440 * 2 ** ((note - 69) / 12)
const names: Record<string, number> = {
  C: 0,
  'C#': 1,
  Db: 1,
  D: 2,
  'D#': 3,
  Eb: 3,
  E: 4,
  F: 5,
  'F#': 6,
  Gb: 6,
  G: 7,
  'G#': 8,
  Ab: 8,
  A: 9,
  'A#': 10,
  Bb: 10,
  B: 11,
}
/** "E3" to a frequency. */
export const pitch = (name: string) => {
  const m = name.match(/^([A-G][#b]?)(-?\d)$/)
  if (!m) throw new Error(`no such note: ${name}`)
  return hz(names[m[1]] + (Number(m[2]) + 1) * 12)
}

/** Fills a buffer from a function of time. */
export const make = (length: number, f: (t: number, i: number) => number): Mono => {
  const b = silence(length)
  for (let i = 0; i < b.length; i++) b[i] = f(i / SR, i)
  return b
}
export const gain = (b: Mono, g: number) => {
  for (let i = 0; i < b.length; i++) b[i] *= g
  return b
}
export const drive = (b: Mono, k: number) => {
  const n = Math.tanh(k)
  for (let i = 0; i < b.length; i++) b[i] = Math.tanh(b[i] * k) / n
  return b
}
export const plus = (a: Mono, b: Mono, at = 0, g = 1) => {
  const o = Math.round(at * SR)
  for (let i = 0; i < b.length && i + o < a.length; i++) if (i + o >= 0) a[i + o] += b[i] * g
  return a
}
/** Brings a sound to the same loudness as every other: its loudest twentieth of a second. */
export const even = (b: Mono, to = 0.2) => {
  const w = Math.min(b.length, seconds(0.05))
  let q = 0,
    top = 0,
    peak = 0
  for (let i = 0; i < b.length; i++) {
    q += b[i] * b[i] - (i >= w ? b[i - w] * b[i - w] : 0)
    top = Math.max(top, q / w)
    peak = Math.max(peak, Math.abs(b[i]))
  }
  return gain(b, Math.min(to / Math.sqrt(top + 1e-12), 1 / (peak + 1e-9)))
}
/** No clicks at the end of a sound. */
export const fade = (b: Mono, s = 0.01) => {
  const n = Math.min(b.length, seconds(s))
  for (let i = 0; i < n; i++) b[b.length - 1 - i] *= i / n
  return b
}
export const swell = (b: Mono, s = 0.003) => {
  const n = Math.min(b.length, seconds(s))
  for (let i = 0; i < n; i++) b[i] *= i / n
  return b
}

/** Two-pole filters. The cutoff may move: give a function of time. */
export type Kind = 'low' | 'high' | 'band' | 'peak' | 'notch'
export const filter = (b: Mono, kind: Kind, freq: number | ((t: number) => number), q = 0.707, db = 0): Mono => {
  let x1 = 0,
    x2 = 0,
    y1 = 0,
    y2 = 0,
    b0 = 0,
    b1 = 0,
    b2 = 0,
    a1 = 0,
    a2 = 0
  const set = (f: number) => {
    const w = (2 * Math.PI * Math.min(f, SR * 0.47)) / SR,
      c = Math.cos(w),
      al = Math.sin(w) / (2 * q),
      A = 10 ** (db / 40)
    let a0 = 1 + al
    a1 = -2 * c
    a2 = 1 - al
    if (kind === 'low') {
      b0 = (1 - c) / 2
      b1 = 1 - c
      b2 = b0
    } else if (kind === 'high') {
      b0 = (1 + c) / 2
      b1 = -(1 + c)
      b2 = b0
    } else if (kind === 'band') {
      b0 = al
      b1 = 0
      b2 = -al
    } else if (kind === 'notch') {
      b0 = 1
      b1 = -2 * c
      b2 = 1
    } else {
      b0 = 1 + al * A
      b1 = -2 * c
      b2 = 1 - al * A
      a0 = 1 + al / A
      a2 = 1 - al / A
    }
    b0 /= a0
    b1 /= a0
    b2 /= a0
    a1 /= a0
    a2 /= a0
  }
  if (typeof freq === 'number') set(freq)
  for (let i = 0; i < b.length; i++) {
    if (typeof freq !== 'number' && i % 16 === 0) set(Math.max(10, freq(i / SR)))
    const x = b[i],
      y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
    x2 = x1
    x1 = x
    y2 = y1
    y1 = y
    b[i] = y
  }
  return b
}

/** A saw without the harsh edges. */
export const saw = (length: number, f: (t: number) => number, phase = 0): Mono => {
  let p = phase
  return make(length, (t) => {
    const d = f(t) / SR
    p += d
    if (p >= 1) p -= 1
    let v = 2 * p - 1
    if (p < d) {
      const x = p / d
      v -= x + x - x * x - 1
    } else if (p > 1 - d) {
      const x = (p - 1) / d
      v -= x * x + x + x + 1
    }
    return v
  })
}
export const sine = (length: number, f: (t: number) => number, phase = 0): Mono => {
  let p = phase
  return make(length, (t) => {
    p += f(t) / SR
    return Math.sin(2 * Math.PI * p)
  })
}

/** Rises in `a` seconds, then falls away with `d`. */
export const ad = (t: number, a: number, d: number) => (t < a ? t / a : Math.exp(-(t - a) / d))
/** Rises, stays, lets go. */
export const gate = (t: number, a: number, hold: number, r: number) =>
  t < a ? t / a : t < hold ? 1 : Math.exp(-(t - hold) / r)

// MARK: Mixing

export const place = (to: Stereo, b: Mono, at: number, g = 1, pan = 0) => {
  const o = Math.round(at * SR),
    l = Math.cos(((pan + 1) * Math.PI) / 4) * Math.SQRT2 * g,
    r = Math.sin(((pan + 1) * Math.PI) / 4) * Math.SQRT2 * g
  for (let i = Math.max(0, -o); i < b.length && i + o < to.L.length; i++) {
    to.L[i + o] += b[i] * l
    to.R[i + o] += b[i] * r
  }
}
export const both = (s: Stereo, f: (b: Mono) => unknown) => {
  f(s.L)
  f(s.R)
  return s
}
export const sum = (to: Stereo, from: Stereo, g = 1) => {
  for (let i = 0; i < to.L.length; i++) {
    to.L[i] += from.L[i] * g
    to.R[i] += from.R[i] * g
  }
  return to
}

/** A room: eight combs and four all-passes a side, after Schroeder and Moorer. */
export const room = (s: Stereo, size: number, damp: number, wet: number, before = 0.012): Stereo => {
  const n = s.L.length,
    out: Stereo = { L: new Float32Array(n), R: new Float32Array(n) },
    k = SR / 44100,
    wait = Math.round(before * SR)
  const combs = [1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617],
    passes = [556, 441, 341, 225]
  ;(['L', 'R'] as const).forEach((side, c) => {
    const x = new Float32Array(n),
      y = out[side]
    for (let i = wait; i < n; i++) x[i] = (s.L[i - wait] + s.R[i - wait]) * 0.5 * 0.6 + s[side][i - wait] * 0.4
    for (const d0 of combs) {
      const d = Math.round((d0 + c * 23) * k),
        z = new Float32Array(d)
      let p = 0,
        low = 0
      for (let i = 0; i < n; i++) {
        const v = z[p]
        low = v * (1 - damp) + low * damp
        z[p] = x[i] * 0.03 + low * size
        y[i] += v
        if (++p === d) p = 0
      }
    }
    for (const d0 of passes) {
      const d = Math.round((d0 + c * 23) * k),
        z = new Float32Array(d)
      let p = 0
      for (let i = 0; i < n; i++) {
        const v = z[p],
          w = y[i]
        y[i] = v - w
        z[p] = w + v * 0.5
        if (++p === d) p = 0
      }
    }
    gain(y, wet)
  })
  return out
}

/** Turns one thing down while another is loud. */
export const duck = (s: Stereo, by: { at: number; amount: number; hold: number; back: number }[]) => {
  const g = new Float32Array(s.L.length).fill(1)
  for (const { at, amount, hold, back } of by) {
    const a = Math.round((at - 0.008) * SR),
      n = seconds(hold + back * 4)
    for (let i = Math.max(0, a); i < Math.min(g.length, a + n); i++) {
      const t = (i - a) / SR,
        v = 1 - amount * (t < 0.008 ? t / 0.008 : t < hold ? 1 : Math.exp(-(t - hold) / back))
      g[i] = Math.min(g[i], v)
    }
  }
  for (let i = 0; i < g.length; i++) {
    s.L[i] *= g[i]
    s.R[i] *= g[i]
  }
  return s
}

/** Evens out the loud and the soft. */
export const squeeze = (s: Stereo, threshold: number, ratio: number, attack: number, release: number) => {
  const a = Math.exp(-1 / (attack * SR)),
    r = Math.exp(-1 / (release * SR))
  let e = 0
  for (let i = 0; i < s.L.length; i++) {
    const v = Math.max(Math.abs(s.L[i]), Math.abs(s.R[i]))
    e = v > e ? a * e + (1 - a) * v : r * e + (1 - r) * v
    if (e > threshold) {
      const g = (threshold * (e / threshold) ** (1 / ratio)) / e
      s.L[i] *= g
      s.R[i] *= g
    }
  }
  return s
}

/** Nothing gets past the ceiling, and it sees peaks coming. */
export const limit = (s: Stereo, ceiling: number, ahead = 0.004, release = 0.09) => {
  const n = s.L.length,
    w = seconds(ahead),
    need = new Float32Array(n),
    back = Math.exp(-1 / (release * SR))
  // A loudspeaker also plays what lies between two samples, so look there too.
  const between = [0.25, 0.5, 0.75].map((x) =>
    Array.from({ length: 12 }, (_, k) => {
      const d = k - 5 - x,
        w = Math.cos((Math.PI * d) / 13) ** 2
      return (Math.abs(d) < 1e-9 ? 1 : Math.sin(Math.PI * d) / (Math.PI * d)) * w
    }),
  )
  for (let i = 0; i < n; i++) {
    let v = Math.max(Math.abs(s.L[i]), Math.abs(s.R[i]))
    if (v > ceiling * 0.6 && i > 5 && i < n - 7)
      for (const taps of between) {
        let l = 0,
          r = 0
        for (let k = 0; k < 12; k++) {
          l += s.L[i + k - 5] * taps[k]
          r += s.R[i + k - 5] * taps[k]
        }
        v = Math.max(v, Math.abs(l), Math.abs(r))
      }
    need[i] = v > ceiling ? ceiling / v : 1
  }
  // The smallest gain within reach, by blocks from both sides.
  const min = new Float32Array(n),
    l = new Float32Array(n),
    r = new Float32Array(n)
  for (let i = 0; i < n; i++) l[i] = i % w ? Math.min(l[i - 1], need[i]) : need[i]
  for (let i = n - 1; i >= 0; i--) r[i] = i === n - 1 || (i + 1) % w === 0 ? need[i] : Math.min(r[i + 1], need[i])
  for (let i = 0; i < n; i++) min[i] = Math.min(r[i], l[Math.min(n - 1, i + w - 1)])
  let g = 1
  for (let i = 0; i < n; i++) {
    g = min[i] < g ? g + (min[i] - g) * (1 - Math.exp(-5 / w)) : Math.min(min[i], 1 - (1 - g) * back)
    g = Math.min(g, 1)
    const v = Math.min(g, min[i])
    s.L[i] *= v
    s.R[i] *= v
  }
  return s
}

export const wav = (s: Stereo, file: string) => {
  const n = s.L.length,
    b = Buffer.alloc(44 + n * 4)
  b.write('RIFF', 0)
  b.writeUInt32LE(36 + n * 4, 4)
  b.write('WAVEfmt ', 8)
  b.writeUInt32LE(16, 16)
  b.writeUInt16LE(1, 20)
  b.writeUInt16LE(2, 22)
  b.writeUInt32LE(SR, 24)
  b.writeUInt32LE(SR * 4, 28)
  b.writeUInt16LE(4, 32)
  b.writeUInt16LE(16, 34)
  b.write('data', 36)
  b.writeUInt32LE(n * 4, 40)
  for (let i = 0; i < n; i++)
    for (const [k, x] of [s.L[i], s.R[i]].entries())
      b.writeInt16LE(
        Math.max(-32768, Math.min(32767, Math.round(x * 32767 + (rnd() - rnd()) * 0.5))),
        44 + i * 4 + k * 2,
      )
  writeFileSync(file, b)
}
