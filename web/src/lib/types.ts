export type Visibility = 'public' | 'link' | 'private'
export type Point = [number, number]
export type Box = [number, number, number, number]
export type Letter = { image: string; box: Box; panel: number | null; kind: string; text: string }
export type Panel = { points: Point[]; box: Box; words: string }
export type Page = { w: number; h: number; image: string; art?: string | null; panels: Panel[]; letters: Letter[] }

export type Binding = 'floppy' | 'paperback' | 'hardcover' | 'zine' | 'spiral'
export type Finish = 'matte' | 'gloss' | 'worn'
export type Layout = 'page' | 'masthead' | 'poster' | 'window' | 'round' | 'cutout'
export type Look = {
  binding?: Binding
  finish?: Finish
  spine?: string
  cover?: {
    layout?: Layout
    page?: number
    panel?: number | null
    zoom?: number
    x?: number
    y?: number
    title?: string
    author?: string
    corner?: string
    font?: string
    color?: string
    ink?: string
    accent?: string
    burst?: string
    burstAt?: number
  }
}

/** The page or panel a cover is made from, as the server works it out. */
export type CoverArt = {
  w: number
  h: number
  image: string
  art: string
  page: number
  panel: number | null
  points: Point[] | null
}

/** A book as a shelf needs it. */
export type Book = {
  id: string
  slug: string
  title: string
  tagline: string
  blurb: string
  credits: string
  look: Look
  cover: CoverArt
  pages: number
  visibility: Visibility
  edition: number
  published: string
  first?: string
}
export type OwnBook = Book & { key: string; position: number; updated: string }
export type FullBook = Omit<Book, 'pages'> & { pages: Page[]; rightToLeft: boolean; key?: string | null }

export type Block =
  | { id: string; kind: 'books'; title?: string; as?: 'covers' | 'spines' | 'list'; only?: string[] }
  | { id: string; kind: 'feature'; book?: string; words?: string }
  | { id: string; kind: 'strip'; book?: string; title?: string }
  | { id: string; kind: 'words'; title?: string; text?: string }
  | { id: string; kind: 'picture'; image?: string; w?: number; h?: number; words?: string }
  | { id: string; kind: 'links'; title?: string; links?: { name: string; url: string }[] }
  | {
      id: string
      kind: 'says'
      text?: string
      who?: 'cat' | 'keeper' | 'picture'
      as?: 'speech' | 'thought' | 'shout'
      image?: string
    }
  | { id: string; kind: 'noise'; text?: string }
export type Site = {
  design?: string
  colors?: { back?: string; ink?: string; accent?: string; paper?: string }
  fonts?: { display?: string; body?: string }
  pattern?: string
  header?: { title?: string; words?: string; picture?: string; w?: number; h?: number }
  blocks?: Block[]
  css?: string
}

export type Plan = {
  id: string
  name: string
  words: string
  month: number
  year: number
  pictures: number
  scripts: number
  storage_mb: number
  credit: boolean
  published: number | null
}
export type Allowance = {
  plan: Plan
  status: string
  every: 'month' | 'year' | null
  until: string | null
  renews: string | null
  ending: boolean
  frozen: boolean
  /** Until when a plan just bought can be taken back. */
  undo: string | null
  pictures_used: number
  scripts_used: number
}
export type Me = {
  id: string
  session: string
  email: string
  password: boolean
  google: string | null
  profile: { handle: string; name: string; url: string } | null
  allowance: Allowance
  storage: { used: number; most: number }
  sharing: { used: number; most: number | null }
  drawing: boolean
  selling: boolean
  legal: boolean
  admin: boolean
}
export type Device = { id: string; kind: 'web' | 'mac'; name: string; created_at: string; seen_at: string }
export type Use = { id: string; kind: 'picture' | 'script'; source: string; model: string; created_at: string }

export type Owner = { name: string; handle: string; url: string }
export type PageData = {
  kind: 'page'
  owner: Owner
  site: Site
  books: Book[]
  credit: boolean
  legal: boolean
  mine: boolean
}
export type BookData = {
  kind: 'book' | 'embed'
  owner: Owner
  site: Site
  open: boolean
  book: FullBook
  more: Book[]
  credit: boolean
  legal: boolean
  mine: boolean
}
