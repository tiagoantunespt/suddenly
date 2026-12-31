import { useMemo, useRef, useState, type CSSProperties, type ReactNode } from 'react'
import { Link } from 'wouter'
import { Book } from '../../book/Book'
import { FONTS } from '../../lib/fonts'
import type { OwnBook } from '../../lib/types'
import { lay } from '../../site/designs'
import { Icon } from '../../ui/icons'
import { Button, Copy, Dialog, Menu } from '../../ui/kit'
import { Cat } from '../Cat'
import { Top } from '../Shell'
import { plural, readers, toMac, use, useLoaded, when } from '../store'

const IDEAS = [
  'My dog runs for mayor',
  'The day it rained soup',
  'Two robots, one umbrella',
  'A very quiet dragon',
  'Grandma was a spy',
  'The last biscuit',
  'A ghost afraid of people',
  'Lost sock, found kingdom',
  'First day at monster school',
  'The moon needs a new bulb',
  'A knight who sells insurance',
  'The fish that hated water',
]
const STYLES: [string, string][] = [
  ['clear', 'Clear line'],
  ['heroic', 'Bold inks'],
  ['manga', 'Manga'],
  ['storybook', 'Storybook'],
  ['noir', 'Noir'],
  ['retro', 'Vintage print'],
  ['cartoon', 'Cartoon'],
]

/** Say what happens and hand it to the Mac. The prompt is a balloon, because of course it is. */
function Prompt() {
  const [from, shuffle] = useState(0),
    [text, set] = useState(''),
    [pages, setPages] = useState(2),
    [style, setStyle] = useState('clear'),
    [sent, send] = useState(false),
    [eye, setEye] = useState<{ x: number; y: number }>(),
    area = useRef<HTMLTextAreaElement>(null)
  const pen = useMemo(() => document.createElement('canvas').getContext('2d')!, [])
  const type = (v: string) => {
    set(v)
    const a = area.current!,
      r = a.getBoundingClientRect()
    pen.font = getComputedStyle(a).font
    const w = pen.measureText(v).width
    setEye({ x: r.x + (w % r.width), y: r.y + 24 + Math.floor(w / r.width) * 26 })
  }
  const go = () => {
    if (!text.trim()) {
      area.current?.focus()
      return
    }
    toMac('make', { idea: text.trim(), pages: `${pages}`, style })
    setTimeout(() => send(true), 900)
  }
  return (
    <div className="prompt">
      <Cat awake={text.trim().length > 0} at={eye} />
      <div className="balloon">
        <label className="away" htmlFor="idea">
          What happens in your comic?
        </label>
        <textarea
          id="idea"
          ref={area}
          value={text}
          rows={2}
          maxLength={2000}
          placeholder="A bored cat finds out who turns the lighthouse on every night."
          onChange={(e) => type(e.target.value)}
          onKeyDown={(e) => {
            if (e.key === 'Enter' && (e.metaKey || e.ctrlKey)) go()
          }}
        />
        <div className="row">
          <Menu
            label="Pages"
            align="start"
            items={[1, 2, 4, 8].map((n) => ({ name: plural(n, 'page'), on: n === pages, onPick: () => setPages(n) }))}
          >
            <Button kind="quiet" size="s" icon="stack">
              {plural(pages, 'page')}
            </Button>
          </Menu>
          <Menu
            label="Drawing style"
            align="start"
            items={STYLES.map(([id, name]) => ({ name, on: id === style, onPick: () => setStyle(id) }))}
          >
            <Button kind="quiet" size="s" icon="brush">
              {STYLES.find((s) => s[0] === style)![1]}
            </Button>
          </Menu>
          <Button kind="main" className="send" onClick={go}>
            Make it on your Mac
          </Button>
        </div>
        <svg className="tail" viewBox="0 0 60 40" aria-hidden="true">
          <path
            d="M4 0c2 14-1 26-3 37C16 33 32 20 40 0"
            fill="#fff"
            stroke="#14121a"
            strokeWidth="2.500"
            strokeLinejoin="round"
          />
        </svg>
      </div>
      <div className="ideas">
        {[0, 1, 2]
          .map((k) => IDEAS[(from + k) % IDEAS.length])
          .map((i) => (
            <button
              key={i}
              type="button"
              onClick={() => {
                type(i)
                area.current?.focus()
              }}
            >
              {i}
            </button>
          ))}
        <Button
          kind="quiet"
          size="s"
          icon="turn"
          aria-label="Other ideas"
          title="Other ideas"
          onClick={() => shuffle(from + 3)}
        />
      </div>
      <Dialog open={sent} onClose={() => send(false)} title="Over to your Mac">
        <p>
          Suddenly opens with your idea filled in. You choose who writes and draws it there, and nothing starts until
          you press Make.
        </p>
        <p className="soft">
          Nothing opened? The app isn’t on this computer yet, or your browser asked first and you said no.
        </p>
        <div className="actions">
          <Copy text={text} kind="plain">
            Copy the idea
          </Copy>
          <Button kind="main" href="/">
            Get the Mac app
          </Button>
        </div>
      </Dialog>
    </div>
  )
}

