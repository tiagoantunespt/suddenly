import { type MouseEvent, type ReactNode, useEffect, useMemo, useState } from 'react'
import { Book } from '../book/Book'
import { dice, dress, over, seed } from '../book/look'
import { file, post } from '../lib/api'
import { font, useFont } from '../lib/fonts'
import { look } from '../lib/pulse'
import type { Block, Owner, PageData, Book as Shelved, Site } from '../lib/types'
import { useSpan } from '../ui/span'
import { type Laid, lay } from './designs'
import { across, at, Balloon, Beam, Covers, Crop, Fit, Foot, Prose, pages, Star, safe, skin, Yours } from './parts'

type Ctx = { l: Laid; owner: Owner; books: Shelved[]; preview: boolean; site: Site }
const year = (b: Shelved) => new Date(b.published).getFullYear()

export function Page({ data }: { data: PageData }) {
  const preview = useMemo(() => window.parent !== window && new URLSearchParams(location.search).has('draft'), []),
    [site, set] = useState(data.site),
    [picked, pick] = useState(''),
    l = lay(site),
    id = l.design.id
  useEffect(() => {
    if (preview) return
    look(`/@${data.owner.handle}`)
    post('/api/public/visit', { handle: data.owner.handle }).catch(() => {})
  }, [])
  // While its owner is designing it, the page listens to the designer next door.
  useEffect(() => {
    if (!preview) return
    const hear = (e: MessageEvent) => {
      if (e.origin !== location.origin || e.source !== parent) return
      if (e.data?.kind === 'site') set(e.data.site)
      if (e.data?.kind === 'show') {
        pick(e.data.id)
        document
          .querySelector(`[data-block="${CSS.escape(e.data.id)}"]`)
          ?.scrollIntoView({ block: 'center', behavior: 'smooth' })
      }
    }
    addEventListener('message', hear)
    parent.postMessage({ kind: 'ready' }, location.origin)
    return () => removeEventListener('message', hear)
  }, [preview])
  const touch = (e: MouseEvent) => {
    if (!preview) return
    e.preventDefault()
    const b = (e.target as HTMLElement).closest<HTMLElement>('[data-block], .head')
    if (b) {
      const id = b.dataset.block ?? 'header'
      pick(id)
      parent.postMessage({ kind: 'pick', id }, location.origin)
    }
  }
  const c: Ctx = { l, owner: data.owner, books: data.books, preview, site },
    lead = id === 'splash' ? l.blocks.find((b) => b.kind === 'feature') : undefined
  return (
    <div className={`site ${id} ${preview ? 'preview' : ''}`} style={skin(l)} onClickCapture={touch}>
      <i className={`pattern ${l.pattern}`} />
      {id === 'lights' && <Beam />}
      <Head c={c} lead={lead} on={picked === 'header'} />
      <main>
        {l.blocks
          .filter((b) => b !== lead)
          .map((b) => (
            <Section key={b.id} b={b} c={c} on={picked === b.id} />
          ))}
      </main>
      <Foot owner={data.owner} credit={data.credit} legal={data.legal} address={data.owner.url} />
      {site.css && <style>{site.css}</style>}
      {data.mine && !preview && <Yours to="/app/page">Design this page</Yours>}
    </div>
  )
}

// MARK: The top of the page

