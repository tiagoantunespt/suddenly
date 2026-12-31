/** The band. Every instrument is a function that gives back one note. */
import {
  ad,
  drive,
  fade,
  filter,
  gain,
  gate,
  make,
  noise,
  plus,
  rnd,
  saw,
  silence,
  sine,
  SR,
  swell,
  type Mono,
} from './dsp.ts'

// MARK: Strings

/** A plucked string: a burst of noise going round and round, getting duller. */
const string = (f: number, length: number, { bright = 0.5, sustain = 0.996, pick = 0.13, soft = 0 } = {}): Mono => {
  const out = silence(length),
    d = SR / f - (1 - bright),
    n = Math.floor(d),
    part = d - n,
    z = new Float32Array(n + 2),
    burst = new Float32Array(n + 2)
  let low = 0
  for (let i = 0; i < burst.length; i++) {
    low += (noise() - low) * (1 - soft)
    burst[i] = low
  }
  // Where the string is plucked takes some overtones away.
  const comb = Math.max(1, Math.round(n * pick))
  for (let i = 0; i < burst.length; i++) z[i] = burst[i] - burst[(i + comb) % burst.length] * 0.9
  let p = 0,
    last = 0
  for (let i = 0; i < out.length; i++) {
    const a = z[p],
      b = z[(p + 1) % z.length],
      v = a + (b - a) * (1 - part),
      w = (v * bright + last * (1 - bright)) * sustain
    last = v
    out[i] = v
    z[(p + n + 1) % z.length] = w
    p = (p + 1) % z.length
  }
  return out
}

/** The surf guitar: bright, close to the bridge, a bit of drive. `mute` rests the hand on the strings. */
export const guitar = (f: number, length: number, { mute = false, hard = 1, slide = 0 } = {}): Mono => {
  const tail = mute ? 0.18 : length + 0.35
  let b = string(f, tail, {
    bright: mute ? 0.62 : 0.86,
    sustain: mute ? 0.965 : 0.9972,
    pick: 0.09,
    soft: mute ? 0.35 : 0.12,
  })
  if (slide) b = bend(b, (t) => 2 ** ((slide * Math.max(0, 1 - t / 0.09)) / 12))
  filter(b, 'peak', 2600, 0.9, 7)
  filter(b, 'peak', 900, 0.8, 2)
  filter(b, 'high', 130)
  drive(gain(b, 0.9 * hard), 2.1)
  filter(b, 'low', 6200)
  for (let i = 0; i < b.length; i++) {
    const t = i / SR
    b[i] *= t > length ? Math.exp(-(t - length) / 0.06) : 1
  }
  return fade(b, 0.02)
}

/** Reads a buffer faster or slower. */
export const bend = (b: Mono, rate: (t: number) => number): Mono => {
  const out = new Float32Array(b.length)
  let p = 0
  for (let i = 0; i < out.length; i++) {
    const k = Math.floor(p),
      x = p - k
    out[i] = k + 1 < b.length ? b[k] * (1 - x) + b[k + 1] * x : 0
    p += rate(i / SR)
  }
  return out
}

/** An upright bass with a little growl. */
export const bass = (f: number, length: number, hard = 1): Mono => {
  const b = string(f, length + 0.12, { bright: 0.55, sustain: 0.9965, pick: 0.22, soft: 0.45 }),
    body = sine(length + 0.12, (t) => f * (1 + 0.012 * Math.exp(-t / 0.02)))
  for (let i = 0; i < b.length; i++) {
    const t = i / SR,
      e = t > length ? Math.exp(-(t - length) / 0.03) : 1
    b[i] = (b[i] * 0.75 + body[i] * 0.62 * ad(t, 0.006, 0.5)) * e
  }
  drive(gain(b, 1.1 * hard), 1.6)
  filter(b, 'low', 1900)
  filter(b, 'peak', 750, 1, 3)
  return fade(b, 0.012)
}

// MARK: Winds