const Tile = ({
  to,
  href,
  onClick,
  name,
  art,
  color,
}: {
  to?: string
  href?: string
  onClick?: () => void
  name: string
  art: ReactNode
  color: string
}) => {
  const inner = (
    <>
      <span className="art" style={{ '--c': color } as CSSProperties}>
        {art}
      </span>
      <b>{name}</b>
    </>
  )
  return to ? (
    <Link href={to} className="tile">
      {inner}
    </Link>
  ) : href ? (
    <a href={href} className="tile" target="_blank" rel="noreferrer">
      {inner}
    </a>
  ) : (
    <button type="button" className="tile" onClick={onClick}>
      {inner}
    </button>
  )
}

/** What visitors see first, small. */
export function PageCard({ books }: { books: OwnBook[] }) {
  const site = use('site'),
    me = use('me')!,
    n = useLoaded('numbers')
  if (!site) return null
  const l = lay(site.live.design ? site.live : site.draft),
    title = site.live.header?.title || site.draft.header?.title || me.profile!.name,
    seen = books.filter((b) => b.visibility === 'public'),
    count = readers(n)
  return (
    <article className="page-card">
      <Link
        href="/app/page"
        className="mini"
        aria-label="Design your page"
        style={{ background: l.colors.back, color: l.colors.ink } as CSSProperties}
      >
        <i className={`pattern ${l.pattern}`} />
        <strong
          style={{
            fontFamily: FONTS[l.display].css,
            fontWeight: FONTS[l.display].weight,
            textTransform: FONTS[l.display].caps ? 'uppercase' : undefined,
          }}
        >
          {title}
        </strong>
        <span>
          {seen.slice(0, 3).map((b, i) => (
            <Book key={b.id} book={b} width={[86, 104, 86][i]} turn={[26, 14, -14][i]} />
          ))}
        </span>
      </Link>
      <div>
        <h2>Your page</h2>
        <p>
          {count
            ? `${plural(count, 'reader')} in the last 30 days`
            : site.live.design
              ? 'Waiting for its first reader'
              : 'It works already. Now make it yours.'}
        </p>
        <div className="both">
          <Button size="s" href="/app/page" icon="brush">
            Design
          </Button>
          <Button size="s" kind="quiet" href={me.profile!.url} target="_blank" icon="out">
            View
          </Button>
        </div>
      </div>
    </article>
  )
}

