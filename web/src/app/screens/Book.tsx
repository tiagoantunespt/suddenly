import { type PointerEvent, type ReactNode, useEffect, useMemo, useRef, useState } from 'react'
import { Link, useLocation } from 'wouter'
import { Book, Turntable } from '../../book/Book'
import { Cover } from '../../book/Cover'
import { aim, BINDINGS, crop, dress, FINISHES, INKS, LAYOUTS, picks } from '../../book/look'
import { file, get, words } from '../../lib/api'
import { FONTS, useFont } from '../../lib/fonts'
import type { CoverArt, Layout, Look, OwnBook, Page } from '../../lib/types'
import { Days } from '../../ui/Days'
import { Icon } from '../../ui/icons'
import {
  Button,
  Choice,
  Colors,
  Copy,
  complain,
  cx,
  Field,
  Loading,
  Nothing,
  Slider,
  say,
  Tabs,
  Typed,
} from '../../ui/kit'
import { Top } from '../Shell'
import { address, editBook, isFull, load, now, openTo, plural, put, use, useLoaded } from '../store'
import { Remove, WHO } from './Shelf'

type Tab = 'cover' | 'binding' | 'details' | 'sharing' | 'numbers'
const artOf = (pages: Page[], page: number, panel: number | null): CoverArt => {
  const p = pages[page]
  return {
    w: p.w,
    h: p.h,
    image: p.image,
    art: p.art ?? p.image,
    page,
    panel,
    points: panel === null ? null : (p.panels[panel]?.points ?? null),
  }
}

export function Fonts({ value, onChange, sample }: { value: string; onChange: (id: string) => void; sample: string }) {
  useFont(...Object.keys(FONTS))
  return (
    <div className="fonts" role="radiogroup" aria-label="Lettering">
      {Object.entries(FONTS).map(([id, f]) => (
        <button
          key={id}
          type="button"
          role="radio"
          aria-checked={id === value}
          aria-label={f.name}
          title={f.name}
          onClick={() => onChange(id)}
          style={{ fontFamily: f.css, fontWeight: f.weight, textTransform: f.caps ? 'uppercase' : undefined }}
        >
          {sample
            .split(/\s+/)
            .sort((a, b) => b.length - a.length)[0]
            .slice(0, 9)}
        </button>
      ))}
    </div>
  )
}

/** One panel, out of its page, or all of a page that is read as a whole. */
function Bit({ page, panel }: { page: Page; panel: number | null }) {
  const [x, y, w, h] = panel === null ? [0, 0, 1, 1] : page.panels[panel].box
  return (
    <svg viewBox={`${x * page.w} ${y * page.h} ${w * page.w} ${h * page.h}`} preserveAspectRatio="xMidYMid slice">
      <image href={file(panel === null ? page.image : (page.art ?? page.image), 's')} width={page.w} height={page.h} />
    </svg>
  )
}

/** The whole panel with the part that shows on the cover. Drag it about. */
function Framing({
  art,
  aspect,
  zoom,
  x,
  y,
  onMove,
}: {
  art: CoverArt
  aspect: number
  zoom: number
  x: number
  y: number
  onMove: (x: number, y: number) => void
}) {
  const [a, b, w, h] = crop(art, aspect, zoom, x, y),
    pts = (
      art.points ?? [
        [0, 0],
        [1, 0],
        [1, 1],
        [0, 1],
      ]
    ).map(([u, v]) => [u * art.w, v * art.h]),
    xs = pts.map((p) => p[0]),
    ys = pts.map((p) => p[1])
  const bx = Math.min(...xs),
    by = Math.min(...ys),
    bw = Math.max(...xs) - bx,
    bh = Math.max(...ys) - by,
    at = useRef<{ px: number; py: number; x: number; y: number; k: number } | null>(null),
    svg = useRef<SVGSVGElement>(null)
  const down = (e: PointerEvent) => {
    at.current = {
      px: e.clientX,
      py: e.clientY,
      x: a + w / 2,
      y: b + h / 2,
      k: bw / svg.current!.getBoundingClientRect().width,
    }
    svg.current!.setPointerCapture(e.pointerId)
  }
  const move = (e: PointerEvent) => {
    const s = at.current
    if (!s) return
    onMove(...aim(art, aspect, s.x + (e.clientX - s.px) * s.k, s.y + (e.clientY - s.py) * s.k))
  }
  return (
    <svg
      ref={svg}
      className="framing"
      viewBox={`${bx} ${by} ${bw} ${bh}`}
      onPointerDown={down}
      onPointerMove={move}
      onPointerUp={() => (at.current = null)}
      onPointerCancel={() => (at.current = null)}
    >
      <image href={file(art.art, 'm')} width={art.w} height={art.h} />
      <path
        d={`M${bx} ${by}h${bw}v${bh}h${-bw}zM${a} ${b}v${h}h${w}v${-h}z`}
        fill="#14121a"
        fillOpacity="0.55"
        fillRule="evenodd"
      />
      <rect x={a} y={b} width={w} height={h} fill="none" stroke="#ffd62e" strokeWidth={bw * 0.012} />
    </svg>
  )
}