/** One horn. It leans into the note, then opens up. */
const horn = (f: number, length: number, bite: number, fall: number, detune: number): Mono => {
  const r = 2 ** (detune / 1200),
    wob = rnd() * 6,
    b = saw(
      length + 0.16,
      (t) =>
        f *
        r *
        (1 - 0.055 * Math.exp(-t / 0.022)) *
        (1 + 0.004 * Math.min(1, t * 3) * Math.sin(2 * Math.PI * 5.4 * t + wob)) *
        (t > length - 0.02 && fall ? 2 ** ((-fall * (t - length + 0.02)) / 0.16 / 12) : 1),
      rnd(),
    )
  filter(b, 'low', (t) => 500 + bite * (0.35 + 0.65 * Math.exp(-t / 0.13)) * Math.min(1, t / 0.018), 1.1)
  for (let i = 0; i < b.length; i++) {
    const t = i / SR
    b[i] *= gate(t, 0.014, length, 0.035) * (0.72 + 0.28 * Math.exp(-t / 0.09))
  }
  return b
}
/** A few horns on one chord. */
export const brass = (fs: number[], length: number, { bite = 4200, fall = 0 } = {}): Mono => {
  const b = silence(length + 0.16)
  for (const f of fs)
    for (const d of [-7, 6]) plus(b, horn(f, length, bite, fall, d + noise() * 2), 0, 0.5 / Math.sqrt(fs.length))
  drive(b, 1.5)
  filter(b, 'peak', 1500, 0.9, 3)
  filter(b, 'high', 140)
  return fade(b, 0.01)
}
/** A trumpet with a hat over it: wah. */
export const wah = (f: number, length: number, down = 0): Mono => {
  const b = saw(
    length + 0.1,
    (t) =>
      f *
      2 ** ((-down * Math.max(0, t - length * 0.35)) / length / 12) *
      (1 + 0.006 * Math.sin(2 * Math.PI * 5.8 * t) * Math.min(1, t * 4)),
  )
  const open = (t: number) => 480 + 1500 * Math.sin(Math.min(1, t / length) * Math.PI) ** 1.4
  const c = Float32Array.from(b)
  filter(b, 'band', open, 2.6)
  filter(c, 'band', (t) => open(t) * 2.3, 3.5)
  for (let i = 0; i < b.length; i++) b[i] = (b[i] * 1.7 + c[i] * 0.8) * gate(i / SR, 0.03, length, 0.05)
  return fade(drive(b, 1.3), 0.01)
}

// MARK: Keys

export const organ = (f: number, length: number): Mono => {
  const b = silence(length + 0.05),
    bars: [number, number][] = [
      [0.5, 0.5],
      [1, 0.85],
      [1.5, 0.45],
      [2, 0.42],
      [3, 0.22],
      [4, 0.16],
    ]
  for (const [r, g] of bars) {
    const p = rnd() * 6.3
    for (let i = 0; i < b.length; i++) {
      const t = i / SR
      b[i] += Math.sin(2 * Math.PI * f * r * t + p + 0.35 * Math.sin(2 * Math.PI * 6.6 * t)) * g
    }
  }
  for (let i = 0; i < b.length; i++) {
    const t = i / SR
    b[i] =
      (b[i] * 0.42 + (t < 0.004 ? noise() * 0.25 : 0)) *
      gate(t, 0.004, length, 0.012) *
      (1 - 0.2 * Math.sin(2 * Math.PI * 6.6 * t))
  }
  return fade(drive(b, 1.4), 0.006)
}
/** A vibraphone, for thinking. */
export const vibes = (f: number, length: number): Mono =>
  fade(
    make(
      length,
      (t) =>
        (Math.sin(2 * Math.PI * f * t + 1.1 * Math.exp(-t / 0.05) * Math.sin(2 * Math.PI * f * 4 * t)) *
          Math.exp(-t / 0.8) +
          0.18 * Math.sin(2 * Math.PI * f * 4 * t) * Math.exp(-t / 0.16)) *
        (1 - 0.3 * (0.5 + 0.5 * Math.sin(2 * Math.PI * 5.2 * t))) *
        Math.min(1, t / 0.002) *
        0.6,
    ),
    0.03,
  )