export function Home() {
  const me = use('me')!,
    books = useLoaded('books'),
    devices = useLoaded('devices'),
    site = useLoaded('site')
  const mac = devices?.some((d) => d.kind === 'mac'),
    hour = new Date().getHours(),
    name = me.profile!.name,
    first = name.length < 20 ? name : name.split(' ')[0]
  const steps = [
    {
      done: !!mac,
      title: 'Get the app and connect your Mac',
      words: 'Comics are made there. It is free and works without an account too.',
      action: (
        <Button size="s" kind="yellow" href="/" target="_blank" icon="mac">
          Get Suddenly for Mac
        </Button>
      ),
      art: 'night',
    },
    {
      done: !!books?.length,
      title: 'Publish a comic',
      words: 'Open one on your Mac and choose File, then Publish.',
      action: (
        <Button size="s" onClick={() => toMac('open')} icon="out">
          Open the app
        </Button>
      ),
      art: 'lamp',
    },
    {
      done: !!site?.live.design,
      title: 'Make your page yours',
      words: 'Eight designs to start from, and everything in them can change.',
      action: (
        <Button size="s" href="/app/page" icon="brush">
          Design it
        </Button>
      ),
      art: 'door',
    },
  ]
  const starting = books && devices && site && steps.some((s) => !s.done)
  return (
    <div className="home">
      <Top trail={<b>Home</b>}>
        <Button kind="quiet" size="s" href="/" target="_blank" icon="mac">
          Mac app
        </Button>
      </Top>
      <section className="ask">
        <p className="hello">
          {hour < 5 ? 'Still up' : hour < 12 ? 'Good morning' : hour < 18 ? 'Good afternoon' : 'Good evening'}, {first}
        </p>
        <h1>What happens next?</h1>
        <Prompt />
      </section>
      <nav className="tiles" aria-label="Things to do">
        <Tile
          to="/app/page"
          name="Design your page"
          color="#17a9e1"
          art={
            <svg viewBox="0 0 96 70">
              <path d="M10 8h76v54H10z" fill="#fff" stroke="#14121a" strokeWidth="2.500" />
              <path d="M10 8h76v11H10z" fill="#ffd62e" stroke="#14121a" strokeWidth="2.500" />
              <path d="M18 28h28v26H18z" fill="#ee3524" stroke="#14121a" strokeWidth="2" />
              <path d="M54 30h24M54 38h24M54 46h15" stroke="#14121a" strokeWidth="3" strokeLinecap="round" />
            </svg>
          }
        />
        <Tile
          to={books?.[0] ? `/app/books/${books[0].id}` : '/app/shelf'}
          name="Dress a book"
          color="#ee3524"
          art={books?.[0] ? <Book book={books[0]} width={62} turn={28} /> : <Icon name="shelf" size={34} />}
        />
        <Tile
          to="/app/agents"
          name="Work with an agent"
          color="#ffd62e"
          art={<img src="/app/art/robot-sticker-360.webp" width="100" height="100" alt="" />}
        />
        <Tile
          href={me.profile!.url}
          name="See your page"
          color="#3daf4a"
          art={
            <svg viewBox="0 0 96 70">
              <path
                d="M48 14c-20 0-33 21-33 21s13 21 33 21 33-21 33-21-13-21-33-21z"
                fill="#fff"
                stroke="#14121a"
                strokeWidth="2.500"
              />
              <circle cx="48" cy="35" r="11" fill="#14121a" />
              <circle cx="44" cy="31" r="3.500" fill="#fff" />
            </svg>
          }
        />
        <Tile
          to="/app/plan"
          name="Pictures and plan"
          color="#e5247f"
          art={
            <svg viewBox="0 0 96 70">
              <path d="M34 26h28l7 10v26H27V36z" fill="#14121a" />
              <path d="M38 12h20v14H38z" fill="#ffd62e" stroke="#14121a" strokeWidth="2.500" />
              <path d="M33 42h30v12H33z" fill="#fff" />
            </svg>
          }
        />
      </nav>
      {starting && (
        <section className="steps">
          <h2>First steps</h2>
          <ol>
            {steps.map((s, i) => (
              <li key={s.title} className={s.done ? 'done' : ''}>
                <div className="pic">
                  <img src={`/app/art/${s.art}.webp`} alt="" />
                </div>
                <div className="text">
                  <h3>
                    <i>{s.done ? <Icon name="check" size={15} /> : i + 1}</i>
                    {s.title}
                  </h3>
                  <p>{s.words}</p>
                  {!s.done && s.action}
                </div>
              </li>
            ))}
          </ol>
        </section>
      )}
      {!!books?.length && (
        <section className="latest">
          <header>
            <h2>On your shelf</h2>
            <Link href="/app/shelf">See all {books.length}</Link>
          </header>
          <div className="split">
            <div className="row-of-books">
              {books.slice(0, 4).map((b) => (
                <Link key={b.id} href={`/app/books/${b.id}`} className="on-shelf">
                  <Book
                    book={b}
                    author={me.profile!.name}
                    width={Math.min(150, 204 * Math.min(1.2, Math.max(0.6, b.cover.w / b.cover.h)))}
                    className="peeks"
                    lively
                  />
                  <span>
                    <b>{b.title}</b>
                    <small>{when(b.published)}</small>
                  </span>
                </Link>
              ))}
            </div>
            <PageCard books={books} />
          </div>
        </section>
      )}
    </div>
  )
}
