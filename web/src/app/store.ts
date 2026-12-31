import { useEffect, useSyncExternalStore } from 'react'
import { get, patch, post, Trouble, words } from '../lib/api'
import type { Device, Me, OwnBook, Plan, Site } from '../lib/types'
import { complain } from '../ui/kit'

export type SiteRow = { draft: Site; live: Site; open: boolean; published_at: string | null }
export type Numbers = { book: string | null; day: string; readers: number; finished: number }[]
type State = {
  me?: Me | null
  books?: OwnBook[]
  site?: SiteRow
  plans?: { currency: string; plans: Plan[] }
  devices?: Device[]
  numbers?: Numbers
  saving: 'no' | 'yes' | 'done'
}

let state: State = { saving: 'no' }
const ears = new Set<() => void>()
export const put = (s: Partial<State>) => {
  state = { ...state, ...s }
  ears.forEach((f) => f())
}
export const now = () => state
export const use = <K extends keyof State>(k: K): State[K] =>
  useSyncExternalStore(
    (f) => {
      ears.add(f)
      return () => ears.delete(f)
    },
    () => state[k],
  )

export const day = (back: number) => new Date(Date.now() - back * 864e5).toISOString().slice(0, 10)
const COLUMNS =
  'id,slug,title,tagline,blurb,credits,look,visibility,edition,key,position,published:published_at,updated:updated_at,pages:page_count,first:pages->0->>image,cover'

const fetchers = {
  me: async () => {
    try {
      return await get<Me>('/api/me')
    } catch (e) {
      if (e instanceof Trouble && e.status === 401) return null
      throw e
    }
  },
  books: () => get<OwnBook[]>(`/rest/books?select=${COLUMNS}&order=position,published_at.desc`),
  site: async () => (await get<SiteRow[]>('/rest/sites?select=draft,live,open,published_at'))[0],
  plans: () => get<{ currency: string; plans: Plan[] }>('/api/plans'),
  devices: () => get<Device[]>('/rest/devices?order=seen_at.desc'),
  numbers: () => get<Numbers>(`/rest/numbers?day=gte.${day(29)}&order=day`),
}
type Key = keyof typeof fetchers
const underway = new Map<Key, Promise<unknown>>()
export const load = (k: Key): Promise<unknown> => {
  if (!underway.has(k))
    underway.set(
      k,
      fetchers[k]()
        .then((v) => put({ [k]: v }))
        .catch((e) => {
          if (e instanceof Trouble && e.status === 401) put({ me: null })
          else complain(words(e))
        })
        .finally(() => underway.delete(k)),
    )
  return underway.get(k)!
}
/** The value, fetched the first time somebody needs it and again when they come back to it. */
export function useLoaded<K extends Key>(k: K): State[K] {
  useEffect(() => {
    load(k)
  }, [k])
  return use(k)
}

/** Shows a change at once and saves it a moment later. Quick changes one after another are saved together. */
const waiting = new Map<string, { change: object; timer: number }>()
export function save(path: string, change: object, show: () => void) {
  show()
  put({ saving: 'yes' })
  const w = waiting.get(path)
  if (w) clearTimeout(w.timer)
  waiting.set(path, { change: { ...w?.change, ...change }, timer: window.setTimeout(() => flush(path), 450) })
}
async function flush(path: string) {
  const w = waiting.get(path)
  if (!w) return
  waiting.delete(path)
  clearTimeout(w.timer)
  try {
    await patch(path, w.change)
    if (!waiting.size) put({ saving: 'done' })
  } catch (e) {
    put({ saving: 'no' })
    complain(words(e))
    load(path.startsWith('/rest/books') ? 'books' : 'site')
  }
}
export const settle = () => Promise.all([...waiting.keys()].map(flush))
addEventListener('pagehide', () => {
  for (const [path, w] of waiting) {
    waiting.delete(path)
    fetch(path, {
      method: 'PATCH',
      keepalive: true,
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(w.change),
    })
  }
})

type Editable = Partial<Pick<OwnBook, 'slug' | 'title' | 'tagline' | 'blurb' | 'credits' | 'look'>>
export const editBook = (id: string, change: Editable) =>
  save(`/rest/books?id=eq.${id}&select=id`, change, () =>
    put({ books: state.books?.map((b) => (b.id === id ? { ...b, ...change } : b)) }),
  )
/** Who can read a book. Saved at once, since the plan may have a say in it. */
export async function openTo(id: string, visibility: OwnBook['visibility']) {
  const show = (v: OwnBook['visibility']) =>
      put({ books: state.books?.map((b) => (b.id === id ? { ...b, visibility: v } : b)) }),
    before = state.books!.find((b) => b.id === id)!.visibility
  show(visibility)
  put({ saving: 'yes' })
  try {
    await post(`/api/books/${id}/visibility`, { visibility })
    put({ saving: 'done' })
  } catch (e) {
    show(before)
    put({ saving: 'no' })
    complain(words(e))
  }
  await load('me')
}
/** Whether one more book may be opened to others. */
export const isFull = (me: Me) => me.sharing.most !== null && me.sharing.used >= me.sharing.most
export const editSite = (draft: Site) =>
  save('/rest/sites?owner=not.is.null&select=open', { draft }, () => put({ site: { ...state.site!, draft } }))

export async function arrange(books: OwnBook[]) {
  const before = state.books
  put({ books })
  try {
    await post('/rest/rpc/arrange', { books: books.map((b) => b.id) })
  } catch (e) {
    put({ books: before })
    complain(words(e))
  }
}

/** Google sends people back with the reason in the address. Says it once, in words. */
const TROUBLE: Record<string, string> = {
  google: 'Signing in with Google didn’t work. Try again, or use the numbers we send by email.',
  'google-vouch':
    'Google can’t confirm that this address is still yours. Sign in with the numbers we send you, then connect Google in Settings.',
  'google-taken': 'That Google account already belongs to another Suddenly account.',
}
export function googleTrouble() {
  const u = new URL(location.href),
    what = u.searchParams.get('oops')
  if (!what) return ''
  u.searchParams.delete('oops')
  history.replaceState(history.state, '', u)
  return Object.hasOwn(TROUBLE, what) ? TROUBLE[what] : ''
}

export const readers = (n: Numbers | undefined, book?: string | null) =>
  (n ?? []).filter((r) => (book === undefined ? true : r.book === book)).reduce((a, r) => a + r.readers, 0)
export const address = (b: Pick<OwnBook, 'slug' | 'visibility' | 'key'>, me: Me) =>
  `${location.origin}/@${me.profile!.handle}/${b.slug}${b.visibility === 'link' ? `?k=${b.key}` : ''}`
/** Opens the Mac app. It only fills things in; nothing starts until somebody presses the button there. */
export const toMac = (what: string, q: Record<string, string> = {}) => {
  location.href = `suddenly://${what}${Object.keys(q).length ? `?${new URLSearchParams(q).toString().replaceAll('+', '%20')}` : ''}`
}
export const plural = (n: number, one: string, many = `${one}s`) => `${n.toLocaleString('en')} ${n === 1 ? one : many}`
export const when = (iso: string) => {
  const d = (Date.now() - +new Date(iso)) / 864e5
  return d < 1 / 24
    ? 'just now'
    : d < 1
      ? 'today'
      : d < 2
        ? 'yesterday'
        : d < 7
          ? `${Math.floor(d)} days ago`
          : new Date(iso).toLocaleDateString('en', {
              day: 'numeric',
              month: 'short',
              year: new Date(iso).getFullYear() === new Date().getFullYear() ? undefined : 'numeric',
            })
}