/** A toy piano: little steel rods, a wooden knock. */
export const toy = (f: number, length: number): Mono => {
  const parts: [number, number, number][] = [
    [1, 0.8, 0.5],
    [2.76, 0.26, 0.22],
    [5.4, 0.16, 0.09],
    [8.9, 0.07, 0.04],
  ]
  const b = make(
    length,
    (t) =>
      parts.reduce((s, [r, g, d]) => s + Math.sin(2 * Math.PI * f * r * t) * g * Math.exp(-t / d), 0) *
      Math.min(1, t / 0.0012) *
      0.7,
  )
  return fade(
    plus(
      b,
      filter(
        make(0.03, (t) => noise() * Math.exp(-t / 0.005)),
        'band',
        900,
        1.2,
      ),
      0,
      0.7,
    ),
    0.03,
  )
}

// MARK: Drums

export const kick = (hard = 1): Mono => {
  const b = sine(0.34, (t) => 47 + 105 * Math.exp(-t / 0.026))
  for (let i = 0; i < b.length; i++) {
    const t = i / SR
    b[i] = b[i] * ad(t, 0.001, 0.105) * 1.25 + (t < 0.012 ? noise() * 0.35 * (1 - t / 0.012) : 0)
  }
  return fade(gain(drive(b, 1.9), 0.95 * hard), 0.02)
}
export const snare = (hard = 1): Mono => {
  const b = make(0.26, (t) => noise() * (0.75 * Math.exp(-t / 0.062) + 0.25 * Math.exp(-t / 0.012)))
  filter(b, 'high', 1250)
  filter(b, 'peak', 4200, 0.8, 4)
  return fade(
    gain(
      drive(
        plus(
          b,
          make(
            0.2,
            (t) =>
              (Math.sin(2 * Math.PI * (188 + 60 * Math.exp(-t / 0.012)) * t) * 0.8 +
                Math.sin(2 * Math.PI * 331 * t) * 0.35) *
              Math.exp(-t / 0.055),
          ),
        ),
        1.5,
      ),
      0.85 * hard,
    ),
    0.02,
  )
}
const tin = (length: number, d: number) => {
  const fs = [2491, 3270, 4123, 5371, 6089, 8011],
    b = make(
      length,
      (t) => (fs.reduce((s, f) => s + Math.sign(Math.sin(2 * Math.PI * f * t)), 0) / 6) * 0.45 + noise() * 0.65,
    )
  filter(b, 'high', 7200)
  for (let i = 0; i < b.length; i++) b[i] *= Math.exp(-i / SR / d)
  return fade(b, 0.01)
}
export const hat = (open = false) => tin(open ? 0.34 : 0.07, open ? 0.11 : 0.017)
export const crash = (length = 2.2): Mono => {
  const fs = [313, 487, 701, 1123, 1637, 2371, 3301, 4507, 6011],
    b = make(
      length,
      (t) =>
        noise() * 0.7 +
        fs.reduce(
          (s, f, k) => s + Math.sin(2 * Math.PI * f * (1 + 0.0007 * k) * t + 3 * Math.sin(2 * Math.PI * f * 1.483 * t)),
          0,
        ) *
          0.09,
    )
  filter(b, 'high', 1700)
  for (let i = 0; i < b.length; i++) {
    const t = i / SR
    b[i] *= 0.6 * Math.exp(-t / (length * 0.26)) + 0.4 * Math.exp(-t / 0.05)
  }
  return fade(b, 0.1)
}
export const tom = (f: number, hard = 1): Mono => {
  const b = sine(0.42, (t) => f * (1 + 0.7 * Math.exp(-t / 0.03)))
  for (let i = 0; i < b.length; i++) {
    const t = i / SR
    b[i] = b[i] * ad(t, 0.001, 0.13) + (t < 0.02 ? noise() * 0.18 * (1 - t / 0.02) : 0)
  }
  return fade(gain(drive(b, 1.5), hard), 0.02)
}
export const kettle = (f: number, length = 1.4): Mono =>
  fade(
    make(
      length,
      (t) =>
        (
          [
            [1, 1, 0.55],
            [1.504, 0.55, 0.36],
            [1.742, 0.3, 0.2],
            [2, 0.32, 0.22],
          ] as const
        ).reduce(
          (s, [r, g, d]) =>
            s + Math.sin(2 * Math.PI * f * r * (1 + 0.012 * Math.exp(-t / 0.03)) * t) * g * Math.exp(-t / d),
          0,
        ) *
          0.55 +
        (t < 0.014 ? noise() * 0.2 : 0),
    ),
    0.05,
  )
