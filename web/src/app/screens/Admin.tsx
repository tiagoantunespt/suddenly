import { AnimatePresence, motion } from 'motion/react'
import { type ReactNode, useEffect, useMemo, useRef, useState } from 'react'
import { Link } from 'wouter'
import { get, Trouble, words } from '../../lib/api'
import { Icon, type IconName } from '../../ui/icons'
import { Button, Choice, cx, Input, Loading, Tabs } from '../../ui/kit'
import { Trend } from '../../ui/Trend'
import '../../styles/admin.css'
import { Top } from '../Shell'
import { load, plural, when } from '../store'
import { COLS, cities, country, HIGH, land, WIDE } from '../world'

export type Metric = { now: number; before: number; each: number[]; was: number[] }
export type Count = { name: string; n: number }
type Overview = {
  days: number
  step: number
  start: string
  metrics: Record<string, Metric>
  pages: { area: Area; name: string | null; address: string | null; n: number; views: number }[]
  sources: (Count & { downloads: number })[]
  places: Count[]
  systems: Count[]
  browsers: Count[]
  ai: {
    models: { kind: string; model: string; n: number; cost: number; free: number; free_cost: number }[]
    artists: { name: string | null; handle: string | null; pictures: number; scripts: number; cost: number }[]
    trouble: { kind: string; code: string; n: number }[]
    busy: number
    on: boolean
  }
  money: {
    currency: string
    month: number
    people: number
    new: number
    ending: number
    late: number
    frozen: number
    plans: { id: string; name: string; people: number; month: number }[]
    on: boolean
  }
  newcomers: { joined: number; page: number; mac: number; comic: number; drew: number; paid: number }
  people: {
    name: string | null
    handle: string | null
    joined: string
    seen: string | null
    comics: number
    plan: string | null
  }[]
  weeks: { week: string; people: number; back: number[] }[]
  reports: { address: string; reason: string; words: string | null; at: string }[]
  totals: {
    people: number
    comics: number
    pictures: number
    picture_bytes: number
    database_bytes: number
    counting_since: string | null
  }
  up: number
}
export type Seen = { visitors: number; views: number; readers: number | null; finished: number | null }
export type PageRow = Seen & {
  area: 'page' | 'book'
  name: string | null
  maker: string
  handle: string
  address: string | null
}
type PersonRow = Seen & { name: string; handle: string; comics: number }
type Area = 'landing' | 'page' | 'book' | 'app' | 'blog'
type Guest = {
  area: Area
  screen: string | null
  name: string
  address: string | null
  place: string | null
  system: string
  seconds: number
  you: boolean
}
type News = { at: string; what: string; who: string | null; about: string | null }
type Live = { here: Guest[]; minutes: number[]; news: News[] }

export const count = (n: number, short?: boolean) =>
  n.toLocaleString(
    'en',
    short || n >= 100_000 ? { notation: 'compact', maximumFractionDigits: 1 } : { maximumFractionDigits: 0 },
  )
export const money = (currency: string) => (n: number, short?: boolean) =>
  n.toLocaleString('en', {
    style: 'currency',
    currency,
    ...(short && n >= 1000
      ? { notation: 'compact' as const }
      : { minimumFractionDigits: n && (n < 100 || n % 1) ? 2 : 0, maximumFractionDigits: 2 }),
  })
const share = (a: number, b: number) => `${b ? Math.round((a / b) * 100) : 0}%`
const size = (b: number) =>
  b < 1e6
    ? `${Math.round(b / 1e3)} KB`
    : b < 1e9
      ? `${(b / 1e6).toFixed(b < 1e7 ? 1 : 0)} MB`
      : `${(b / 1e9).toFixed(1)} GB`
const lasting = (s: number) =>
  s < 60
    ? 'just came'
    : s < 3600
      ? `${Math.floor(s / 60)} min`
      : s < 172800
        ? plural(Math.floor(s / 3600), 'hour')
        : plural(Math.floor(s / 86400), 'day')
export const ago = (iso: string) => {
  const s = (Date.now() - +new Date(iso)) / 1000
  return s < 60 ? 'just now' : s < 86400 ? `${lasting(s)} ago` : when(iso)
}
const near = (zone: string | null) => {
  const c = zone && cities.get(zone)
  return c ? `${c.name}, ${country(c.country)}` : null
}