function Head({ c, lead, on }: { c: Ctx; lead?: Block; on: boolean }) {
  const h = c.site.header ?? {},
    title = h.title || c.owner.name,
    words = h.words,
    id = c.l.design.id,
    face = h.picture && <img className="face" src={file(h.picture, 's')} alt="" />,
    cls = `head ${on ? 'picked' : ''}`
  if (id === 'splash') {
    const b = (lead?.kind === 'feature' && c.books.find((x) => x.id === lead.book)) || c.books[0]
    return (
      <header className={cls}>
        {b && (
          <a href={at(c.owner, b)} className="full" aria-label={`Read ${b.title}`}>
            <Crop book={b} aspect={1.7} size="l" className="wide" />
            <Crop book={b} aspect={0.64} size="l" className="tall" />
          </a>
        )}
        {words && <p className="tag">{words}</p>}
        <div className="over-it">
          {face}
          <Fit text={title} id={c.l.display} high={330} lines={2} />
          {b && (
            <div className="now">
              <p>
                <b>{b.title}</b>
                {(lead?.kind === 'feature' && lead.words) || b.tagline}
              </p>
              <a className="go" href={at(c.owner, b)}>
                Read it
              </a>
            </div>
          )}
        </div>
      </header>
    )
  }
  if (id === 'sunday')
    return (
      <header className={cls}>
        <p className="ears">
          <span>
            {c.books.length
              ? `${c.books.length} ${c.books.length === 1 ? 'comic' : 'comics'} in print`
              : 'First edition soon'}
          </span>
          <span>
            {new Date().toLocaleDateString('en', { weekday: 'long', day: 'numeric', month: 'long', year: 'numeric' })}
          </span>
          <span>Price: nothing</span>
        </p>
        {face}
        <Fit text={title} id={c.l.display} high={170} lines={1} />
        {words && <p className="tag">{words}</p>}
      </header>
    )
  if (id === 'photocopy')
    return (
      <header className={cls}>
        {face}
        <Scraps text={title} accent={c.l.colors.accent} />
        {words && <p className="tag">{words}</p>}
      </header>
    )
  if (id === 'cube')
    return (
      <header className={cls}>
        {face}
        <h1>{title}</h1>
        {words && <p className="tag">{words}</p>}
      </header>
    )
  const high = { newsstand: 330, lights: 460, shelf: 190, scroll: 210 }[id] ?? 260
  return (
    <header className={cls}>
      {face}
      <Fit text={title} id={c.l.display} high={high} lines={id === 'lights' ? 3 : 2} />
      {words && <p className="tag">{words}</p>}
    </header>
  )
}

/** A title cut out of other people’s magazines. */
function Scraps({ text, accent }: { text: string; accent: string }) {
  const kinds = ['boom', 'elite', 'gloock', 'bowlby', 'shoulders', 'caprasimo', 'londrina']
  useFont(...kinds)
  const roll = dice(seed(text) + 3),
    papers = ['#ffffff', '#111111', accent, '#ffffff', '#e4e2da']
  return (
    <h1 className="scraps" aria-label={text} style={{ '--n': Math.max(5, text.length) } as object}>
      {text.split(' ').map((w, i) => (
        <span key={i} aria-hidden="true">
          {[...w].map((ch, j) => {
            const f = font(kinds[Math.floor(roll() * kinds.length)]),
              p = papers[Math.floor(roll() * papers.length)]
            return (
              <i
                key={j}
                style={{
                  fontFamily: f.css,
                  fontWeight: f.weight,
                  background: p,
                  color: over(p),
                  rotate: `${((roll() - 0.5) * 13).toFixed(1)}deg`,
                  translate: `0 ${((roll() - 0.5) * 14).toFixed(0)}%`,
                  fontSize: `${(0.82 + roll() * 0.32).toFixed(2)}em`,
                }}
              >
                {roll() > 0.45 ? ch.toUpperCase() : ch.toLowerCase()}
              </i>
            )
          })}
        </span>
      ))}
    </h1>
  )
}

// MARK: Sections

function Section({ b, c, on }: { b: Block; c: Ctx; on: boolean }) {
  const inside = content(b, c)
  return inside ? (
    <section className={`part-of ${b.kind} ${on ? 'picked' : ''}`} data-block={b.id}>
      {inside}
    </section>
  ) : null
}

