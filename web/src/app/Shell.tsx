import { AnimatePresence, motion } from 'motion/react'
import {
  createContext,
  useContext,
  useEffect,
  useMemo,
  useRef,
  useState,
  type KeyboardEvent,
  type ReactNode,
} from 'react'
import { createPortal } from 'react-dom'
import { Link, useLocation } from 'wouter'
import { Book } from '../book/Book'
import { post } from '../lib/api'
import { Icon, type IconName } from '../ui/icons'
import { Button, cx, Menu, Meter } from '../ui/kit'
import { Mark } from './Mark'
import { put, use, useLoaded } from './store'

const MAIN: { to: string; name: string; icon: IconName; also?: string }[] = [
  { to: '/app', name: 'Home', icon: 'home' },
  { to: '/app/shelf', name: 'Shelf', icon: 'shelf', also: '/app/books' },
  { to: '/app/page', name: 'Your page', icon: 'page' },
  { to: '/app/agents', name: 'Agents', icon: 'agent' },
]
const LAST: typeof MAIN = [
  { to: '/app/plan', name: 'Plan', icon: 'plan' },
  { to: '/app/settings', name: 'Settings', icon: 'gear' },
]
const ADMIN: (typeof MAIN)[number] = { to: '/admin', name: 'Admin', icon: 'numbers', also: '/admin/' }

const Bar = createContext<HTMLElement | null>(null)
/** What a screen adds to the bar at the top. */
export function Top({ trail, children }: { trail?: ReactNode; children?: ReactNode }) {
  const bar = useContext(Bar)
  return (
    bar &&
    createPortal(
      <>
        <div className="trail">{trail}</div>
        <div className="tools">{children}</div>
      </>,
      bar,
    )
  )
}

export function Shell({ children }: { children: ReactNode }) {
  const [at] = useLocation(),
    [bar, setBar] = useState<HTMLElement | null>(null),
    [finding, find] = useState(false),
    [drawer, setDrawer] = useState(false)
  const me = use('me')!,
    left = me.allowance.plan.pictures - me.allowance.pictures_used
  useEffect(() => {
    const keys = (e: globalThis.KeyboardEvent) => {
      if (e.key === 'k' && (e.metaKey || e.ctrlKey)) {
        e.preventDefault()
        find((f) => !f)
      }
    }
    addEventListener('keydown', keys)
    return () => removeEventListener('keydown', keys)
  }, [])
  useEffect(() => {
    setDrawer(false)
    scrollTo(0, 0)
  }, [at])
  const nav = (n: typeof MAIN) =>
    n.map((l) => {
      const on = at === l.to || (!!l.also && at.startsWith(l.also))
      return (
        <Link key={l.to} href={l.to} className={cx('nav', on && 'on')} aria-current={on ? 'page' : undefined}>
          {on && <motion.i layoutId="nav" transition={{ type: 'spring', bounce: 0.1, duration: 0.38 }} />}
          <Icon name={l.icon} size={19} />
          <span>{l.name}</span>
        </Link>
      )
    })
  const last = me.admin ? [...LAST, ADMIN] : LAST
  return (
    <Bar.Provider value={bar}>
      <a className="skip" href="#main">
        Skip to the page
      </a>
      <aside className={cx('side-bar', drawer && 'open')}>
        <Link href="/app" className="brand">
          <Mark />
          <span>Suddenly</span>
        </Link>
        <button type="button" className="finder" onClick={() => find(true)}>
          <Icon name="search" size={17} />
          <span>Search</span>
          <kbd>⌘K</kbd>
        </button>
        <nav aria-label="Main">{nav(MAIN)}</nav>
        <Pinned />
        <nav aria-label="Account" className="last">
          {nav(last)}
        </nav>
        <Link href="/app/plan" className="left-over">
          <b>{me.allowance.plan.name}</b>
          <span>{left > 0 ? `${left} pictures left` : 'No pictures left'}</span>
          <Meter value={me.allowance.pictures_used} max={me.allowance.plan.pictures} label="Pictures used" />
        </Link>
        <Menu
          label="Account"
          up
          align="start"
          items={[
            { name: 'View your page', icon: 'out', href: me.profile!.url },
            { name: 'Settings', icon: 'gear', href: '/app/settings' },
            '-',
            {
              name: 'Sign out',
              icon: 'leave',
              onPick: async () => {
                await post('/api/auth/out').catch(() => {})
                put({ me: null, books: undefined, site: undefined })
              },
            },
          ]}
        >
          <button type="button" className="person">
            <i>{me.profile!.name.slice(0, 1).toUpperCase()}</i>
            <span>
              <b>{me.profile!.name}</b>
              <small>@{me.profile!.handle}</small>
            </span>
            <Icon name="down" size={16} />
          </button>
        </Menu>
      </aside>
      {drawer && <div className="veil" onClick={() => setDrawer(false)} />}
      <div className="stage">
        <header className="bar">
          <Button className="burger" kind="quiet" icon="panels" aria-label="Menu" onClick={() => setDrawer(true)} />
          <div className="slot" ref={setBar} />
        </header>
        <main id="main">{children}</main>
      </div>
      <AnimatePresence>{finding && <Finder close={() => find(false)} />}</AnimatePresence>
    </Bar.Provider>
  )
}