/** Asks again now and then, for as long as somebody is looking. What was there stays until the new numbers are in. */
export function useAsked<T>(path: string, every: number) {
  const [got, set] = useState<{ path: string; value: T } | null>(null),
    [trouble, setTrouble] = useState('')
  useEffect(() => {
    let off = false,
      timer = 0
    const ask = async () => {
      clearTimeout(timer)
      if (!document.hidden) {
        try {
          const value = await get<T>(path)
          if (off) return
          set({ path, value })
          setTrouble('')
        } catch (e) {
          if (off) return
          if (e instanceof Trouble && (e.status === 404 || e.status === 401) && e.code !== 'nobody')
            return void load('me')
          setTrouble(words(e))
        }
      }
      timer = window.setTimeout(ask, every)
    }
    const back = () => {
      if (!document.hidden) ask()
    }
    ask()
    document.addEventListener('visibilitychange', back)
    return () => {
      off = true
      clearTimeout(timer)
      document.removeEventListener('visibilitychange', back)
    }
  }, [path])
  return { value: got?.value, late: !!got && got.path !== path, trouble }
}

export const PERIODS = [
  { id: 1, name: '24 h', title: 'The last 24 hours' },
  { id: 7, name: '7 d', title: 'The last 7 days' },
  { id: 30, name: '30 d', title: 'The last 30 days' },
  { id: 90, name: '90 d', title: 'The last 90 days' },
]
export const kept = () => {
  const n = Number(new URLSearchParams(location.search).get('days'))
  return PERIODS.some((p) => p.id === n) ? n : 30
}

export const remember = (d: number) => history.replaceState(history.state, '', `?days=${d}`)
/** Where everything about one person is, for the same time. */
export const about = (handle: string, days: number) => `/admin/${handle}?days=${days}`

export default function Admin() {
  const [days, set] = useState(kept),
    live = useAsked<Live>('/api/admin/live', 5000),
    all = useAsked<Overview>(`/api/admin/overview?days=${days}`, 60_000),
    o = all.value
  const pick = (d: number) => {
    set(d)
    remember(d)
  }
  return (
    <div className="admin">
      <Top trail={<b>Admin</b>}>
        <Choice options={PERIODS} value={days} onChange={pick} label="Time to look at" size="s" />
      </Top>
      {(live.trouble || all.trouble) && (
        <p className="oops" role="alert">
          {live.trouble || all.trouble} Trying again.
        </p>
      )}
      <Now live={live.value} places={o?.places ?? []} days={o?.days ?? days} />
      {!o ? (
        <Loading label="Adding things up" />
      ) : (
        <div className={cx('told', all.late && 'late')} aria-busy={all.late}>
          <section>
            <header>
              <h2>{o.days === 1 ? 'The last 24 hours' : `The last ${o.days} days`}</h2>
              <p>Compared with the {o.days === 1 ? 'day' : `${o.days} days`} before, up to the same hour.</p>
            </header>
            <Metrics
              o={o}
              currency={o.money.currency}
              what={[
                ['visitors', 'Visitors'],
                ['views', 'Views'],
                ['downloads', 'App downloads'],
                ['accounts', 'New accounts'],
                ['active', 'Active people'],
                ['comics', 'Comics put online'],
              ]}
            />
            <div className="three">
              <Ranked
                title="Where they looked"
                rows={o.pages.map((p) => ({
                  name:
                    p.area === 'landing'
                      ? 'The front page'
                      : p.area === 'blog'
                        ? p.name
                          ? `Blog: ${p.name}`
                          : 'The blog'
                        : (p.name ?? (p.area === 'book' ? 'A comic that isn’t public' : 'A page that is gone')),
                  n: p.n,
                  href: p.address,
                  icon:
                    p.area === 'book' ? ('shelf' as const) : p.area === 'page' ? ('page' as const) : ('home' as const),
                }))}
              />
              <Ranked
                title="Where they came from"
                more="Downloads"
                rows={o.sources.map((s) => ({
                  name: s.name === 'direct' ? 'Straight here, or unknown' : s.name,
                  n: s.n,
                  more: s.downloads,
                }))}
              />
              <Who o={o} />
            </div>
          </section>
          <Made days={days} />
          <Drawing o={o} />
          <section className="halves">
            <Money o={o} />
            <Journey o={o} />
          </section>
          <Weeks o={o} />
          <section className="halves">
            <People o={o} />
            <Feed news={live.value?.news} />
          </section>
          {o.reports.length > 0 && <Reports o={o} />}
          <Foot o={o} />
        </div>
      )}
    </div>
  )
}

// MARK: Right now