function content(b: Block, c: Ctx): ReactNode {
  const id = c.l.design.id,
    hint = (words: string) => (c.preview ? <p className="hint">{words}</p> : null)
  switch (b.kind) {
    case 'feature': {
      const x = c.books.find((q) => q.id === b.book) ?? c.books[0]
      if (!x) return hint('A big book goes here, once you have published one.')
      const flat = id === 'sunday' || id === 'cube'
      return (
        <>
          <a className="hold" href={at(c.owner, x)} aria-label={`Read ${x.title}`}>
            {id === 'newsstand' && <Star points={24} deep={0.2} />}
            {id === 'scroll' && x.first ? (
              <img src={file(x.first, 'l')} alt={x.title} />
            ) : flat ? (
              <Crop
                book={x}
                aspect={id === 'sunday' ? 2.1 : Math.min(1.5, Math.max(0.72, x.cover.w / x.cover.h))}
                size="l"
              />
            ) : (
              <Big b={x} c={c} />
            )}
          </a>
          <div className="about">
            <Fit as="h2" text={x.title} id={c.l.display} high={id === 'cube' ? 44 : 150} lines={3} />
            {x.tagline && <p className="tagline">{x.tagline}</p>}
            {(b.words || x.blurb) && (
              <div className="prose">
                <Prose text={b.words || x.blurb} />
              </div>
            )}
            <a className="go" href={at(c.owner, x)}>
              Read it
            </a>
          </div>
        </>
      )
    }
    case 'books': {
      // Designs that show the art itself don’t show the same picture twice.
      const big = c.l.blocks.find((x) => x.kind === 'feature'),
        shown =
          big && ['splash', 'scroll', 'cube', 'sunday'].includes(id) && c.books.length > 1
            ? (c.books.find((x) => x.id === big.book) ?? c.books[0]).id
            : ''
      const all = b.only?.length
          ? b.only.map((o) => c.books.find((x) => x.id === o)).filter((x) => !!x)
          : c.books.filter((x) => x.id !== shown),
        as = b.as ?? c.l.design.as
      if (!all.length)
        return <p className="none">{c.preview ? 'Your books go here.' : 'Nothing in print yet. Come back soon.'}</p>
      return (
        <>
          {b.title && <h2 className="title">{b.title}</h2>}
          {as === 'spines' ? (
            <Spines all={all} c={c} />
          ) : as === 'list' ? (
            <List all={all} c={c} />
          ) : (
            <Fronts all={all} c={c} />
          )}
        </>
      )
    }
    case 'strip': {
      const x = c.books.find((q) => q.id === b.book) ?? c.books[0]
      if (!x?.first) return hint('The first page of a book goes here.')
      return (
        <>
          {b.title && <h2 className="title">{b.title}</h2>}
          <a className="sample" href={at(c.owner, x)}>
            <img src={file(x.first, 'l')} loading="lazy" alt={`The first page of ${x.title}`} />
          </a>
          <a className="go" href={at(c.owner, x)}>
            {x.pages > 1 ? 'Keep reading' : 'Read it panel by panel'}
          </a>
        </>
      )
    }
    case 'words':
      return b.title || b.text ? (
        <>
          {b.title && <h2 className="title">{b.title}</h2>}
          {b.text && (
            <div className="prose">
              <Prose text={b.text} />
            </div>
          )}
        </>
      ) : (
        hint('Write something here.')
      )
    case 'picture':
      return b.image ? (
        <figure>
          <img src={file(b.image, 'l')} width={b.w} height={b.h} loading="lazy" alt={b.words ?? ''} />
          {b.words && <figcaption>{b.words}</figcaption>}
        </figure>
      ) : (
        hint('A picture goes here.')
      )
    case 'links': {
      const all = (b.links ?? []).map((x) => ({ name: x.name, url: safe(x.url) })).filter((x) => x.url && x.name)
      return all.length ? (
        <>
          {b.title && <h2 className="title">{b.title}</h2>}
          <ul className="links">
            {all.map((x, i) => (
              <li key={i}>
                <a href={x.url!} rel="nofollow ugc noopener" target="_blank">
                  {x.name}
                </a>
              </li>
            ))}
          </ul>
        </>
      ) : (
        hint('Links to your other places go here.')
      )
    }
    case 'says': {
      if (!b.text) return hint('Give somebody something to say.')
      const who = b.who ?? 'cat',
        src =
          who === 'picture'
            ? b.image && file(b.image, 'm')
            : `/app/art/${who === 'cat' ? 'cat' : 'robot'}-sticker-760.webp`
      return (
        <>
          <Balloon as={b.as ?? 'speech'}>{b.text}</Balloon>
          {src && <img src={src} alt="" loading="lazy" />}
        </>
      )
    }
    case 'noise':
      return b.text ? (
        <Fit as="p" text={b.text} id="boom" high={260} lines={1} />
      ) : (
        hint('A noise goes here. KLANG, for example.')
      )
  }
}

// MARK: Ways to show books