function Pinned() {
  const books = useLoaded('books')
  if (!books?.length) return <div className="pinned" />
  return (
    <div className="pinned">
      <h2>On your shelf</h2>
      {books.slice(0, 5).map((b) => (
        <Link key={b.id} href={`/app/books/${b.id}`} className="nav">
          <Book book={b} width={15} turn={0} />
          <span>{b.title}</span>
        </Link>
      ))}
    </div>
  )
}

/** Everything, by name. */
function Finder({ close }: { close: () => void }) {
  const [text, set] = useState(''),
    [i, go] = useState(0),
    [, visit] = useLocation(),
    books = use('books') ?? [],
    me = use('me')!,
    box = useRef<HTMLDivElement>(null)
  const all = useMemo(
    () => [
      ...books.map((b) => ({
        name: b.title,
        hint: 'Comic',
        book: b,
        icon: 'shelf' as IconName,
        run: () => visit(`/app/books/${b.id}`),
      })),
      ...[...MAIN, ...LAST, ...(me.admin ? [ADMIN] : [])].map((l) => ({
        name: l.name,
        hint: 'Go to',
        book: null,
        icon: l.icon,
        run: () => visit(l.to),
      })),
      {
        name: 'Look at your page as visitors do',
        hint: 'Open',
        book: null,
        icon: 'out' as IconName,
        run: () => {
          open(me.profile!.url)
        },
      },
      {
        name: 'Connect Claude, Codex or another agent',
        hint: 'Go to',
        book: null,
        icon: 'agent' as IconName,
        run: () => visit('/app/agents'),
      },
    ],
    [books],
  )
  const plain = (s: string) =>
      s
        .toLowerCase()
        .normalize('NFD')
        .replace(/[\u0300-\u036f]/g, ''),
    found = all.filter((a) => plain(a.name).includes(plain(text.trim())))
  const pick = (n: number) => {
    close()
    found[n]?.run()
  }
  const keys = (e: KeyboardEvent) => {
    if (e.key === 'Escape') close()
    if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
      e.preventDefault()
      const n = (i + (e.key === 'ArrowDown' ? 1 : -1) + found.length) % Math.max(1, found.length)
      go(n)
      box.current?.querySelectorAll('button')[n]?.scrollIntoView({ block: 'nearest' })
    }
    if (e.key === 'Enter') {
      e.preventDefault()
      pick(i)
    }
  }
  return (
    <motion.div
      className="finding"
      initial={{ opacity: 0 }}
      animate={{ opacity: 1 }}
      exit={{ opacity: 0 }}
      transition={{ duration: 0.12 }}
      onPointerDown={(e) => {
        if (e.target === e.currentTarget) close()
      }}
    >
      <motion.div
        className="found"
        role="dialog"
        aria-label="Search"
        initial={{ y: -14, scale: 0.98 }}
        animate={{ y: 0, scale: 1 }}
        transition={{ type: 'spring', bounce: 0.15, duration: 0.3 }}
        onKeyDown={keys}
      >
        <label>
          <Icon name="search" />
          <input
            autoFocus
            value={text}
            placeholder="A comic, or a place to go"
            aria-label="Search"
            onChange={(e) => {
              set(e.target.value)
              go(0)
            }}
          />
        </label>
        <div ref={box} role="listbox">
          {found.map((f, n) => (
            <button
              key={f.name + n}
              type="button"
              role="option"
              aria-selected={n === i}
              onPointerMove={() => go(n)}
              onClick={() => pick(n)}
            >
              {f.book ? <Book book={f.book} width={20} turn={0} /> : <Icon name={f.icon} size={19} />}
              <span>{f.name}</span>
              <small>{f.hint}</small>
            </button>
          ))}
          {!found.length && <p>Nothing here is called “{text}”.</p>}
        </div>
      </motion.div>
    </motion.div>
  )
}