const DOING: Record<string, string> = {
  home: 'At home in the web app',
  shelf: 'Looking at their shelf',
  books: 'Dressing a comic',
  page: 'Designing their page',
  agents: 'Connecting an agent',
  plan: 'Looking at the plans',
  settings: 'In their settings',
  signin: 'Signing in',
  connect: 'Connecting a Mac',
}
const doing = (g: Guest) =>
  g.area === 'landing'
    ? 'On the front page'
    : g.area === 'blog'
      ? g.name
        ? `Reading “${g.name}” on the blog`
        : 'Choosing something to read on the blog'
      : g.area === 'page'
        ? `On ${g.name}’s page`
        : g.area === 'book'
          ? g.name
            ? `At “${g.name}”`
            : 'At a comic that isn’t public'
          : (DOING[g.screen ?? ''] ?? 'In the web app')

function Now({ live, places, days }: { live?: Live; places: Count[]; days: number }) {
  const here = live?.here ?? [],
    dots = useMemo(land, []),
    [at, point] = useState<string | null>(null)
  const spots = useMemo(() => {
      const all = new Map<string, { n: number; now: number }>()
      for (const p of places) if (cities.has(p.name)) all.set(p.name, { n: p.n, now: 0 })
      for (const g of here)
        if (g.place && cities.has(g.place)) {
          const s = all.get(g.place) ?? { n: 0, now: 0 }
          s.now++
          all.set(g.place, s)
        }
      // Those lit up go on top.
      return [...all]
        .map(([zone, s]) => ({ zone, ...s, ...cities.get(zone)! }))
        .sort((a, b) => a.now - b.now || b.n - a.n)
    }, [places, here]),
    most = Math.max(1, ...places.map((p) => p.n)),
    hot = spots.find((s) => s.zone === at)
  return (
    <section className="now" aria-label="Right now">
      <div className="map">
        <svg viewBox={`-1 0 ${WIDE + 2} ${HIGH}`} aria-hidden="true">
          <path d={dots} className="land" />
          {spots.map((s) => (
            <g key={s.zone} transform={`translate(${s.x} ${s.y})`} className={cx(s.now > 0 && 'lit')}>
              {s.n > 0 && <circle r={0.7 + 1.9 * Math.sqrt(s.n / most)} className="past" />}
              {s.now > 0 && (
                <>
                  <circle r="1" className="ring" />
                  <circle r={0.85 + 0.25 * Math.min(6, s.now - 1)} className="lamp" />
                </>
              )}
              <circle
                r="2.6"
                fill="transparent"
                onPointerEnter={() => point(s.zone)}
                onPointerLeave={() => point(null)}
              />
            </g>
          ))}
        </svg>
        {hot && (
          <div
            className="tip"
            style={{
              left: `${((hot.x + 1) / (WIDE + 2)) * 100}%`,
              top: `${(hot.y / HIGH) * 100}%`,
              translate: `${hot.x > COLS * 0.75 ? '-90%' : '-50%'} calc(-100% - 12px)`,
            }}
          >
            <b>
              {hot.name}, {country(hot.country)}
            </b>
            {hot.now > 0 && <span>{hot.now} here now</span>}
            {hot.n > 0 && (
              <span>
                {plural(hot.n, 'visitor')} in {days === 1 ? '24 hours' : `${days} days`}
              </span>
            )}
          </div>
        )}
        <div className="many">
          <h2>Right now</h2>
          <p aria-live="polite">
            <AnimatePresence mode="popLayout" initial={false}>
              <motion.b
                key={live ? here.length : '-'}
                initial={{ scale: 1.5, opacity: 0, rotate: -6 }}
                animate={{ scale: 1, opacity: 1, rotate: 0 }}
                exit={{ opacity: 0, transition: { duration: 0.08 } }}
                transition={{ type: 'spring', bounce: 0.3, duration: 0.45 }}
              >
                {live ? count(here.length, true) : '…'}
              </motion.b>
            </AnimatePresence>
            <span>{here.length === 1 ? 'person here' : 'people here'}</span>
          </p>
        </div>
        <p className="key">
          <span>
            <i className="lamp" />
            Here now
          </span>
          <span>
            <i />
            {days === 1 ? 'Last 24 hours' : `Last ${days} days`}
          </span>
        </p>
      </div>
      <div className="side">
        {here.length ? (
          <ul className="guests">
            <AnimatePresence initial={false}>
              {here.slice(0, 40).map((g, i) => (
                <motion.li
                  key={`${g.area}${g.screen}${g.address}${g.place}${g.system}${here.slice(0, i).filter((x) => x.place === g.place && x.address === g.address && x.screen === g.screen && x.system === g.system).length}`}
                  layout="position"
                  initial={{ opacity: 0, x: 16 }}
                  animate={{ opacity: 1, x: 0 }}
                  exit={{ opacity: 0, transition: { duration: 0.12 } }}
                  transition={{ duration: 0.3, ease: [0.16, 1, 0.3, 1] }}
                >
                  <span>
                    <b>
                      {g.address ? (
                        <a href={g.address} target="_blank" rel="noreferrer">
                          {doing(g)}
                        </a>
                      ) : (
                        doing(g)
                      )}
                    </b>
                    <small>{[near(g.place), g.system].filter(Boolean).join(', on ')}</small>
                  </span>
                  <small>{g.you ? 'You' : lasting(g.seconds)}</small>
                </motion.li>
              ))}
            </AnimatePresence>
          </ul>
        ) : (
          <p className="calm">
            {live ? 'A calm sea. Whoever opens the front page, a comic or the web app shows up here.' : ''}
          </p>
        )}
        <Minutes each={live?.minutes ?? Array(30).fill(0)} />
      </div>
    </section>
  )
}

