/** The film's clock, shared by the pictures and the sound. 150 beats a minute at 60 frames a second makes a beat exactly 24 frames. */
export const FPS = 60
export const BEAT = 24
export const BAR = 96

/** The frame at a bar and beat. */
export const at = (bar: number, beat = 0) => Math.round((bar * 4 + beat) * BEAT)

export const TOTAL = at(37, 2)

/** Where each scene begins. */
export const S = {
  open: 0,
  klang: at(3),
  title: at(5),
  cut: at(7),
  drop: at(10),
  looks: at(13),
  script: at(17),
  noise: at(25),
  read: at(28),
  share: at(30),
  end: at(32),
  again: at(35),
} as const

export const open = { caption: 20, typed: [30, 78], gone: 180, word: at(2) } as const

export const klang = {
  flash: S.klang,
  letters: [0, 4, 8, 12, 16, 20].map((f) => S.klang + 2 + f),
  cat: at(4),
  balloon: at(4) + 8,
} as const

/** Eight letters, a sixteenth apart, then the line under them. */
export const title = {
  letters: Array.from({ length: 8 }, (_, k) => S.title + 6 + k * 6),
  full: at(5, 2) + 6,
  line: at(6),
  cast: at(6, 1),
  fold: at(6, 3),
} as const

export const cut = {
  icon: S.cut,
  click: at(7, 1),
  window: at(7, 1) + 6,
  dive: at(7, 3),
  caption: at(7, 3),
  slashes: [at(8, 1), at(8, 3), at(9, 1)],
} as const

export const drop = {
  stack: S.drop - 18,
  caption: S.drop + 6,
  lands: [at(10, 2), at(10, 3), at(11, 0), at(11, 1)],
  inks: 12,
  dive: at(12, 1),
} as const

export const LOOKS = ['ink', 'newsprint', 'pop', 'noir', 'manga'] as const
export type Look = (typeof LOOKS)[number] | 'original'
export const looks = {
  card: S.looks - 14,
  caption: S.looks + 6,
  picks: [
    { f: at(13, 2), look: 'newsprint' },
    { f: at(14, 0), look: 'pop' },
    { f: at(14, 2), look: 'noir' },
    { f: at(15, 0), look: 'manga' },
    { f: at(15, 2), look: 'ink' },
  ] as { f: number; look: Look }[],
  back: at(16),
  /** The whole page runs through them once more. */
  page: [
    { f: at(16, 0) + 12, look: 'pop' },
    { f: at(16, 1), look: 'manga' },
    { f: at(16, 1) + 12, look: 'newsprint' },
    { f: at(16, 2), look: 'noir' },
    { f: at(16, 2) + 12, look: 'ink' },
  ] as { f: number; look: Look }[],
}

export const SCRIPT: { kind: 'panel' | 'caption' | 'effect' | 'say'; cue: string; words: string }[] = [
  { kind: 'panel', cue: 'PANEL 1:', words: 'A cat on a wall.' },
  { kind: 'caption', cue: 'CAPTION:', words: 'It was an ordinary night.' },
  { kind: 'say', cue: 'CAT (thinking):', words: 'Nobody has fed me since *Tuesday*.' },
  { kind: 'panel', cue: 'PANEL 2:', words: 'The lamp bursts into life.' },
  { kind: 'effect', cue: 'SFX:', words: 'KLANG!' },
  { kind: 'panel', cue: 'PANEL 3:', words: 'Close on the cat.' },
  { kind: 'say', cue: 'CAT (shouting):', words: '?!' },
  { kind: 'panel', cue: 'PANEL 4:', words: 'A robot in the doorway.' },
  { kind: 'say', cue: 'ROBOT (radio):', words: 'Good evening. I am the new keeper.' },
  { kind: 'say', cue: 'CAT:', words: 'Do you have *fish*?' },
]

export const script = {
  card: S.script - 6,
  caption: S.script + 8,
  typing: [S.script + 16, at(19, 2)],
  click: at(20),
  caption2: at(20) + 8,
  /** The camera's stops, and what lands at each. */
  night: at(20, 1),
  ordinary: at(20, 1) + 4,
  puffs: [at(20, 2) + 8, at(20, 2) + 14, at(20, 2) + 20],
  thought: at(20, 3) + 4,
  lamp: at(21, 3),
  klang: at(21, 3) + 6,
  cat: at(22, 2),
  huh: at(22, 2) + 6,
  door: at(23, 0),
  robot: at(23, 0) + 10,
  fish: at(24, 0),
  back: at(24, 2),
} as const

export const noise = {
  click: at(25, 1),
  grab: at(25, 2),
  let: at(25, 3),
  caption: at(25, 1) + 8,
  hits: Array.from({ length: 8 }, (_, k) => at(26, k)),
} as const

export const read = { caption: S.read + 12, stops: [S.read, at(28, 2), at(29, 0), at(29, 2)] } as const

export const share = {
  wall: S.share,
  caption: S.share + 10,
  chips: [at(30, 2), at(30, 3), at(31, 0), at(31, 1)],
} as const

export const end = {
  letters: Array.from({ length: 8 }, (_, k) => S.end + 4 + k * 3),
  chips: [at(33, 0), at(33, 1), at(33, 2)],
  rest: at(34),
} as const

export const again = {
  turn: S.again + 55,
  balloon: S.again + 74,
  iris: at(36, 2) + 4,
  closed: at(36, 3) + 12,
  icon: at(37),
} as const