/** Two fingers. */
export const snap = (): Mono => {
  const b = make(0.16, (t) => noise() * (Math.exp(-t / 0.004) * 0.5 + (t > 0.011 ? Math.exp(-(t - 0.011) / 0.013) : 0)))
  filter(b, 'band', 2350, 1.5)
  filter(b, 'peak', 1500, 1.5, 6)
  return fade(gain(b, 2.6), 0.01)
}
export const shaker = (): Mono => {
  const b = make(0.08, (t) => noise() * Math.sin(Math.min(1, t / 0.05) * Math.PI))
  filter(b, 'high', 6200)
  return fade(b, 0.01)
}
/** A hollow block of wood. */
export const block = (f: number): Mono =>
  fade(
    make(
      0.12,
      (t) =>
        (Math.sin(2 * Math.PI * f * t) * Math.exp(-t / 0.022) +
          Math.sin(2 * Math.PI * f * 2.42 * t) * 0.4 * Math.exp(-t / 0.009)) *
        Math.min(1, t / 0.0006),
    ),
    0.01,
  )
export const bell = (f: number, length = 1.6): Mono =>
  fade(
    make(
      length,
      (t) =>
        (
          [
            [0.5, 0.25, 1.1],
            [1, 0.8, 0.9],
            [1.19, 0.35, 0.6],
            [2, 0.5, 0.5],
            [2.74, 0.4, 0.34],
            [3.76, 0.25, 0.22],
            [5.2, 0.18, 0.12],
          ] as const
        ).reduce((s, [r, g, d]) => s + Math.sin(2 * Math.PI * f * r * t) * g * Math.exp(-t / d), 0) *
        Math.min(1, t / 0.001) *
        0.45,
    ),
    0.08,
  )

// MARK: Noises

