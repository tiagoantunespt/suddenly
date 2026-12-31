import { MotionConfig } from 'motion/react'
import { useEffect, useState } from 'react'
import { createRoot } from 'react-dom/client'
import '../styles/base.css'
import '../styles/kit.css'
import '../styles/patterns.css'
import { get, Trouble, unlock } from '../lib/api'
import type { BookData, PageData } from '../lib/types'
import { Loading, Narrator } from '../ui/kit'
import { BookPage, Embedded } from './BookPage'
import { Page } from './Page'
import './site.css'
import './designs.css'

type Data = PageData | BookData | { kind: 'lost' }
const written = document.getElementById('data')?.textContent
const opened = (d: Data) => {
  if ('book' in d && d.book.visibility === 'link' && d.book.key) unlock(d.book.key)
  return d
}

function Site() {
  const [data, set] = useState<Data | null>(() => (written ? opened(JSON.parse(written)) : null))
  useEffect(() => {
    if (data) return
    // Only while working on it: the Rust server writes the data into the page.
    const [, handle, slug, last] = location.pathname.match(/^\/@([a-z0-9-]+)(?:\/([a-z0-9-]+))?(?:\/(embed))?/) ?? [],
      q = new URLSearchParams(location.search)
    get<Data>(
      slug
        ? `/api/public/books/${handle}/${slug}${q.get('k') ? `?k=${q.get('k')}` : ''}`
        : `/api/public/pages/${handle}${q.has('draft') ? '?draft=1' : ''}`,
    )
      .then((d) => {
        opened(d)
        set(last === 'embed' ? ({ ...d, kind: 'embed' } as BookData) : d)
        if ('owner' in d)
          document.title = 'book' in d ? `${d.book.title}, by ${d.owner.name}` : d.site.header?.title || d.owner.name
      })
      .catch((e) => set(e instanceof Trouble && e.status === 404 ? { kind: 'lost' } : { kind: 'lost' }))
  }, [])
  if (!data)
    return (
      <div style={{ minHeight: '100dvh', display: 'grid', placeItems: 'center' }}>
        <Loading />
      </div>
    )
  if (data.kind === 'lost') return <Lost />
  if (data.kind === 'page') return <Page data={data} />
  return data.kind === 'embed' ? <Embedded data={data} /> : <BookPage data={data} />
}

const Lost = () => (
  <div className="lost">
    <div>
      <img src="/app/art/cat-sticker-760.webp" width="300" height="300" alt="" />
      <h1>Nothing here</h1>
      <p>There is no page at this address, or its owner has put it away.</p>
      <a className="btn main l" href="/">
        What is Suddenly?
      </a>
    </div>
  </div>
)

const root = document.getElementById('root')!
createRoot(root).render(
  <MotionConfig reducedMotion="user">
    <Site />
    <Narrator />
  </MotionConfig>,
)
