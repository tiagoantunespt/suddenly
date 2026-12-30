/** Small maths for moving things. */
export type P = [number, number];

export const clamp = (v: number, a = 0, b = 1) => Math.min(b, Math.max(a, v));
export const lerp = (a: number, b: number, t: number) => a + (b - a) * t;
export const mix = (a: P, b: P, t: number): P => [lerp(a[0], b[0], t), lerp(a[1], b[1], t)];

/** Cubic easing with the handles of a CSS curve. */
export const curve = (x1: number, y1: number, x2: number, y2: number) => (x: number) => {
  if (x <= 0) return 0;
  if (x >= 1) return 1;
  const at = (a: number, b: number, t: number) => 3 * a * t * (1 - t) ** 2 + 3 * b * t * t * (1 - t) + t ** 3;
  let lo = 0, hi = 1;
  for (let i = 0; i < 24; i++) { const m = (lo + hi) / 2; if (at(x1, x2, m) < x) lo = m; else hi = m; }
  return at(y1, y2, (lo + hi) / 2);
};
export const glide = curve(0.72, 0, 0.12, 1); // the camera
export const soft = curve(0.45, 0, 0.2, 1);
export const rush = curve(0.8, 0, 0.9, 0.4); // leaves slowly, arrives at full speed
export const land = curve(0.1, 0.7, 0.2, 1); // arrives fast, settles
export const linear = (x: number) => clamp(x);

/** How far along we are between two frames. */
export const prog = (f: number, a: number, b: number, ease: (x: number) => number = soft) => ease(clamp((f - a) / (b - a)));

/** 0 to 1 with a bounce past it: things that pop up. */
export const pop = (f: number, at: number, speed = 1) => { const t = (f - at) * speed; return t < 0 ? 0 : 1 - Math.exp(-0.26 * t) * Math.cos(0.4 * t); };
/** From big to its size, hard: things that hit the page. */
export const slam = (f: number, at: number, big = 1.7) => { const t = f - at; return t < 0 ? 0 : 1 + big * Math.exp(-0.62 * t) - 0.16 * Math.exp(-0.2 * t) * Math.sin(0.55 * t); };
/** A knock that dies away. */
export const knock = (f: number, at: number, decay = 0.22) => (f < at ? 0 : Math.exp(-decay * (f - at)));

/** Always the same random number for the same seed. */
export const dice = (n: number) => { const x = Math.sin(n * 127.1 + 311.7) * 43758.5453; return x - Math.floor(x); };
export const spread = (n: number, by: number) => (dice(n) * 2 - 1) * by;
/** Drawn things are never quite still: which drawing of them is up. */
export const drawing = (f: number, hold = 8) => Math.floor(f / hold);

/** The screen shakes when something heavy lands. */
export const shake = (f: number, hits: { at: number; by: number }[]): P => {
  let x = 0, y = 0;
  hits.forEach(({ at, by }, i) => {
    const k = knock(f, at, 0.2) * by;
    if (f < at || k < 0.2) return;
    const n = Math.floor((f - at) / 2);
    x += spread(at + n * 7 + i, k); y += spread(at + n * 13 + 3 + i, k);
  });
  return [x, y];
};

export const poly = (pts: P[]) => `polygon(${pts.map(([x, y]) => `${x.toFixed(2)}px ${y.toFixed(2)}px`).join(",")})`;
export const pathOf = (pts: P[]) => `M${pts.map(([x, y]) => `${x.toFixed(2)} ${y.toFixed(2)}`).join("L")}Z`;

/** A jagged star, the shape of every surprise in this film. */
export const star = (cx: number, cy: number, r: number, inner = 0.74, n = 18, seed = 1, turn = 0): P[] =>
  Array.from({ length: n * 2 }, (_, k) => {
    const a = ((k + 0.5) / (n * 2)) * Math.PI * 2 + turn, q = k % 2 ? r * inner * (0.94 + dice(seed + k) * 0.12) : r * (0.88 + dice(seed + k * 3) * 0.24);
    return [cx + Math.cos(a) * q, cy + Math.sin(a) * q] as P;
  });

/** A value that moves between stops: [frame it leaves, frame it arrives, value]. */
export type Stop<T> = { from: number; to: number; v: T; ease?: (x: number) => number };
export const travel = <T extends Record<string, number>>(f: number, start: T, stops: Stop<T>[]): T => {
  let now = start;
  for (const s of stops) {
    if (f <= s.from) break;
    const t = prog(f, s.from, s.to, s.ease ?? glide), out = {} as Record<string, number>;
    for (const k in now) out[k] = k === "k" ? now[k] * (s.v[k] / now[k]) ** t : lerp(now[k], s.v[k], t);
    now = out as T;
  }
  return now;
};