function Minutes({ each }: { each: number[] }) {
  const [at, point] = useState<number | null>(null),
    most = Math.max(4, ...each),
    sum = each.reduce((a, b) => a + b, 0)
  return (
    <div className="minutes" onPointerLeave={() => point(null)}>
      <p>
        <span>
          {at === null
            ? 'Views in the last 30 minutes'
            : at === 29
              ? 'This minute'
              : plural(29 - at, 'minute') + ' ago'}
        </span>
        <b>{at === null ? sum : each[at]}</b>
      </p>
      <div role="img" aria-label={`${sum} views in the last 30 minutes`}>
        {each.map((v, i) => (
          <i key={i} className={cx(i === at && 'at')} onPointerEnter={() => point(i)}>
            <b style={{ transform: `scaleY(${v ? Math.max(0.06, v / most) : 0})` }} />
          </i>
        ))}
      </div>
    </div>
  )
}

// MARK: The time before now

/** Headline numbers that are also the way to choose what the chart shows. */
export function Metrics({
  o,
  what,
  currency,
}: {
  o: Pick<Overview, 'metrics' | 'start' | 'step'>
  what: [string, string][]
  currency: string
}) {
  const [picked, pick] = useState(what[0][0]),
    on = what.some((w) => w[0] === picked) ? picked : what[0][0],
    cash = money(currency),
    say = (k: string) => (k === 'cost' ? cash : count),
    m = o.metrics[on]
  return (
    <div className="metrics">
      <div className="heads" role="group" aria-label="What the chart shows" style={{ '--n': what.length } as object}>
        {what.map(([k, name]) => {
          const { now, before } = o.metrics[k],
            d = before ? (now - before) / before : 0,
            way = !before || Math.abs(d) < 0.005 ? '' : d > 0 ? 'up' : 'down'
          return (
            <button key={k} type="button" aria-pressed={k === on} onClick={() => pick(k)}>
              <span>{name}</span>
              <b>{say(k)(now)}</b>
              <small className={cx(!['cost', 'pictures', 'scripts'].includes(k) && way)}>
                {before ? (
                  <>
                    {way && <Icon name={way} size={13} />}
                    {way ? `${count(Math.max(1, Math.abs(d) * 100))}%` : 'The same'}
                    <em className="away">
                      {way === 'up' ? ' more than before' : way === 'down' ? ' less than before' : ''}
                    </em>
                  </>
                ) : now ? (
                  'None before'
                ) : (
                  'Nothing yet'
                )}
              </small>
            </button>
          )
        })}
      </div>
      <Trend
        each={m.each}
        was={m.was}
        start={o.start}
        step={o.step}
        name={what.find((w) => w[0] === on)![1]}
        say={say(on)}
      />
    </div>
  )
}

type Row = {
  name: string
  small?: string
  n: number
  more?: number
  href?: string | null
  to?: string | null
  icon?: IconName
}
export function List({
  rows,
  say = count,
  none = 'Nothing yet in this time.',
}: {
  rows: Row[]
  say?: (n: number) => string
  none?: string
}) {
  const most = Math.max(...rows.map((r) => r.n), 1e-9)
  if (!rows.length) return <p className="none">{none}</p>
  return (
    <ol className="ranked">
      {rows.map((r, i) => (
        <li key={`${r.name} ${r.href ?? r.to ?? i}`}>
          <i style={{ transform: `scaleX(${r.n / most})` }} />
          {r.icon && <Icon name={r.icon} size={16} />}
          <span>
            {r.href ? (
              <a href={r.href} target="_blank" rel="noreferrer">
                {r.name}
              </a>
            ) : r.to ? (
              <Link href={r.to}>{r.name}</Link>
            ) : (
              r.name
            )}
            {r.small && <small>{r.small}</small>}
          </span>
          <b>{say(r.n)}</b>
          {r.more !== undefined && <b className="second">{say(r.more)}</b>}
        </li>
      ))}
    </ol>
  )
}
export const Ranked = ({
  title,
  head = 'Visitors',
  more,
  ...p
}: {
  title: string
  head?: string
  /** What the second number of each row counts. */
  more?: string
  rows: Row[]
  none?: string
}) => (
  <div>
    <header className="over-list">
      <h3>{title}</h3>
      <span>{head}</span>
      {more && <span className="second">{more}</span>}
    </header>
    <List {...p} />
  </div>
)