function Spines({ all, c }: { all: Shelved[]; c: Ctx }) {
  const few = all.length < 9
  return (
    <ul className="spines">
      {all.map((b, i) => {
        // Seen from the side a book comes a little closer, so it looks 10.6% larger.
        const near = 1.106,
          a = dress(b).aspect,
          tall = (few ? 336 : 300) * (a < 0.85 ? 1 : a < 1.15 ? 0.84 : 0.66),
          deep = Math.min(few ? 92 : 74, (few ? 54 : 40) + b.pages * 1.3),
          leans = i === all.length - 1 && i > 1
        return (
          <li key={b.id} className={leans ? 'leans' : ''}>
            <a
              href={at(c.owner, b)}
              aria-label={b.title}
              style={{ width: deep * near, height: tall * near, marginLeft: leans ? tall * 0.115 : undefined }}
            >
              <Book book={b} author={c.owner.name} width={tall * a} turn={90} thick={deep} />
            </a>
          </li>
        )
      })}
    </ul>
  )
}

const List = ({ all, c }: { all: Shelved[]; c: Ctx }) => (
  <ul className="list">
    {all.map((b) => (
      <li key={b.id}>
        <a href={at(c.owner, b)}>
          <Crop book={b} aspect={c.l.design.id === 'sunday' ? 1.4 : 1} />
          <div>
            <h3>{b.title}</h3>
            {b.tagline && <p>{b.tagline}</p>}
            <small>
              {pages(b)}, {year(b)}
            </small>
          </div>
        </a>
      </li>
    ))}
  </ul>
)

function Big({ b, c }: { b: Shelved; c: Ctx }) {
  const [el, w] = useSpan<HTMLSpanElement>(),
    id = c.l.design.id
  return (
    <span ref={el} className="big">
      {w > 0 && (
        <Book
          book={b}
          author={c.owner.name}
          width={Math.min(340, 430 * dress(b).aspect, w * 0.82)}
          turn={id === 'photocopy' ? 4 : id === 'lights' ? -20 : 24}
          className="peeks"
          lively
        />
      )}
    </span>
  )
}

function Rack({ all, c }: { all: Shelved[]; c: Ctx }) {
  const [el, w] = useSpan<HTMLUListElement>(),
    phone = w < 620,
    n = phone ? 3 : across(all.length, 6),
    room = Math.min(238, ((w - (phone ? 20 : 56)) / n) * (phone ? 1.12 : 1.3))
  return (
    <ul ref={el} className="rack" style={{ '--n': n, '--row': `${room * 1.23 + 126}px` } as object}>
      {w > 0 &&
        all.map((b) => (
          <li key={b.id}>
            <a href={at(c.owner, b)}>
              <Book book={b} author={c.owner.name} width={Math.min(room, room * 1.23 * dress(b).aspect)} turn={0} />
              <span>{b.title}</span>
            </a>
          </li>
        ))}
    </ul>
  )
}

function Fronts({ all, c }: { all: Shelved[]; c: Ctx }) {
  const id = c.l.design.id
  if (id === 'newsstand') return <Rack all={all} c={c} />
  if (id === 'splash')
    return (
      <ul className="slices" style={{ '--n': across(all.length) } as object}>
        {all.map((b) => (
          <li key={b.id}>
            <a href={at(c.owner, b)}>
              <Crop book={b} aspect={0.8} size="l" />
              <b>{b.title}</b>
            </a>
          </li>
        ))}
      </ul>
    )
  if (id === 'cube')
    return (
      <ul className="wall">
        {all.map((b) => {
          const a = Math.min(1.5, Math.max(0.72, b.cover.w / b.cover.h))
          return (
            <li key={b.id} style={{ '--shape': a } as object}>
              <a href={at(c.owner, b)}>
                <span className="frame">
                  <Crop book={b} aspect={a} size="l" />
                </span>
                <span className="card">
                  <b>{b.title}</b>
                  {b.tagline && <i>{b.tagline}</i>}
                  <small>
                    {year(b)}, {pages(b)}
                  </small>
                </span>
              </a>
            </li>
          )
        })}
      </ul>
    )
  if (id === 'scroll')
    return (
      <ul className="reel">
        {all.map((b) => (
          <li key={b.id}>
            <a href={at(c.owner, b)}>
              <Crop book={b} aspect={1.25} size="l" />
              <div>
                <h3>{b.title}</h3>
                <p>{b.tagline || pages(b)}</p>
              </div>
            </a>
          </li>
        ))}
      </ul>
    )
  return <Covers all={all} owner={c.owner} taped={id === 'photocopy'} />
}