const Part = ({ title, children, aside }: { title: string; children: ReactNode; aside?: ReactNode }) => (
  <section className="part">
    <header>
      <h3>{title}</h3>
      {aside}
    </header>
    {children}
  </section>
)

export default function BookScreen({ id }: { id: string }) {
  const books = useLoaded('books'),
    book = books?.find((b) => b.id === id)
  if (!books) return <Loading />
  if (!book)
    return (
      <Nothing title="That book isn’t here">
        <p>It may have been taken off the web.</p>
        <Button href="/app/shelf">Back to your shelf</Button>
      </Nothing>
    )
  return <Editor book={book} />
}

function Editor({ book }: { book: OwnBook }) {
  const me = use('me')!,
    saving = use('saving'),
    numbers = useLoaded('numbers'),
    [, go] = useLocation(),
    [tab, show] = useState<Tab>('cover'),
    [turn, spin] = useState(24),
    [open, setOpen] = useState(false),
    [pages, setPages] = useState<Page[]>(),
    [which, setWhich] = useState(0),
    [gone, remove] = useState(false)
  const stage = useRef<HTMLDivElement>(null),
    [room, measure] = useState({ w: 700, h: 640 })
  useEffect(() => {
    get<{ pages: Page[] }[]>(`/rest/books?id=eq.${book.id}&select=pages`)
      .then((r) => {
        setPages(r[0].pages)
        setWhich(Math.min(book.cover.page, r[0].pages.length - 1))
      })
      .catch((e) => complain(words(e)))
  }, [book.id])
  useEffect(() => {
    const o = new ResizeObserver(([e]) => measure({ w: e.contentRect.width, h: e.contentRect.height }))
    o.observe(stage.current!)
    return () => o.disconnect()
  }, [])
  const look = useMemo(() => dress(book, me.profile!.name), [book, me]),
    width = Math.min((room.h - 190) * look.aspect, room.w * 0.52, 470),
    link = address(book, me)
  const setLook = (l: Look) => editBook(book.id, { look: l }),
    cover = (c: Partial<NonNullable<Look['cover']>>) => setLook(picks(book.look, c))
  const choose = (page: number, panel: number | null) => {
    const l = picks(book.look, {
      page,
      panel,
      zoom: undefined,
      x: undefined,
      y: undefined,
      layout: panel === null ? 'page' : book.look.cover?.layout === 'page' ? 'poster' : book.look.cover?.layout,
    })
    setLook(l)
    put({
      books: now().books!.map((b) =>
        b.id === book.id ? { ...b, look: l, cover: artOf(pages!, page, panel ?? biggest(pages![page])) } : b,
      ),
    })
  }
  const roll = () => {
    const before = book.look,
      any = <T,>(a: readonly T[]) => a[Math.floor(Math.random() * a.length)],
      color = any(INKS),
      rest = INKS.filter((c) => c !== color)
    cover({
      layout: any(LAYOUTS.filter((l) => l.id !== 'page')).id,
      font: any(Object.keys(FONTS)),
      color,
      ink: any(rest),
      accent: any(rest),
      burstAt: Math.floor(Math.random() * 4),
    })
    say('A cover nobody asked for.', () => setLook(before), 'roll')
  }
  const pose = (deg: number, o: boolean) => {
    setOpen(o)
    const from = turn,
      by = ((deg - from + 540) % 360) - 180,
      t0 = performance.now()
    const step = (t: number) => {
      const k = Math.min(1, (t - t0) / 700),
        e = 1 - (1 - k) ** 4
      spin(from + by * e)
      if (k < 1) requestAnimationFrame(step)
    }
    requestAnimationFrame(step)
  }
  const mine = (numbers ?? []).filter((n) => n.book === book.id),
    total = mine.reduce((a, n) => a + n.readers, 0),
    done = mine.reduce((a, n) => a + n.finished, 0)

  return (
    <div className="book-screen">
      <Top
        trail={
          <>
            <Link href="/app/shelf">Shelf</Link>
            <Icon name="right" size={14} />
            <b>{book.title}</b>
            <span className="saved" aria-live="polite">
              {saving === 'yes' ? 'Saving' : saving === 'done' ? 'Saved' : ''}
            </span>
          </>
        }
      >
        <Copy text={link} kind="quiet" size="s">
          Copy link
        </Copy>
        <Button size="s" kind="main" icon="play" href={link} target="_blank">
          Read it
        </Button>
      </Top>
      <div className="stand" ref={stage} style={{ '--tint': look.color } as object}>
        <Turntable turn={turn} onTurn={spin}>
          <Book book={book} author={me.profile!.name} width={width} turn={turn} open={open} whole />
        </Turntable>
        <Choice
          label="Which side"
          size="s"
          value={
            open
              ? 'open'
              : (({ 24: 'front', 74: 'spine', 200: 'back' } as Record<number, string>)[
                  Math.round(((turn % 360) + 360) % 360)
                ] ?? 'any')
          }
          onChange={(v) => pose(v === 'front' ? 24 : v === 'spine' ? 74 : v === 'back' ? 200 : 12, v === 'open')}
          options={[
            { id: 'front', name: 'Front' },
            { id: 'spine', name: 'Spine' },
            { id: 'back', name: 'Back' },
            { id: 'open', name: 'Open' },
          ]}
        />
      </div>
      <aside className="panel-of">
        <Tabs
          label="What to change"
          value={tab}
          onChange={show}
          tabs={[
            { id: 'cover', name: 'Cover' },
            { id: 'binding', name: 'Binding' },
            { id: 'details', name: 'Details' },
            { id: 'sharing', name: 'Sharing' },
            { id: 'numbers', name: 'Readers' },
          ]}
        />
        <div className="parts" role="tabpanel" key={tab}>
          {tab === 'cover' && (
            <>
              <Part
                title="Design"
                aside={
                  <Button kind="quiet" size="s" icon="turn" onClick={roll}>
                    Surprise me
                  </Button>
                }
              >
                <div className="layouts" role="radiogroup" aria-label="Cover design">
                  {LAYOUTS.map((l) => (
                    <button
                      key={l.id}
                      type="button"
                      role="radio"
                      aria-checked={look.layout === l.id}
                      onClick={() => cover({ layout: l.id as Layout })}
                    >
                      <span style={{ aspectRatio: look.aspect }}>
                        <Cover look={{ ...look, layout: l.id, burst: '' }} art={book.cover} />
                      </span>
                      {l.name}
                    </button>
                  ))}
                </div>
              </Part>
              <Part
                title="Picture"
                aside={
                  pages && pages.length > 1 ? (
                    <div className="turner">
                      <Button
                        kind="quiet"
                        size="s"
                        icon="left"
                        aria-label="Page before"
                        disabled={!which}
                        onClick={() => setWhich(which - 1)}
                      />
                      <span>
                        Page {which + 1} of {pages.length}
                      </span>
                      <Button
                        kind="quiet"
                        size="s"
                        icon="right"
                        aria-label="Page after"
                        disabled={which === pages.length - 1}
                        onClick={() => setWhich(which + 1)}
                      />
                    </div>
                  ) : undefined
                }
              >
                {pages ? (
                  <div className="bits">
                    {pages[which].panels.map((p, i) => (
                      <button
                        key={i}
                        type="button"
                        aria-pressed={look.layout !== 'page' && book.cover.page === which && book.cover.panel === i}
                        aria-label={p.words ? `Panel ${i + 1}: ${p.words}` : `Panel ${i + 1}`}
                        style={{
                          aspectRatio: Math.min(
                            2.2,
                            Math.max(0.5, (p.box[2] * pages[which].w) / (p.box[3] * pages[which].h)),
                          ),
                        }}
                        onClick={() => choose(which, i)}
                      >
                        <Bit page={pages[which]} panel={i} />
                      </button>
                    ))}
                    {!pages[which].panels.length && (
                      <button
                        type="button"
                        aria-pressed={look.layout === 'page' && book.cover.page === which}
                        aria-label="The whole page"
                        style={{ aspectRatio: pages[which].w / pages[which].h }}
                        onClick={() => choose(which, null)}
                      >
                        <Bit page={pages[which]} panel={null} />
                      </button>
                    )}
                  </div>
                ) : (
                  <Loading />
                )}
                {look.layout !== 'page' && (
                  <>
                    <Framing
                      art={book.cover}
                      aspect={shape(look.layout, look.aspect)}
                      zoom={look.zoom}
                      x={look.x}
                      y={look.y}
                      onMove={(x, y) => cover({ x, y })}
                    />
                    <Field label="Zoom" row>
                      {() => (
                        <Slider label="Zoom" min={1} max={4} value={look.zoom} onChange={(zoom) => cover({ zoom })} />
                      )}
                    </Field>
                  </>
                )}
              </Part>
              {look.layout !== 'page' && (
                <Part title="Title">
                  <Typed
                    value={look.title}
                    maxLength={120}
                    aria-label="Title on the cover"
                    onValue={(title) => cover({ title: title === book.title ? undefined : title })}
                  />
                  <Fonts value={look.font} sample={look.title} onChange={(font) => cover({ font })} />
                  <Field label="Title color">
                    {() => <Colors label="Title color" value={look.ink} onChange={(ink) => cover({ ink })} />}
                  </Field>
                  <Field label="Cover color">
                    {() => <Colors label="Cover color" value={look.color} onChange={(color) => cover({ color })} />}
                  </Field>
                  <Field label="Extra color">
                    {() => <Colors label="Extra color" value={look.accent} onChange={(accent) => cover({ accent })} />}
                  </Field>
                </Part>
              )}
              <Part title="Small print">
                <div className="pair">
                  <Field label="By">
                    {(i) => <Typed id={i} value={look.author} maxLength={60} onValue={(author) => cover({ author })} />}
                  </Field>
                  {look.layout === 'masthead' && (
                    <Field label="Corner">
                      {(i) => (
                        <Typed id={i} value={look.corner} maxLength={14} onValue={(corner) => cover({ corner })} />
                      )}
                    </Field>
                  )}
                </div>
                <Field
                  label="Shout about something"
                  hint={look.burst ? undefined : 'A star on the corner. First issue! 100% true! That sort of thing.'}
                >
                  {(i) => (
                    <Typed
                      id={i}
                      value={look.burst}
                      maxLength={40}
                      placeholder="Nothing yet"
                      onValue={(burst) => cover({ burst })}
                    />
                  )}
                </Field>
                {look.burst && (
                  <Choice
                    label="Which corner"
                    size="s"
                    value={look.burstAt}
                    onChange={(burstAt) => cover({ burstAt })}
                    options={['Top left', 'Top right', 'Bottom right', 'Bottom left'].map((name, i) => ({
                      id: i,
                      name,
                    }))}
                  />
                )}
              </Part>
            </>
          )}
          {tab === 'binding' && (
            <>
              <Part title="Kind of book">
                <div className="bindings" role="radiogroup" aria-label="Kind of book">
                  {BINDINGS.map((b) => (
                    <button
                      key={b.id}
                      type="button"
                      role="radio"
                      aria-checked={look.binding === b.id}
                      onClick={() => setLook({ ...book.look, binding: b.id })}
                    >
                      <Book
                        book={{ ...book, look: { ...book.look, binding: b.id } }}
                        author={me.profile!.name}
                        width={Math.min(52, 66 * look.aspect)}
                        turn={34}
                      />
                      <span>
                        <b>{b.name}</b>
                        {b.words}
                      </span>
                    </button>
                  ))}
                </div>
              </Part>
              <Part title="Paper">
                <Choice
                  label="Paper"
                  value={look.finish}
                  onChange={(finish) => setLook({ ...book.look, finish })}
                  options={FINISHES}
                />
              </Part>
              <Part title="Spine and back">
                <Colors
                  label="Spine color"
                  value={look.spine}
                  onChange={(spine) => {
                    setLook({ ...book.look, spine })
                    if (Math.abs(turn - 24) < 1) pose(48, false)
                  }}
                />
              </Part>
            </>
          )}
          {tab === 'details' && (
            <>
              <Part title="On your page">
                <Field label="Title">
                  {(i) => (
                    <Typed
                      id={i}
                      value={book.title}
                      maxLength={120}
                      onValue={(title) => title.trim() && editBook(book.id, { title: title.trim() })}
                    />
                  )}
                </Field>
                <Field label="In one line">
                  {(i) => (
                    <Typed
                      id={i}
                      value={book.tagline}
                      maxLength={160}
                      placeholder="A cat, a lighthouse, and a light that turns itself on."
                      onValue={(tagline) => editBook(book.id, { tagline })}
                    />
                  )}
                </Field>
                <Field label="On the back" hint="What it is about, or why you made it.">
                  {(i) => (
                    <Typed
                      area
                      id={i}
                      value={book.blurb}
                      least={5}
                      maxLength={2000}
                      onValue={(blurb) => editBook(book.id, { blurb })}
                    />
                  )}
                </Field>
                <Field label="Credits">
                  {(i) => (
                    <Typed
                      area
                      id={i}
                      value={book.credits}
                      least={2}
                      maxLength={300}
                      placeholder={`Written and drawn by ${me.profile!.name}`}
                      onValue={(credits) => editBook(book.id, { credits })}
                    />
                  )}
                </Field>
              </Part>
              <Address book={book} />
            </>
          )}
          {tab === 'sharing' && (
            <>
              <Part title="Who can read it">
                <div className="who" role="radiogroup" aria-label="Who can read it">
                  {(['public', 'link', 'private'] as const).map((v) => (
                    <button
                      key={v}
                      type="button"
                      role="radio"
                      aria-checked={book.visibility === v}
                      disabled={book.visibility === 'private' && v !== 'private' && isFull(me)}
                      onClick={() => v !== book.visibility && openTo(book.id, v)}
                    >
                      <Icon name={WHO[v].icon} />
                      <span>
                        <b>{WHO[v].name}</b>
                        {WHO[v].words}
                      </span>
                    </button>
                  ))}
                </div>
                {book.visibility === 'private' && isFull(me) && (
                  <div className="full">
                    <p>
                      On {me.allowance.plan.name}, others can read {plural(me.sharing.most!, 'comic')}. Make another one
                      private to open this one, or let them read all of them.
                    </p>
                    <Button size="s" kind="main" href="/app/plan">
                      See the plans
                    </Button>
                  </div>
                )}
              </Part>
              {book.visibility !== 'private' && (
                <>
                  <Part title="Link">
                    <div className="copyable">
                      <code>{link.replace(/^https?:\/\//, '')}</code>
                      <Copy text={link} size="s">
                        Copy
                      </Copy>
                    </div>
                    <img
                      className="link-card"
                      src={`/@${me.profile!.handle}/${book.slug}/card.png?${book.visibility === 'link' ? `k=${book.key}&` : ''}v=${encodeURIComponent(book.updated)}${saving}`}
                      width="1200"
                      height="630"
                      alt="What people see when you send the link"
                    />
                  </Part>
                  <Part title="Put it on another site">
                    <div className="copyable">
                      <code>{embed(link, look.aspect, book.title)}</code>
                      <Copy text={embed(link, look.aspect, book.title)} size="s">
                        Copy
                      </Copy>
                    </div>
                  </Part>
                </>
              )}
              <Part title="Take it off the web">
                <p className="soft">Deletes the book here. The comic on your Mac stays as it is.</p>
                <Button kind="danger" icon="bin" onClick={() => remove(true)}>
                  Delete from the web
                </Button>
              </Part>
            </>
          )}
          {tab === 'numbers' && (
            <Part title="Last 30 days">
              <p className="sum">
                {total ? (
                  <>
                    <b>{plural(total, 'reader')}</b>
                    {done > 0 && <>, {done} of them to the last panel</>}.
                  </>
                ) : (
                  'No readers yet.'
                )}
              </p>
              <Days rows={mine} />
              <p className="soft small">
                Counted without cookies. The same person on the same day counts once, and your own visits don’t.
              </p>
            </Part>
          )}
        </div>
      </aside>
      <Remove
        book={gone ? book : null}
        close={() => remove(false)}
        done={() => {
          load('books')
          load('me')
          go('/app/shelf')
        }}
      />
    </div>
  )
}

const biggest = (p: Page) =>
  p.panels.length
    ? p.panels.reduce((b, q, i) => (q.box[2] * q.box[3] > p.panels[b].box[2] * p.panels[b].box[3] ? i : b), 0)
    : null
/** The shape of the space the picture has on each design. */
const shape = (l: Layout, aspect: number) => {
  const H = 100 / aspect,
    wide = aspect > 1.05
  return l === 'poster'
    ? 100 / ((wide ? H * 0.6 : H * 0.66) + 9)
    : l === 'window'
      ? 80 / (H - (wide ? H * 0.36 : H * 0.29) - 18)
      : l === 'round'
        ? 1
        : aspect
}
const embed = (link: string, aspect: number, title: string) => {
  const u = new URL(link)
  u.pathname += '/embed'
  return `<iframe src="${u}" title="${title.replace(/[&"<>]/g, (c) => `&#${c.charCodeAt(0)};`)}" style="width:100%;aspect-ratio:${aspect > 1 ? '16/10' : '4/5'};border:0" allow="fullscreen" loading="lazy"></iframe>`
}

/** The last part of its address. Kept apart from the rest because old links stop working. */
function Address({ book }: { book: OwnBook }) {
  const me = use('me')!,
    [slug, set] = useState(book.slug),
    [busy, wait] = useState(false),
    [bad, say] = useState('')
  const change = async () => {
    wait(true)
    say('')
    try {
      const { patch } = await import('../../lib/api')
      await patch(`/rest/books?id=eq.${book.id}&select=id`, { slug })
      put({ books: now().books!.map((b) => (b.id === book.id ? { ...b, slug } : b)) })
    } catch (e) {
      say(/duplicate|unique|already/i.test(words(e)) ? 'Another of your books has that address.' : words(e))
    } finally {
      wait(false)
    }
  }
  return (
    <Part title="Address">
      <Field
        label={`${location.host}/@${me.profile!.handle}/`}
        error={bad}
        hint="Links you already sent stop working if you change it."
      >
        {(i) => (
          <div className="pair tight">
            <input
              id={i}
              className="input"
              value={slug}
              maxLength={80}
              spellCheck={false}
              onChange={(e) =>
                set(
                  e.target.value
                    .toLowerCase()
                    .replace(/[^a-z0-9]+/g, '-')
                    .replace(/^-/, ''),
                )
              }
            />
            <Button
              busy={busy}
              disabled={slug === book.slug || !/^[a-z0-9]+(-[a-z0-9]+)*$/.test(slug)}
              className={cx(slug === book.slug && 'still')}
              onClick={change}
            >
              Change
            </Button>
          </div>
        )}
      </Field>
    </Part>
  )
}
