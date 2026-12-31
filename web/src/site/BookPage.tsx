import { AnimatePresence, motion } from 'motion/react'
import { type MouseEvent, useEffect, useMemo, useState } from 'react'
import { Book } from '../book/Book'
import { dress } from '../book/look'
import { look } from '../lib/pulse'
import type { BookData, Book as Shelved } from '../lib/types'
import { Reader } from '../read/Reader'
import { Button, useCopy } from '../ui/kit'
import { lay } from './designs'
import { Beam, Covers, Fit, Foot, Prose, skin, Yours } from './parts'

const shelved = (d: BookData): Shelved => ({
  ...d.book,
  pages: d.book.pages.length,
  first: d.book.pages[0]?.image,
  published: d.book.published ?? '',
})

/** What comes after the last panel. */
function End({ data, again, embedded }: { data: BookData; again: () => void; embedded?: boolean }) {
  const l = lay(data.site),
    more = data.more.slice(0, 3),
    [done, copy] = useCopy(),
    url = `${data.owner.url}/${data.book.slug}${data.book.key ? `?k=${data.book.key}` : ''}`
  const share = () => {
    if (navigator.share && matchMedia('(pointer: coarse)').matches)
      navigator.share({ title: data.book.title, url }).catch(() => {})
    else copy(url)
  }
  return (
    <div className={`the-end site ${l.design.id}`} style={skin(l)}>
      <i className={`pattern ${l.pattern}`} />
      <div className="wrap">
        <Fit as="h2" text="The end" id={l.display} high={150} lines={1} />
        <p className="tagline">{data.book.credits || `${data.book.title}, by ${data.owner.name}`}</p>
        <div className="both">
          <Button kind="main" size="l" icon={done ? 'check' : 'share'} onClick={share}>
            {done ? 'Link copied' : 'Send it to somebody'}
          </Button>
          <Button size="l" icon="turn" onClick={again}>
            Read it again
          </Button>
        </div>
        {more.length > 0 && (
          <>
            <h3 className="title">More by {data.owner.name}</h3>
            <div className="few" style={{ '--k': more.length } as object}>
              <Covers all={more} owner={data.owner} row words={false} blank={embedded} />
            </div>
          </>
        )}
      </div>
    </div>
  )
}

