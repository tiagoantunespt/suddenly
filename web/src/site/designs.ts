import { hex } from '../book/look'
import { BODY, FONTS } from '../lib/fonts'
import type { Block, Site } from '../lib/types'

/** back is the page, ink writes on it, accent stands out, paper is what balloons and cards are made of. */
export type Palette = { back: string; ink: string; accent: string; paper: string }
export type Pattern = 'none' | 'dots' | 'stripes' | 'stars' | 'specks' | 'rays' | 'grid'
export type Design = {
  id: string
  name: string
  words: string
  palettes: Palette[]
  display: string
  body: string
  pattern: Pattern
  as: 'covers' | 'spines' | 'list'
}

const p = (back: string, ink: string, accent: string, paper: string): Palette => ({ back, ink, accent, paper })
export const DESIGNS: Design[] = [
  {
    id: 'newsstand',
    name: 'Newsstand',
    words: 'Loud covers on a rack',
    display: 'boom',
    body: 'grotesk',
    pattern: 'dots',
    as: 'covers',
    palettes: [
      p('#ffd62e', '#14121a', '#ee3524', '#ffffff'),
      p('#17a9e1', '#14121a', '#ffd62e', '#ffffff'),
      p('#ee3524', '#14121a', '#ffd62e', '#ffffff'),
      p('#f3ebdc', '#14121a', '#17a9e1', '#ffffff'),
    ],
  },
  {
    id: 'shelf',
    name: 'The shelf',
    words: 'Spines, wallpaper, a quiet room',
    display: 'caprasimo',
    body: 'alegreya',
    pattern: 'stripes',
    as: 'spines',
    palettes: [
      p('#1f4b52', '#fdf3dc', '#ffd62e', '#fdf3dc'),
      p('#4a2f7f', '#fbeefc', '#f7892b', '#fbeefc'),
      p('#7a2536', '#ffeedd', '#ffc857', '#ffeedd'),
      p('#dfe7ee', '#1c2b5e', '#ee3524', '#ffffff'),
    ],
  },
  {
    id: 'lights',
    name: 'Lights out',
    words: 'Dark, with a torch in your hand',
    display: 'shoulders',
    body: 'grotesk',
    pattern: 'stars',
    as: 'covers',
    palettes: [
      p('#0c0f2b', '#fffbe0', '#ffd62e', '#1a2050'),
      p('#14121a', '#ffffff', '#ee3524', '#2a2733'),
      p('#08262b', '#e8fff8', '#4be3b5', '#103c43'),
      p('#2a0d2e', '#ffeaf6', '#ff5fae', '#471a4d'),
    ],
  },
  {
    id: 'sunday',
    name: 'Sunday paper',
    words: 'Columns, a masthead, news of the day',
    display: 'gloock',
    body: 'alegreya',
    pattern: 'none',
    as: 'list',
    palettes: [
      p('#e8e6de', '#1b1a18', '#c4281b', '#f6f5ef'),
      p('#f7dccb', '#2a1a14', '#1c5c8a', '#fdeee4'),
      p('#dbe6df', '#14241d', '#b3361f', '#eef4f0'),
      p('#ffffff', '#14121a', '#17a9e1', '#f4f3f6'),
    ],
  },
  {
    id: 'photocopy',
    name: 'Photocopy',
    words: 'Scissors, glue and one spot color',
    display: 'elite',
    body: 'elite',
    pattern: 'specks',
    as: 'covers',
    palettes: [
      p('#f1f1ed', '#111111', '#ff4fa0', '#ffffff'),
      p('#fff04a', '#111111', '#ff5a36', '#ffffff'),
      p('#b9efd2', '#111111', '#5b3fa0', '#ffffff'),
      p('#ffc6dc', '#111111', '#0a7c86', '#ffffff'),
    ],
  },
  {
    id: 'splash',
    name: 'Splash page',
    words: 'One picture, as big as it goes',
    display: 'bowlby',
    body: 'grotesk',
    pattern: 'rays',
    as: 'covers',
    palettes: [
      p('#ee3524', '#ffffff', '#ffd62e', '#14121a'),
      p('#1c2b5e', '#ffffff', '#ffd62e', '#14121a'),
      p('#e5247f', '#ffffff', '#ffe95c', '#14121a'),
      p('#14121a', '#ffffff', '#17a9e1', '#2a2733'),
    ],
  },
  {
    id: 'scroll',
    name: 'Long scroll',
    words: 'The newest comic, straight down',
    display: 'londrina',
    body: 'grotesk',
    pattern: 'none',
    as: 'covers',
    palettes: [
      p('#ffffff', '#14121a', '#e5247f', '#f4f2f7'),
      p('#14121a', '#ffffff', '#3ddc84', '#24212e'),
      p('#fff1f6', '#3a1030', '#e5247f', '#ffffff'),
      p('#eaf6fd', '#0f2c46', '#17a9e1', '#ffffff'),
    ],
  },
  {
    id: 'cube',
    name: 'White cube',
    words: 'Frames, labels, a lot of wall',
    display: 'grotesk',
    body: 'grotesk',
    pattern: 'none',
    as: 'covers',
    palettes: [
      p('#fafafa', '#1a1a1d', '#ee3524', '#ffffff'),
      p('#d9d8d3', '#1a1a1d', '#1a1a1d', '#f2f1ec'),
      p('#1c1c20', '#f1f1f3', '#ffd62e', '#2b2b31'),
      p('#dbe5ea', '#13242c', '#ee3524', '#f3f7f9'),
    ],
  },
]
export const PATTERNS: { id: Pattern; name: string }[] = [
  { id: 'none', name: 'Plain' },
  { id: 'dots', name: 'Dots' },
  { id: 'stripes', name: 'Stripes' },
  { id: 'rays', name: 'Rays' },
  { id: 'grid', name: 'Grid' },
  { id: 'stars', name: 'Stars' },
  { id: 'specks', name: 'Specks' },
]
export const design = (id?: string) => DESIGNS.find((d) => d.id === id) ?? DESIGNS[0]

export type Laid = { design: Design; colors: Palette; display: string; body: string; pattern: Pattern; blocks: Block[] }
/** A page as it will be shown: what its owner chose, and the design’s own choice for the rest. */
export function lay(s: Site): Laid {
  const d = design(s.design),
    c = s.colors ?? {},
    usual = d.palettes[0]
  return {
    design: d,
    colors: {
      back: hex(c.back, usual.back),
      ink: hex(c.ink, usual.ink),
      accent: hex(c.accent, usual.accent),
      paper: hex(c.paper, usual.paper),
    },
    display: FONTS[s.fonts?.display ?? ''] ? s.fonts!.display! : d.display,
    body: BODY[s.fonts?.body ?? ''] ? s.fonts!.body! : d.body,
    pattern: PATTERNS.some((x) => x.id === s.pattern) ? (s.pattern as Pattern) : d.pattern,
    blocks: s.blocks ?? BLOCKS,
  }
}
export const BLOCKS: Block[] = [
  { id: 'first', kind: 'feature' },
  { id: 'all', kind: 'books', title: '' },
]