/** Air. The pitch of it goes from a to b, the loudest part is at `top`. */
export const whoosh = (length: number, a: number, b: number, top = 0.6, q = 1.3): Mono => {
  const x = make(length, () => noise())
  filter(x, 'band', (t) => a * (b / a) ** (t / length), q)
  for (let i = 0; i < x.length; i++) {
    const t = i / x.length
    x[i] *= (t < top ? (t / top) ** 2.2 : ((1 - t) / (1 - top)) ** 1.5) * 2.4
  }
  return x
}
export const click = (up = false): Mono => {
  const b = make(
    0.03,
    (t) =>
      noise() * Math.exp(-t / 0.0012) +
      Math.sin(2 * Math.PI * (up ? 3400 : 2500) * t) * 0.8 * Math.exp(-t / 0.003) +
      Math.sin(2 * Math.PI * (up ? 900 : 640) * t) * 0.5 * Math.exp(-t / 0.005),
  )
  return fade(b, 0.004)
}
/** Paper coming down flat on a table. */
export const slap = (hard = 1): Mono => {
  const b = make(0.16, (t) => noise() * (Math.exp(-t / 0.011) + 0.22 * Math.exp(-t / 0.045)))
  filter(b, 'band', 1500, 0.55)
  return fade(
    gain(
      drive(
        plus(
          gain(b, 1.8),
          make(0.12, (t) => Math.sin(2 * Math.PI * (118 + 90 * Math.exp(-t / 0.01)) * t) * Math.exp(-t / 0.028)),
          0,
          0.9,
        ),
        1.5,
      ),
      hard,
    ),
    0.01,
  )
}
/** The knife. */
export const slash = (): Mono => {
  const b = whoosh(0.2, 1400, 9500, 0.55, 0.9),
    out = silence(0.75)
  plus(out, b, 0, 0.9)
  const ring = make(
    0.55,
    (t) =>
      [3120, 4470, 5210, 6890, 8350].reduce(
        (s, f, k) =>
          s + Math.sin(2 * Math.PI * f * (1 + 0.02 * Math.exp(-t / 0.05)) * t + k) * Math.exp(-t / (0.13 - k * 0.015)),
        0,
      ) *
      0.12 *
      Math.min(1, t / 0.004),
  )
  plus(out, ring, 0.09, 1)
  // Paper giving way.
  const rip = make(0.16, (t) => (rnd() < 0.2 ? noise() : 0) * Math.sin(Math.min(1, t / 0.16) * Math.PI))
  filter(rip, 'band', 2900, 0.7)
  plus(out, rip, 0.05, 2.6)
  return fade(out, 0.05)
}
export const bloop = (a: number, b: number, length = 0.09): Mono => {
  const x = sine(length, (t) => a * (b / a) ** Math.min(1, t / (length * 0.7)))
  for (let i = 0; i < x.length; i++) x[i] *= ad(i / SR, 0.003, length * 0.36)
  return fade(x, 0.01)
}
/** Ink. */
export const splat = (): Mono => {
  const b = make(0.3, (t) => noise() * Math.exp(-t / 0.05))
  filter(b, 'low', (t) => 500 + 4200 * Math.exp(-t / 0.045), 1.6)
  for (let k = 0; k < 7; k++)
    plus(b, bloop(240 + rnd() * 500, 700 + rnd() * 1200, 0.03 + rnd() * 0.04), 0.03 + rnd() * 0.17, 0.32)
  return fade(b, 0.02)
}
export const key = (): Mono => {
  const f = 1500 + rnd() * 900,
    b = make(
      0.05,
      (t) =>
        noise() * Math.exp(-t / 0.0022) * 0.8 +
        Math.sin(2 * Math.PI * f * t) * 0.35 * Math.exp(-t / 0.004) +
        Math.sin(2 * Math.PI * (210 + rnd() * 6) * t) * 0.5 * Math.exp(-t / 0.011),
    )
  return fade(filter(b, 'high', 160), 0.008)
}
export const buzz = (length: number): Mono => {
  const b = saw(length, () => 100 + noise() * 3)
  const c = make(length, () => (rnd() < 0.03 ? noise() * 2 : 0))
  plus(b, c, 0, 0.8)
  filter(b, 'band', 2400, 0.6)
  return swell(fade(gain(b, 1.6), 0.02), 0.004)
}
/** Hot metal, hit hard. The film turns on this one. */
export const klang = (): Mono => {
  const f = 329.6,
    parts: [number, number, number][] = [
      [0.5, 0.5, 1.5],
      [0.998, 0.8, 1.3],
      [1.186, 0.5, 0.9],
      [1.506, 0.42, 0.7],
      [2.01, 0.55, 0.62],
      [2.52, 0.4, 0.5],
      [2.67, 0.36, 0.45],
      [3.02, 0.3, 0.36],
      [4.16, 0.34, 0.27],
      [5.43, 0.3, 0.2],
      [6.8, 0.24, 0.14],
      [8.2, 0.2, 0.1],
    ]
  const b = make(
    3,
    (t) =>
      parts.reduce(
        (s, [r, g, d], k) =>
          s + Math.sin(2 * Math.PI * f * r * t * (1 + 0.004 * Math.exp(-t / 0.03)) + k * 1.7) * g * Math.exp(-t / d),
        0,
      ) *
      0.36 *
      Math.min(1, t / 0.0008),
  )
  const hit = make(0.12, (t) => noise() * Math.exp(-t / 0.014))
  filter(hit, 'band', 3300, 0.5)
  plus(b, hit, 0, 2.2)
  return fade(drive(b, 1.7), 0.3)
}
export const thud = (f: number, length: number, dirt = 0.4): Mono => {
  const b = sine(length, (t) => f * (0.45 + 0.9 * Math.exp(-t / 0.07)))
  const n = make(length, (t) => noise() * Math.exp(-t / (length * 0.16)))
  filter(n, 'low', 420, 0.8)
  for (let i = 0; i < b.length; i++) b[i] = b[i] * ad(i / SR, 0.002, length * 0.27) + n[i] * dirt * 2.4
  return fade(drive(b, 2.2), 0.05)
}
export const splash = (): Mono => {
  const b = make(
    0.9,
    (t) => noise() * ((t < 0.03 ? t / 0.03 : Math.exp(-(t - 0.03) / 0.16)) + 0.25 * Math.exp(-t / 0.35)),
  )
  filter(b, 'band', (t) => 900 + 3600 * Math.exp(-t / 0.12), 0.7)
  gain(b, 1.7)
  for (let k = 0; k < 22; k++)
    plus(b, bloop(350 + rnd() * 700, 900 + rnd() * 1900, 0.02 + rnd() * 0.05), 0.08 + rnd() * rnd() * 0.65, 0.3)
  return fade(b, 0.05)
}
export const zap = (length = 0.36): Mono => {
  let hold = 0,
    v = 1
  const b = saw(length, (t) => {
    if (t > hold) {
      hold = t + 0.012 + rnd() * 0.02
      v = 0.6 + rnd() * 1.1
    }
    return 190 * v * (1 + 3 * Math.exp(-t / 0.05))
  })
  for (let i = 0; i < b.length; i++)
    b[i] = b[i] * Math.sin(2 * Math.PI * 1310 * (i / SR)) + (rnd() < 0.06 ? noise() : 0) * 0.8
  filter(b, 'high', 700)
  filter(b, 'peak', 3500, 1, 6)
  return swell(fade(drive(b, 1.8), 0.03), 0.002)
}
/** The telephone in the hall. */
export const ring = (length = 0.38): Mono =>
  fade(
    make(length, (t) => {
      const k = (t * 23) % 1,
        e = Math.exp(-k / 7) * (0.35 + 0.65 * Math.exp(-k * 3))
      return (
        (Math.sin(2 * Math.PI * 1568 * t) +
          0.7 * Math.sin(2 * Math.PI * 1975 * t) +
          0.4 * Math.sin(2 * Math.PI * 4230 * t) +
          0.25 * Math.sin(2 * Math.PI * 5620 * t)) *
        e *
        0.4
      )
    }),
    0.04,
  )