export function BookPage({ data }: { data: BookData }) {
  const l = lay(data.site),
    b = useMemo(() => shelved(data), [data]),
    [read, start] = useState<{ x: number; y: number } | null>(() =>
      location.hash === '#read' ? { x: innerWidth / 2, y: innerHeight / 2 } : null,
    ),
    [open, set] = useState(false),
    a = dress(b).aspect
  const [w, size] = useState(innerWidth)
  useEffect(() => look(`/@${data.owner.handle}/${data.book.slug}`), [])
  useEffect(() => {
    const f = () => size(innerWidth),
      back = () => {
        if (location.hash !== '#read') {
          start(null)
          set(false)
        }
      }
    addEventListener('resize', f)
    addEventListener('popstate', back)
    return () => {
      removeEventListener('resize', f)
      removeEventListener('popstate', back)
    }
  }, [])
  const begin = (e: MouseEvent) => {
    e.preventDefault()
    const r = document.querySelector('.the-book .book')!.getBoundingClientRect(),
      from = { x: r.x + r.width * 0.56, y: r.y + r.height / 2 }
    // The cover opens first, then you fall in.
    set(true)
    setTimeout(
      () => {
        history.pushState(null, '', `${location.pathname}${location.search}#read`)
        start(from)
      },
      matchMedia('(prefers-reduced-motion: reduce)').matches ? 0 : 430,
    )
  }
  const close = () => {
    if (history.state === null && location.hash === '#read' && document.referrer === '' && history.length < 3) {
      history.replaceState(null, '', location.pathname + location.search)
      start(null)
      set(false)
    } else history.back()
    start(null)
    setTimeout(() => set(false), 300)
  }
  const width = Math.min(w < 800 ? Math.min(w * 0.62, 300) : 420, (w < 800 ? 400 : 560) * a)
  return (
    <>
      <div className={`site one ${l.design.id}`} style={skin(l)} inert={!!read}>
        <i className={`pattern ${l.pattern}`} />
        {l.design.id === 'lights' && <Beam />}
        <nav className="way-back">
          <a href={`/@${data.owner.handle}`}>{data.site.header?.title || data.owner.name}</a>
        </nav>
        <main className="the-book">
          <button type="button" className="hold" onClick={begin} aria-label={`Read ${b.title}`}>
            <Book
              book={b}
              author={data.owner.name}
              width={width}
              turn={open ? 8 : 24}
              open={open}
              lively={!open}
              rtl={data.book.rightToLeft}
              className="peeks"
            />
          </button>
          <div className="about">
            <Fit text={b.title} id={l.display} high={w < 800 ? 130 : 250} lines={4} />
            <p className="by">
              by <a href={`/@${data.owner.handle}`}>{data.owner.name}</a>
            </p>
            {b.tagline && <p className="tagline">{b.tagline}</p>}
            {b.blurb && (
              <div className="prose">
                <Prose text={b.blurb} />
              </div>
            )}
            <div className="both">
              <a className="go" href="#read" onClick={begin}>
                Read it
              </a>
              <span className="count">
                {b.pages} {b.pages === 1 ? 'page' : 'pages'}
              </span>
            </div>
            {b.credits && <p className="credits">{b.credits}</p>}
          </div>
        </main>
        {data.more.length > 0 && (
          <section className="part-of books more">
            <h2 className="title">More by {data.owner.name}</h2>
            <Covers all={data.more.slice(0, 4)} owner={data.owner} most={4} words={false} />
          </section>
        )}
        <Foot owner={data.owner} credit={data.credit} legal={data.legal} address={`${data.owner.url}/${b.slug}`} />
        {data.site.css && <style>{data.site.css}</style>}
        {data.mine && <Yours to={`/app/books/${b.id}`}>Dress this book</Yours>}
      </div>
      <AnimatePresence>
        {read && (
          <Reader
            key="reader"
            book={data.book}
            handle={data.owner.handle}
            back={l.colors.back}
            from={read}
            onClose={close}
            end={(again) => <End data={data} again={again} />}
          />
        )}
      </AnimatePresence>
    </>
  )
}

/** A book inside somebody else’s page. */
export function Embedded({ data }: { data: BookData }) {
  const l = lay(data.site),
    b = useMemo(() => shelved(data), [data]),
    [read, start] = useState(false),
    [box, set] = useState([innerWidth, innerHeight]),
    a = dress(b).aspect
  // Being on somebody else’s page isn’t a visit yet. Opening the book is.
  useEffect(() => {
    if (read) look(`/@${data.owner.handle}/${data.book.slug}`)
  }, [read])
  useEffect(() => {
    const f = () => set([innerWidth, innerHeight])
    addEventListener('resize', f)
    return () => removeEventListener('resize', f)
  }, [])
  return (
    <>
      <div className={`site embedded ${l.design.id}`} style={skin(l)}>
        <i className={`pattern ${l.pattern}`} />
        {!read && (
          <motion.button
            type="button"
            className="hold"
            onClick={() => start(true)}
            aria-label={`Read ${b.title}`}
            initial={{ opacity: 0 }}
            animate={{ opacity: 1 }}
          >
            <Book
              book={b}
              author={data.owner.name}
              width={Math.min(box[0] * 0.6, (box[1] * 0.86 - 78) * a)}
              turn={22}
              className="peeks"
              lively
            />
            <span className="go">Read it</span>
          </motion.button>
        )}
      </div>
      <AnimatePresence>
        {read && (
          <Reader
            book={data.book}
            handle={data.owner.handle}
            back={l.colors.back}
            end={(again) => <End data={data} again={again} embedded />}
          />
        )}
      </AnimatePresence>
    </>
  )
}
