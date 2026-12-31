import { Reorder, useDragControls } from 'motion/react'
import { useEffect, useRef, useState, type ReactNode } from 'react'
import { Link } from 'wouter'
import { INKS } from '../../book/look'
import { file, patch, post, words } from '../../lib/api'
import { BODY, FONTS } from '../../lib/fonts'
import type { Block, OwnBook, Site } from '../../lib/types'
import { BLOCKS, DESIGNS, lay, PATTERNS } from '../../site/designs'
import { Icon, type IconName } from '../../ui/icons'
import { Button, Choice, Colors, complain, cx, Field, Loading, Menu, say, Switch, Tabs, Typed } from '../../ui/kit'
import { Top } from '../Shell'
import { editSite, load, now, put, settle, use, useLoaded } from '../store'
import { Thumb } from '../Thumb'
import { Fonts } from './Book'

type Tab = 'design' | 'sections' | 'style' | 'details'
type Kind = Block['kind']
const KINDS: { id: Kind; name: string; words: string; icon: IconName }[] = [
  { id: 'feature', name: 'One big book', words: 'The one everybody should read first', icon: 'star' },
  { id: 'books', name: 'Books', words: 'All of them, or the ones you pick', icon: 'shelf' },
  { id: 'strip', name: 'First page', words: 'A page to read right there', icon: 'panels' },
  { id: 'words', name: 'Words', words: 'Who you are, what you draw', icon: 'type' },
  { id: 'says', name: 'Somebody talking', words: 'The cat, the keeper or you, in a balloon', icon: 'bubble' },
  { id: 'noise', name: 'Noise', words: 'KLANG, as wide as the page', icon: 'spark' },
  { id: 'picture', name: 'Picture', words: 'With a caption', icon: 'picture' },
  { id: 'links', name: 'Links', words: 'To your other places', icon: 'link' },
]
const kindOf = (k: Kind) => KINDS.find((x) => x.id === k)!
const flat = (v: unknown): string =>
  JSON.stringify(v, (_, x) =>
    x && typeof x === 'object' && !Array.isArray(x)
      ? Object.fromEntries(
          Object.entries(x)
            .filter(([, y]) => y !== undefined)
            .sort(([a], [b]) => (a < b ? -1 : 1)),
        )
      : x,
  )
const Part = ({ title, children, aside }: { title?: string; children: ReactNode; aside?: ReactNode }) => (
  <section className="part">
    {title && (
      <header>
        <h3>{title}</h3>
        {aside}
      </header>
    )}
    {children}
  </section>
)

export default function PageScreen() {
  const site = useLoaded('site'),
    books = useLoaded('books')
  return site && books ? <Designer books={books.filter((b) => b.visibility === 'public')} /> : <Loading />
}