export function Who({ o }: { o: Pick<Overview, 'places' | 'systems' | 'browsers'> }) {
  const [tab, set] = useState<'places' | 'systems' | 'browsers'>('places')
  const places = useMemo(() => {
    const all = new Map<string, number>()
    for (const p of o.places) {
      const c = cities.get(p.name),
        k = c ? country(c.country) : p.name
      all.set(k, (all.get(k) ?? 0) + p.n)
    }
    return [...all]
      .map(([name, n]) => ({ name, n }))
      .sort((a, b) => b.n - a.n)
      .slice(0, 8)
  }, [o.places])
  return (
    <div>
      <header className="over-list">
        <Tabs
          label="Who they are"
          value={tab}
          onChange={set}
          tabs={[
            { id: 'places', name: 'Countries' },
            { id: 'systems', name: 'Devices' },
            { id: 'browsers', name: 'Browsers' },
          ]}
        />
        <span>Visitors</span>
      </header>
      <List rows={tab === 'places' ? places : o[tab]} />
    </div>
  )
}

// MARK: What people made

type Sort = keyof Seen
const COLUMNS: [Sort, string][] = [
  ['visitors', 'Visitors'],
  ['views', 'Views'],
  ['readers', 'Readers'],
  ['finished', 'To the end'],
]
/** Numbers in columns. A press on a heading puts the most of it first, if there is somebody to do that. */
export function Table<T extends Seen>({
  rows,
  sort,
  onSort,
  first,
  last,
  lead,
}: {
  rows: T[]
  sort: Sort
  onSort?: (s: Sort) => void
  first: string
  last?: [string, (r: T) => ReactNode]
  lead: (r: T) => ReactNode
}) {
  const most = Math.max(1, ...rows.map((r) => r[sort] ?? 0))
  return (
    <div className="scroll">
      <table className="made">
        <thead>
          <tr>
            <th>{first}</th>
            {COLUMNS.map(([k, name]) => (
              <th key={k} aria-sort={k === sort ? 'descending' : undefined}>
                {onSort ? (
                  <button type="button" onClick={() => onSort(k)}>
                    {name}
                    {k === sort && <Icon name="down" size={13} />}
                  </button>
                ) : (
                  name
                )}
              </th>
            ))}
            {last && <th>{last[0]}</th>}
          </tr>
        </thead>
        <tbody>
          {rows.map((r, i) => (
            <tr key={i}>
              <td>
                <i style={{ transform: `scaleX(${(r[sort] ?? 0) / most})` }} />
                {lead(r)}
              </td>
              {COLUMNS.map(([k]) => (
                <td key={k} className={cx(k === sort && 'on')}>
                  {r[k] === null ? '' : count(r[k])}
                  {k === 'finished' && !!r.readers && <small>{share(r.finished ?? 0, r.readers)}</small>}
                </td>
              ))}
              {last && <td>{last[1](r)}</td>}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  )
}

function Made({ days }: { days: number }) {
  const [by, setBy] = useState<'person' | 'page'>('person'),
    [sort, setSort] = useState<Sort>('views'),
    [text, type] = useState(''),
    [q, look] = useState(''),
    [all, more] = useState(false)
  useEffect(() => {
    const t = window.setTimeout(() => look(text.trim()), 250)
    return () => clearTimeout(t)
  }, [text])
  const got = useAsked<{ rows: (PersonRow | PageRow)[]; of: number; by?: string }>(
      `/api/admin/pages?${new URLSearchParams({ days: String(days), by, sort, q })}`,
      60_000,
    ),
    found = got.value?.rows ?? [],
    rows = all || q ? found : found.slice(0, 10)
  // Until the other list is in, the one on screen decides how it is shown.
  const people = !found.length ? by === 'person' : !('area' in found[0])
  return (
    <section>
      <header>
        <h2>Pages and comics people made</h2>
        <p>
          Who gets the most visits. Press a name for everything about that person. Comics that aren’t public count for
          whoever made them, but are never named.
        </p>
      </header>
      <div className="picks">
        <Choice
          options={[
            { id: 'person', name: 'By person' },
            { id: 'page', name: 'By page' },
          ]}
          value={by}
          onChange={(b) => {
            setBy(b)
            more(false)
          }}
          label="Put together"
        />
        <label className="with">
          <span>
            <Icon name="search" size={17} />
          </span>
          <Input
            type="search"
            value={text}
            placeholder={by === 'person' ? 'Find somebody' : 'Find a page or a comic'}
            aria-label={by === 'person' ? 'Find somebody' : 'Find a page or a comic'}
            onChange={(e) => type(e.target.value)}
          />
        </label>
      </div>
      {got.trouble && (
        <p className="none" role="alert">
          {got.trouble}
        </p>
      )}
      {!got.value ? (
        <Loading />
      ) : !rows.length ? (
        <p className="none">
          {q ? `Nobody and nothing is called “${q}”.` : 'Nobody visited a page or a comic in this time.'}
        </p>
      ) : (
        <div className={cx('told', got.late && 'late')}>
          {people ? (
            <Table
              rows={rows as PersonRow[]}
              sort={sort}
              onSort={setSort}
              first="Person"
              last={['Public comics', (r) => count(r.comics)]}
              lead={(r) => (
                <>
                  <b>
                    <Link href={about(r.handle, days)}>{r.name}</Link>
                  </b>
                  <small>@{r.handle}</small>
                </>
              )}
            />
          ) : (
            <Table
              rows={rows as PageRow[]}
              sort={sort}
              onSort={setSort}
              first="Page or comic"
              lead={(r) => (
                <>
                  <b>
                    <a href={r.address!} target="_blank" rel="noreferrer">
                      {r.name}
                    </a>
                  </b>
                  <small>
                    {r.area === 'page' ? 'Personal page' : 'Comic'} of{' '}
                    <Link href={about(r.handle, days)}>{r.area === 'page' ? `@${r.handle}` : r.maker}</Link>
                  </small>
                </>
              )}
            />
          )}
          {!all && !q && found.length > 10 && (
            <p className="rest">
              <Button size="s" onClick={() => more(true)}>
                {got.value.of > found.length
                  ? `Show the first ${found.length} of ${count(got.value.of)}`
                  : `Show all ${found.length}`}
              </Button>
            </p>
          )}
        </div>
      )}
    </section>
  )
}

// MARK: AI

const FAILED: Record<string, string> = {
  used_up: 'Out of pictures or scripts',
  busy: 'Too many at once',
  ai_away: 'The model was away',
  ai_garbled: 'The answer made no sense',
  refused: 'The model refused',
  too_big: 'Too much to read',
  not_set_up: 'No key on this server',
}
function Drawing({ o }: { o: Overview }) {
  const cash = money(o.money.currency),
    { models, artists, busy } = o.ai,
    spent = models.reduce((a, m) => a + m.cost, 0),
    free = models.reduce((a, m) => a + m.free_cost, 0)
  const failed = useMemo(() => {
    const all = new Map<string, number>()
    for (const t of o.ai.trouble) all.set(t.code, (all.get(t.code) ?? 0) + t.n)
    return [...all].map(([code, n]) => ({ name: FAILED[code] ?? code, n })).sort((a, b) => b.n - a.n)
  }, [o.ai.trouble])
  return (
    <section>
      <header>
        <h2>What the AI did</h2>
        <p>
          {!o.ai.on
            ? 'There is no OpenRouter key on this server, so it can’t draw.'
            : busy
              ? `${plural(busy, 'thing')} being made right now.`
              : spent > 0
                ? `${cash(free)} of the cost was for people on the free plan.`
                : 'What pictures and scripts cost us at OpenRouter.'}
        </p>
      </header>
      <Metrics
        o={o}
        currency={o.money.currency}
        what={[
          ['cost', 'Cost'],
          ['pictures', 'Pictures'],
          ['scripts', 'Scripts'],
        ]}
      />
      <div className="three">
        <div className="wide">
          <header className="over-list">
            <h3>Models</h3>
          </header>
          {models.length ? (
            <div className="scroll">
              <table>
                <thead>
                  <tr>
                    <th>Model</th>
                    <th>Made</th>
                    <th>Each</th>
                    <th>Cost</th>
                  </tr>
                </thead>
                <tbody>
                  {models.map((m) => (
                    <tr key={m.kind + m.model}>
                      <td>
                        <b>{m.model.split('/').at(-1)}</b>
                        <small>
                          {m.kind === 'picture' ? 'Pictures' : 'Scripts'}, {count(m.free)} of them free
                        </small>
                      </td>
                      <td>{count(m.n)}</td>
                      <td>
                        {(m.cost / m.n).toLocaleString('en', {
                          style: 'currency',
                          currency: o.money.currency,
                          maximumFractionDigits: 3,
                        })}
                      </td>
                      <td>{cash(m.cost)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          ) : (
            <p className="none">Nothing drawn or written in this time.</p>
          )}
        </div>
        <div>
          <header className="over-list">
            <h3>Who draws most</h3>
            <span>Cost</span>
          </header>
          <List
            say={cash}
            none="Nobody yet."
            rows={artists.map((a) => ({
              name: a.name ?? 'Closed accounts',
              small: [a.pictures && plural(a.pictures, 'picture'), a.scripts && plural(a.scripts, 'script')]
                .filter(Boolean)
                .join(', '),
              n: a.cost,
              to: a.handle && about(a.handle, o.days),
            }))}
          />
        </div>
        <div>
          <header className="over-list">
            <h3>What didn’t work</h3>
            <span>Times</span>
          </header>
          <List rows={failed} none="Everything worked." />
        </div>
      </div>
    </section>
  )
}

// MARK: Money and people

function Money({ o }: { o: Overview }) {
  const m = o.money,
    cash = money(m.currency),
    notes = [
      m.new && `${m.new} started in this time`,
      m.ending && `${m.ending} will stop when their month or year is over`,
      m.late && `${plural(m.late, 'payment')} didn’t go through`,
      m.frozen && `${m.frozen} paused by a dispute`,
    ].filter(Boolean) as string[]
  return (
    <div>
      <header>
        <h2>Money</h2>
        <p>
          {m.on
            ? 'What the plans bring in each month, before tax and Stripe’s fee.'
            : 'There is no Stripe key on this server, so nobody can pay.'}
        </p>
      </header>
      <p className="big">
        <b>{cash(m.month)}</b>
        <span>a month from {m.people === 1 ? '1 person' : `${count(m.people)} people`}</span>
      </p>
      <List
        say={cash}
        rows={m.plans.map((p) => ({
          name: p.name,
          small: p.people === 1 ? '1 person' : `${count(p.people)} people`,
          n: p.month,
        }))}
      />
      {notes.length > 0 && (
        <ul className="notes">
          {notes.map((n) => (
            <li key={n}>{n}</li>
          ))}
        </ul>
      )}
    </div>
  )
}

function Journey({ o }: { o: Overview }) {
  const j = o.newcomers,
    steps: [string, number][] = [
      ['Made an account', j.joined],
      ['Chose a name for their page', j.page],
      ['Connected their Mac', j.mac],
      ['Put a comic online', j.comic],
      ['Used our AI', j.drew],
      ['Pay for a plan', j.paid],
    ]
  return (
    <div>
      <header>
        <h2>How far new people got</h2>
        <p>Everybody who joined in this time, and what they have done since.</p>
      </header>
      {j.joined ? (
        <ol className="journey">
          {steps.map(([name, n]) => (
            <li key={name}>
              <span>{name}</span>
              <b>{count(n)}</b>
              <small>{share(n, j.joined)}</small>
              <i>
                <b style={{ transform: `scaleX(${n / j.joined})` }} />
              </i>
            </li>
          ))}
        </ol>
      ) : (
        <p className="none">Nobody joined in this time.</p>
      )}
    </div>
  )
}

function Weeks({ o }: { o: Overview }) {
  if (!o.weeks.length) return null
  return (
    <section>
      <header>
        <h2>Who comes back</h2>
        <p>
          Of the people who joined in one week, how many used Suddenly in the weeks after. Always the last eight weeks.
        </p>
      </header>
      <div className="scroll">
        <table className="weeks">
          <thead>
            <tr>
              <th>Week of</th>
              <th>People</th>
              {[1, 2, 3, 4, 5, 6, 7].map((i) => (
                <th key={i}>{i === 1 ? '1 week later' : i}</th>
              ))}
            </tr>
          </thead>
          <tbody>
            {o.weeks.map((w) => (
              <tr key={w.week}>
                <td>
                  {new Date(`${w.week}T12:00:00Z`).toLocaleDateString('en', {
                    day: 'numeric',
                    month: 'long',
                    timeZone: 'UTC',
                  })}
                </td>
                <td>{count(w.people)}</td>
                {[0, 1, 2, 3, 4, 5, 6].map((i) => {
                  const n = w.back[i]
                  return n === undefined ? (
                    <td key={i} />
                  ) : (
                    <td key={i} title={`${n} of ${w.people}`}>
                      <span style={{ '--k': n / w.people } as object}>{share(n, w.people)}</span>
                    </td>
                  )
                })}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </section>
  )
}

function People({ o }: { o: Overview }) {
  return (
    <div>
      <header>
        <h2>Newest people</h2>
      </header>
      <div className="scroll">
        <table>
          <thead>
            <tr>
              <th>Name</th>
              <th>Joined</th>
              <th>Last here</th>
              <th>Comics</th>
            </tr>
          </thead>
          <tbody>
            {o.people.map((p) => (
              <tr key={p.joined}>
                <td>
                  <b>{p.handle ? <Link href={about(p.handle, o.days)}>{p.name}</Link> : 'No name yet'}</b>
                  {p.plan && <em>{o.money.plans.find((x) => x.id === p.plan)?.name}</em>}
                </td>
                <td>{ago(p.joined)}</td>
                <td>{p.seen ? ago(p.seen) : 'Never'}</td>
                <td>{count(p.comics)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </div>
  )
}

const ICONS: Record<string, IconName> = {
  joined: 'spark',
  comic: 'shelf',
  picture: 'picture',
  script: 'pen',
  download: 'download',
  mac: 'mac',
  plan: 'star',
  report: 'flag',
}
function Feed({ news }: { news?: News[] }) {
  // Six pictures in a row are one line.
  const lines = useMemo(() => {
    const out: (News & { n: number })[] = []
    for (const x of news ?? []) {
      const last = out.at(-1)
      if (last && last.what === x.what && last.who === x.who && ['picture', 'script'].includes(x.what)) last.n++
      else out.push({ ...x, n: 1 })
    }
    return out.slice(0, 9)
  }, [news])
  const text = (x: News & { n: number }) => {
    const who = <b>{x.who ?? 'Somebody'}</b>
    const said: Record<string, ReactNode> = {
      joined: <>{who} joined</>,
      comic: (
        <>
          {who} put {x.about ? <b>{x.about}</b> : 'a comic'} online
        </>
      ),
      picture: (
        <>
          {who} drew {x.n === 1 ? 'a picture' : `${x.n} pictures`}
        </>
      ),
      script: (
        <>
          {who} wrote {x.n === 1 ? 'a script' : `${x.n} scripts`}
        </>
      ),
      download: <>Somebody{near(x.about) ? ` near ${cities.get(x.about!)!.name}` : ''} downloaded the app</>,
      mac: <>{who} connected a Mac</>,
      plan: <>{who} started a plan</>,
      report: <>Somebody reported a page</>,
    }
    return said[x.what]
  }
  return (
    <div>
      <header>
        <h2>Lately</h2>
      </header>
      {lines.length ? (
        <ul className="feed">
          {lines.map((x) => (
            <li key={x.at + x.what}>
              <Icon name={ICONS[x.what] ?? 'spark'} size={18} />
              <span>{text(x)}</span>
              <small>{ago(x.at)}</small>
            </li>
          ))}
        </ul>
      ) : (
        <p className="none">Nothing in the last 30 days.</p>
      )}
    </div>
  )
}

function Reports({ o }: { o: Overview }) {
  return (
    <section>
      <header>
        <h2>Reported pages</h2>
      </header>
      <ul className="feed">
        {o.reports.map((r) => (
          <li key={r.at + r.address}>
            <Icon name="flag" size={18} />
            <span>
              <b>{r.address}</b>
              <small>
                {r.reason}
                {r.words ? `: ${r.words}` : ''}
              </small>
            </span>
            <small>{ago(r.at)}</small>
          </li>
        ))}
      </ul>
    </section>
  )
}

function Foot({ o }: { o: Overview }) {
  const t = o.totals,
    since = useRef(t.counting_since).current
  return (
    <footer>
      <dl>
        {(
          [
            ['People', count(t.people)],
            ['Comics', count(t.comics)],
            ['Pictures kept', t.pictures ? `${count(t.pictures)}, ${size(t.picture_bytes)}` : 'None'],
            ['Database', size(t.database_bytes)],
            ['Running for', lasting(o.up) === 'just came' ? 'under a minute' : lasting(o.up)],
          ] as const
        ).map(([k, v]) => (
          <div key={k}>
            <dt>{k}</dt>
            <dd>{v}</dd>
          </div>
        ))}
      </dl>
      <p>
        Visits are counted without cookies,{' '}
        {since
          ? `since ${new Date(since).toLocaleDateString('en', { day: 'numeric', month: 'long', year: 'numeric' })}`
          : 'from now on'}
        . Somebody who comes back another day counts as somebody new, and people on the same network with the same
        browser count as one. Robots, your own visits and people looking at their own pages are left out. Readers are
        those who opened a comic; they were counted from the start, and by whole days. Countries come from the clock on
        the device. Days begin at midnight UTC.
      </p>
    </footer>
  )
}