export const snore = (length = 0.42): Mono => {
  const b = make(length, (t) => noise() * (0.3 + 0.7 * Math.max(0, Math.sin(2 * Math.PI * 27 * t)) ** 2))
  filter(b, 'band', (t) => 260 + 240 * (t / length), 2.4)
  for (let i = 0; i < b.length; i++) b[i] *= Math.sin((i / b.length) * Math.PI) ** 1.5 * 3
  return b
}
/** What a robot says. */
export const beep = (f: number, length: number): Mono => {
  const b = make(
    length,
    (t) => Math.sign(Math.sin(2 * Math.PI * f * t)) * 0.4 + Math.sin(2 * Math.PI * f * 2 * t) * 0.2,
  )
  filter(b, 'low', 3200)
  filter(b, 'peak', 1300, 1.4, 6)
  return swell(fade(b, 0.012), 0.004)
}
export const slidewhistle = (a: number, b: number, length: number): Mono => {
  const x = sine(length, (t) => a * (b / a) ** (t / length) * (1 + 0.013 * Math.sin(2 * Math.PI * 7 * t)))
  for (let i = 0; i < x.length; i++) x[i] = (x[i] + noise() * 0.03) * Math.min(1, i / SR / 0.03)
  return fade(x, 0.05)
}
/** The sea at night: slow waves, a long way down. */
export const sea = (length: number): Mono => {
  const a = make(length, () => noise()),
    b = make(length, () => noise())
  filter(a, 'low', 420)
  filter(b, 'band', 1500, 0.5)
  for (let i = 0; i < a.length; i++) {
    const t = i / SR,
      w = (0.5 + 0.5 * Math.sin((2 * Math.PI * t) / 3.4 - 1.3)) ** 2
    a[i] = a[i] * (0.8 + 0.7 * w) + b[i] * 0.55 * w
  }
  return swell(fade(a, 1), 0.5)
}
export const riser = (length: number): Mono => {
  const b = make(length, () => noise())
  filter(b, 'band', (t) => 300 * 22 ** (t / length), 1.1)
  for (let i = 0; i < b.length; i++) b[i] *= (i / b.length) ** 2.4 * 2
  return fade(b, 0.004)
}