function Designer({ books }: { books: OwnBook[] }) {
  const me = use('me')!,
    row = use('site')!,
    saving = use('saving'),
    draft = row.draft,
    l = lay(draft),
    title = draft.header?.title || me.profile!.name
  const [tab, show] = useState<Tab>('design'),
    [picked, pick] = useState(''),
    [phone, setPhone] = useState(() => innerWidth < 700),
    [busy, wait] = useState(false),
    [adding, add] = useState(false)
  const frame = useRef<HTMLIFrameElement>(null),
    stage = useRef<HTMLDivElement>(null),
    [room, measure] = useState({ w: 900, h: 700 }),
    changed = flat(row.draft) !== flat(row.live),
    url = `/@${me.profile!.handle}`
  const tell = (m: object) => frame.current?.contentWindow?.postMessage(m, location.origin)
  const change = (s: Partial<Site>) => editSite({ ...now().site!.draft, ...s }),
    blocks = draft.blocks ?? BLOCKS
  const setBlock = (id: string, b: object) =>
    change({ blocks: (now().site!.draft.blocks ?? BLOCKS).map((x) => (x.id === id ? ({ ...x, ...b } as Block) : x)) })
  useEffect(() => {
    tell({ kind: 'site', site: draft })
  }, [draft])
  useEffect(() => {
    const o = new ResizeObserver(([e]) => measure({ w: e.contentRect.width, h: e.contentRect.height }))
    o.observe(stage.current!)
    return () => o.disconnect()
  }, [])
  useEffect(() => {
    const hear = (e: MessageEvent) => {
      if (e.origin !== location.origin || e.source !== frame.current?.contentWindow) return
      if (e.data?.kind === 'ready') tell({ kind: 'site', site: now().site!.draft })
      if (e.data?.kind === 'pick') {
        show('sections')
        add(false)
        pick(e.data.id)
      }
    }
    addEventListener('message', hear)
    return () => removeEventListener('message', hear)
  }, [])
  const open = (id: string) => {
    const next = picked === id ? '' : id
    pick(next)
    if (next) tell({ kind: 'show', id: next })
  }
  const insert = (kind: Kind) => {
    const id = Math.random().toString(36).slice(2, 8),
      b = {
        id,
        kind,
        ...(kind === 'noise'
          ? { text: 'KLANG!' }
          : kind === 'says'
            ? { text: 'Read them all. I will know if you skipped one.', who: 'cat' }
            : {}),
      } as Block,
      i = blocks.findIndex((x) => x.id === picked)
    change({ blocks: i < 0 ? [...blocks, b] : [...blocks.slice(0, i + 1), b, ...blocks.slice(i + 1)] })
    add(false)
    pick(id)
    setTimeout(() => tell({ kind: 'show', id }), 120)
  }
  const drop = (b: Block) => {
    const before = blocks
    change({ blocks: blocks.filter((x) => x.id !== b.id) })
    say(`${kindOf(b.kind).name} is gone.`, () => change({ blocks: before }))
  }
  const publish = async () => {
    wait(true)
    try {
      await settle()
      await post('/rest/rpc/publish_site')
      put({ site: { ...now().site!, live: now().site!.draft, published_at: new Date().toISOString() } })
      say('Published. That is what visitors see now.')
    } catch (e) {
      complain(words(e))
    } finally {
      wait(false)
    }
  }
  const discard = async () => {
    const mine = now().site!.draft
    try {
      await settle()
      await post('/rest/rpc/discard_draft')
      await load('site')
      say('Back to what visitors see.', () => editSite(mine))
    } catch (e) {
      complain(words(e))
    }
  }
  const setOpen = async (o: boolean) => {
    put({ site: { ...now().site!, open: o } })
    try {
      await patch('/rest/sites?owner=not.is.null&select=open', { open: o })
      say(o ? 'Your page is open to everybody.' : 'Your page is put away. Only you can see it.')
    } catch (e) {
      put({ site: { ...now().site!, open: !o } })
      complain(words(e))
    }
  }
  const roll = () => {
    const any = <T,>(a: T[]) => a[Math.floor(Math.random() * a.length)],
      from = any(DESIGNS),
      { design, colors, fonts, pattern } = now().site!.draft
    change({
      design: from.id,
      colors: any(any(DESIGNS).palettes),
      fonts: { display: any(Object.keys(FONTS)), body: any(Object.keys(BODY)) },
      pattern: any(PATTERNS).id,
    })
    say('And now for something else.', () => change({ design, colors, fonts, pattern }), 'roll')
  }
  const wide = phone ? 390 : Math.max(1240, room.w),
    k = phone ? Math.min(1, (room.h - 48) / 800) : (room.w - 0) / wide,
    tall = phone ? 800 : room.h / k

  return (
    <div className="page-screen">
      <Top
        trail={
          <>
            <b>Your page</b>
            <span className="saved" aria-live="polite">
              {saving === 'yes' ? 'Saving' : changed ? 'Not published yet' : saving === 'done' ? 'Published' : ''}
            </span>
          </>
        }
      >
        <Choice
          label="Screen"
          size="s"
          value={phone ? 'phone' : 'wide'}
          onChange={(v) => setPhone(v === 'phone')}
          options={[
            { id: 'wide', name: <Icon name="screen" size={17} />, title: 'On a computer' },
            { id: 'phone', name: <Icon name="phone" size={17} />, title: 'On a phone' },
          ]}
        />
        <Menu
          label="More"
          items={[
            { name: 'See it as a visitor', icon: 'eye', href: url },
            {
              name: 'Copy its address',
              icon: 'copy',
              onPick: () =>
                navigator.clipboard.writeText(me.profile!.url).then(
                  () => say('Copied.'),
                  () => complain('Your browser didn’t allow copying.'),
                ),
            },
            ...(changed
              ? (['-', { name: 'Throw away these changes', icon: 'undo', onPick: discard, danger: true }] as const)
              : []),
          ]}
        >
          <Button kind="quiet" size="s" icon="more" aria-label="More" />
        </Menu>
        <Button kind="main" size="s" busy={busy} disabled={!changed} onClick={publish}>
          Publish
        </Button>
      </Top>
      <div className={cx('live', phone && 'phone')} ref={stage}>
        <div className="sheet" style={phone ? { width: 390 * k, height: tall * k } : { width: room.w, height: room.h }}>
          <iframe
            ref={frame}
            title="Your page"
            src={`${url}?draft=1`}
            style={{ width: wide, height: tall, transform: `scale(${k})` }}
          />
        </div>
      </div>
      <aside className="panel-of">
        <Tabs
          label="What to change"
          value={tab}
          onChange={show}
          tabs={[
            { id: 'design', name: 'Design' },
            { id: 'sections', name: 'Sections' },
            { id: 'style', name: 'Colors and type' },
            { id: 'details', name: 'Details' },
          ]}
        />
        <div className="parts" role="tabpanel" key={tab}>
          {tab === 'design' && (
            <>
              <Part>
                <div className="designs" role="radiogroup" aria-label="Design">
                  {DESIGNS.map((d) => (
                    <button
                      key={d.id}
                      type="button"
                      role="radio"
                      aria-checked={l.design.id === d.id}
                      onClick={() => change({ design: d.id, colors: undefined, fonts: undefined, pattern: undefined })}
                    >
                      <Thumb
                        d={d}
                        title={title}
                        books={books}
                        colors={l.design.id === d.id ? l.colors : d.palettes[0]}
                      />
                      <b>{d.name}</b>
                      <small>{d.words}</small>
                    </button>
                  ))}
                </div>
              </Part>
              <Part
                title={`Colors for ${l.design.name}`}
                aside={
                  <Button kind="quiet" size="s" icon="turn" onClick={roll}>
                    Surprise me
                  </Button>
                }
              >
                <div className="palettes" role="radiogroup" aria-label="Colors">
                  {l.design.palettes.map((p, i) => (
                    <button
                      key={i}
                      type="button"
                      role="radio"
                      aria-label={`Colors ${i + 1}`}
                      aria-checked={flat(l.colors) === flat(p)}
                      onClick={() => change({ colors: p })}
                    >
                      {[p.back, p.accent, p.ink, p.paper].map((c, j) => (
                        <i key={j} style={{ background: c }} />
                      ))}
                    </button>
                  ))}
                </div>
              </Part>
            </>
          )}
          {tab === 'sections' && (
            <Part>
              <div className="blocks">
                <div className={cx('one-block', picked === 'header' && 'open')}>
                  <header>
                    <span className="grip none" />
                    <button
                      type="button"
                      className="name"
                      aria-expanded={picked === 'header'}
                      onClick={() => open('header')}
                    >
                      <Icon name="page" size={18} />
                      <span>
                        <b>Top of the page</b>
                        <small>{title}</small>
                      </span>
                    </button>
                  </header>
                  {picked === 'header' && (
                    <div className="fields">
                      <Header site={draft} name={me.profile!.name} change={change} />
                    </div>
                  )}
                </div>
                <Reorder.Group
                  axis="y"
                  values={blocks}
                  onReorder={(b) => change({ blocks: b })}
                  as="div"
                  className="blocks"
                >
                  {blocks.map((b) => (
                    <One
                      key={b.id}
                      b={b}
                      open={picked === b.id}
                      books={books}
                      l={l}
                      toggle={() => open(b.id)}
                      drop={() => drop(b)}
                      set={(v) => setBlock(b.id, v)}
                      move={(by) => {
                        const i = blocks.findIndex((x) => x.id === b.id),
                          to = i + by
                        if (to < 0 || to >= blocks.length) return
                        const next = [...blocks]
                        next.splice(to, 0, next.splice(i, 1)[0])
                        change({ blocks: next })
                      }}
                    />
                  ))}
                </Reorder.Group>
              </div>
              {adding ? (
                <div className="kinds">
                  {KINDS.map((x) => (
                    <button key={x.id} type="button" onClick={() => insert(x.id)}>
                      <Icon name={x.icon} />
                      <span>
                        <b>{x.name}</b>
                        <small>{x.words}</small>
                      </span>
                    </button>
                  ))}
                </div>
              ) : (
                <Button icon="plus" onClick={() => add(true)}>
                  Add a section
                </Button>
              )}
            </Part>
          )}
          {tab === 'style' && (
            <>
              <Part title="Colors">
                {(
                  [
                    ['back', 'Page'],
                    ['ink', 'Writing'],
                    ['accent', 'Things that stand out'],
                    ['paper', 'Cards and boards'],
                  ] as const
                ).map(([id, name]) => (
                  <Field key={id} label={name}>
                    {() => (
                      <Colors
                        label={name}
                        value={l.colors[id]}
                        inks={INKS}
                        onChange={(c) => change({ colors: { ...l.colors, [id]: c } })}
                      />
                    )}
                  </Field>
                ))}
              </Part>
              <Part title="Titles">
                <Fonts
                  value={l.display}
                  sample={title}
                  onChange={(display) => change({ fonts: { ...draft.fonts, display } })}
                />
              </Part>
              <Part title="Everything else">
                <div className="fonts two" role="radiogroup" aria-label="Text">
                  {Object.entries(BODY).map(([id, f]) => (
                    <button
                      key={id}
                      type="button"
                      role="radio"
                      aria-checked={l.body === id}
                      style={{ fontFamily: f.css }}
                      onClick={() => change({ fonts: { ...draft.fonts, body: id } })}
                    >
                      {f.name}
                    </button>
                  ))}
                </div>
              </Part>
              <Part title="Wallpaper">
                <div className="papers" role="radiogroup" aria-label="Wallpaper">
                  {PATTERNS.map((p) => (
                    <button
                      key={p.id}
                      type="button"
                      role="radio"
                      aria-checked={l.pattern === p.id}
                      onClick={() => change({ pattern: p.id })}
                    >
                      <span style={{ '--b': l.colors.back, '--i': l.colors.ink, '--a': l.colors.accent } as object}>
                        <i className={`pattern ${p.id}`} />
                      </span>
                      {p.name}
                    </button>
                  ))}
                </div>
              </Part>
            </>
          )}
          {tab === 'details' && (
            <>
              <Part
                title="Open to visitors"
                aside={<Switch label="Open to visitors" on={row.open} onChange={setOpen} />}
              >
                <p className="soft">
                  {row.open
                    ? 'Everybody with the address can see your page and your public books.'
                    : 'Your page is put away. Books you share by link still open.'}
                </p>
              </Part>
              <Part title="Address">
                <p className="soft">
                  <b>{me.profile!.url.replace(/^https?:\/\//, '')}</b>
                </p>
                <p className="soft">
                  Change your name in <Link href="/app/settings">Settings</Link>. Readers can follow you by feed at the
                  same address, with <b>/feed.xml</b> at the end.
                </p>
              </Part>
              <Part title="Your own CSS">
                <p className="soft">
                  For people who like that sort of thing. Sections are <code>.feature</code>, <code>.books</code>,{' '}
                  <code>.strip</code>, <code>.words</code>, <code>.says</code>, <code>.noise</code>,{' '}
                  <code>.picture</code> and <code>.links</code>. Your colors are <code>--b</code>, <code>--i</code>,{' '}
                  <code>--a</code> and <code>--p</code>.
                </p>
                <Typed
                  area
                  value={draft.css ?? ''}
                  least={7}
                  maxLength={20000}
                  wait={400}
                  spellCheck={false}
                  className="input code-of"
                  aria-label="Your own CSS"
                  placeholder={'.head h1 { rotate: 4deg; }'}
                  onValue={(css) => change({ css: css || undefined })}
                />
              </Part>
            </>
          )}
        </div>
      </aside>
    </div>
  )
}

// MARK: Editing a section

function Header({ site, name, change }: { site: Site; name: string; change: (s: Partial<Site>) => void }) {
  const h = site.header ?? {},
    set = (v: Partial<NonNullable<Site['header']>>) => change({ header: { ...now().site!.draft.header, ...v } })
  return (
    <>
      <Field label="Title">
        {(i) => (
          <Typed
            id={i}
            value={h.title ?? ''}
            placeholder={name}
            maxLength={60}
            onValue={(t) => set({ title: t || undefined })}
          />
        )}
      </Field>
      <Field label="A line under it">
        {(i) => (
          <Typed
            id={i}
            value={h.words ?? ''}
            placeholder="Comics from a rock in the sea."
            maxLength={200}
            onValue={(w) => set({ words: w || undefined })}
          />
        )}
      </Field>
      <Pick
        label="Your face, or your mark"
        id={h.picture}
        onPick={(p) => set(p ? { picture: p.id, w: p.w, h: p.h } : { picture: undefined, w: undefined, h: undefined })}
      />
    </>
  )
}

const sum = (b: Block, books: OwnBook[]) => {
  const t = (id?: string) => books.find((x) => x.id === id)?.title ?? books[0]?.title ?? 'Your newest book'
  switch (b.kind) {
    case 'feature':
    case 'strip':
      return t(b.book)
    case 'books':
      return b.title || (b.only?.length ? `${b.only.length} picked` : 'All of them')
    case 'words':
      return b.title || b.text || 'Empty so far'
    case 'picture':
      return b.words || (b.image ? 'No caption' : 'Empty so far')
    case 'links':
      return (
        b.links
          ?.filter((x) => x.name)
          .map((x) => x.name)
          .join(', ') || 'Empty so far'
      )
    case 'says':
    case 'noise':
      return b.text || 'Empty so far'
  }
}

function One({
  b,
  open,
  books,
  l,
  toggle,
  drop,
  set,
  move,
}: {
  b: Block
  open: boolean
  books: OwnBook[]
  l: ReturnType<typeof lay>
  toggle: () => void
  drop: () => void
  set: (v: object) => void
  move: (by: number) => void
}) {
  const drag = useDragControls(),
    k = kindOf(b.kind),
    el = useRef<HTMLDivElement>(null)
  useEffect(() => {
    if (open) el.current?.scrollIntoView({ block: 'nearest', behavior: 'smooth' })
  }, [open])
  return (
    <Reorder.Item
      value={b}
      as="div"
      dragListener={false}
      dragControls={drag}
      className={cx('one-block', open && 'open')}
      ref={el}
    >
      <header>
        <button
          type="button"
          className="grip"
          aria-label={`Move ${k.name}. Use the arrow keys.`}
          onPointerDown={(e) => drag.start(e)}
          onKeyDown={(e) => {
            const by = e.key === 'ArrowUp' ? -1 : e.key === 'ArrowDown' ? 1 : 0
            if (by) {
              e.preventDefault()
              move(by)
            }
          }}
        >
          <Icon name="grip" size={18} />
        </button>
        <button type="button" className="name" aria-expanded={open} onClick={toggle}>
          <Icon name={k.icon} size={18} />
          <span>
            <b>{k.name}</b>
            <small>{sum(b, books)}</small>
          </span>
        </button>
        <Button kind="quiet" size="s" icon="bin" aria-label={`Remove ${k.name}`} onClick={drop} />
      </header>
      {open && (
        <div className="fields">
          <Fields b={b} books={books} l={l} set={set} />
        </div>
      )}
    </Reorder.Item>
  )
}

const Which = ({ value, books, set }: { value?: string; books: OwnBook[]; set: (id?: string) => void }) => (
  <Field label="Book">
    {(i) => (
      <select id={i} className="input" value={value ?? ''} onChange={(e) => set(e.target.value || undefined)}>
        <option value="">The first on your shelf</option>
        {books.map((b) => (
          <option key={b.id} value={b.id}>
            {b.title}
          </option>
        ))}
      </select>
    )}
  </Field>
)

function Fields({
  b,
  books,
  l,
  set,
}: {
  b: Block
  books: OwnBook[]
  l: ReturnType<typeof lay>
  set: (v: object) => void
}) {
  const Heading =
    'title' in b || ['books', 'strip', 'words', 'links'].includes(b.kind) ? (
      <Field label="Heading">
        {(i) => (
          <Typed
            id={i}
            value={(b as { title?: string }).title ?? ''}
            maxLength={80}
            placeholder="None"
            onValue={(title) => set({ title: title || undefined })}
          />
        )}
      </Field>
    ) : null
  switch (b.kind) {
    case 'feature':
      return (
        <>
          <Which value={b.book} books={books} set={(book) => set({ book })} />
          <Field label="Say something about it" hint="Leave it empty to use the words on the back of the book.">
            {(i) => (
              <Typed
                area
                id={i}
                value={b.words ?? ''}
                least={3}
                maxLength={600}
                onValue={(words) => set({ words: words || undefined })}
              />
            )}
          </Field>
        </>
      )
    case 'books':
      return (
        <>
          {Heading}
          <Field label="Show them as">
            {() => (
              <Choice
                label="Show them as"
                size="s"
                value={b.as ?? l.design.as}
                onChange={(as) => set({ as })}
                options={[
                  { id: 'covers', name: 'Covers' },
                  { id: 'spines', name: 'Spines' },
                  { id: 'list', name: 'List' },
                ]}
              />
            )}
          </Field>
          <Field label="Which ones">
            {() => (
              <div className="ticks">
                <label>
                  <input
                    type="checkbox"
                    checked={!b.only?.length}
                    onChange={(e) => set({ only: e.target.checked ? undefined : books.map((x) => x.id) })}
                  />
                  All of them, new ones too
                </label>
                {!!b.only?.length &&
                  books.map((x) => (
                    <label key={x.id}>
                      <input
                        type="checkbox"
                        checked={b.only!.includes(x.id)}
                        onChange={(e) => {
                          const only = books
                            .filter((q) => (q.id === x.id ? e.target.checked : b.only!.includes(q.id)))
                            .map((q) => q.id)
                          set({ only: only.length ? only : undefined })
                        }}
                      />
                      {x.title}
                    </label>
                  ))}
              </div>
            )}
          </Field>
        </>
      )
    case 'strip':
      return (
        <>
          {Heading}
          <Which value={b.book} books={books} set={(book) => set({ book })} />
        </>
      )
    case 'words':
      return (
        <>
          {Heading}
          <Field label="Words" hint="Links work if you paste them in.">
            {(i) => (
              <Typed area id={i} value={b.text ?? ''} least={6} maxLength={4000} onValue={(text) => set({ text })} />
            )}
          </Field>
        </>
      )
    case 'picture':
      return (
        <>
          <Pick
            label="Picture"
            id={b.image}
            onPick={(p) => set(p ? { image: p.id, w: p.w, h: p.h } : { image: undefined })}
          />
          <Field label="Caption">
            {(i) => (
              <Typed
                id={i}
                value={b.words ?? ''}
                maxLength={200}
                onValue={(words) => set({ words: words || undefined })}
              />
            )}
          </Field>
        </>
      )
    case 'links': {
      const all = b.links?.length ? b.links : [{ name: '', url: '' }],
        put = (i: number, v: object) => set({ links: all.map((x, j) => (i === j ? { ...x, ...v } : x)) })
      return (
        <>
          {Heading}
          <div className="link-rows">
            {all.map((x, i) => (
              <div key={i} className="pair tight">
                <Typed
                  value={x.name}
                  maxLength={60}
                  placeholder="Name"
                  aria-label="Name"
                  onValue={(name) => put(i, { name })}
                />
                <Typed
                  value={x.url}
                  maxLength={400}
                  placeholder="example.com"
                  aria-label="Address"
                  inputMode="url"
                  onValue={(url) => put(i, { url })}
                />
                <Button
                  kind="quiet"
                  size="s"
                  icon="close"
                  aria-label="Remove link"
                  onClick={() => set({ links: all.filter((_, j) => j !== i) })}
                />
              </div>
            ))}
          </div>
          <Button
            size="s"
            icon="plus"
            disabled={all.length > 19}
            onClick={() => set({ links: [...all, { name: '', url: '' }] })}
          >
            Another link
          </Button>
        </>
      )
    }
    case 'says':
      return (
        <>
          <Field label="Who">
            {() => (
              <Choice
                label="Who"
                size="s"
                value={b.who ?? 'cat'}
                onChange={(who) => set({ who })}
                options={[
                  { id: 'cat', name: 'The cat' },
                  { id: 'keeper', name: 'The keeper' },
                  { id: 'picture', name: 'A picture' },
                ]}
              />
            )}
          </Field>
          {b.who === 'picture' && <Pick label="Picture" id={b.image} onPick={(p) => set({ image: p?.id })} />}
          <Field label="How">
            {() => (
              <Choice
                label="How"
                size="s"
                value={b.as ?? 'speech'}
                onChange={(as) => set({ as })}
                options={[
                  { id: 'speech', name: 'Says' },
                  { id: 'thought', name: 'Thinks' },
                  { id: 'shout', name: 'Shouts' },
                ]}
              />
            )}
          </Field>
          <Field label="What">
            {(i) => (
              <Typed area id={i} value={b.text ?? ''} least={3} maxLength={240} onValue={(text) => set({ text })} />
            )}
          </Field>
        </>
      )
    case 'noise':
      return (
        <Field label="Noise">
          {(i) => <Typed id={i} value={b.text ?? ''} maxLength={24} onValue={(text) => set({ text })} />}
        </Field>
      )
  }
}

/** Choose a picture from the computer, and send it off. */
function Pick({
  label,
  id,
  onPick,
}: {
  label: string
  id?: string
  onPick: (p?: { id: string; w: number; h: number }) => void
}) {
  const [busy, wait] = useState(false),
    el = useRef<HTMLInputElement>(null)
  const send = async (f?: File) => {
    if (!f) return
    wait(true)
    try {
      const a = await fetch('/api/files', {
          method: 'POST',
          body: f,
          headers: { 'Content-Type': f.type || 'application/octet-stream' },
        }),
        v = await a.json()
      if (!a.ok) throw new Error(v?.error?.message)
      onPick(v)
    } catch (e) {
      complain(words(e))
    } finally {
      wait(false)
      if (el.current) el.current.value = ''
    }
  }
  return (
    <Field label={label}>
      {(i) => (
        <div
          className="pick-file"
          onDragOver={(e) => e.preventDefault()}
          onDrop={(e) => {
            e.preventDefault()
            send(e.dataTransfer.files[0])
          }}
        >
          {id && <img src={file(id, 's')} alt="" />}
          <input
            ref={el}
            id={i}
            type="file"
            accept="image/png,image/jpeg,image/webp,image/gif"
            onChange={(e) => send(e.target.files?.[0])}
          />
          <Button size="s" icon="picture" busy={busy} onClick={() => el.current?.click()}>
            {id ? 'Change' : 'Choose a picture'}
          </Button>
          {id && (
            <Button size="s" kind="quiet" onClick={() => onPick()}>
              Remove
            </Button>
          )}
        </div>
      )}
    </Field>
  )
}
