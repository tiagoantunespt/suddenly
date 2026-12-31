import { motion } from 'motion/react'
import { useMemo, useState } from 'react'
import { Link } from 'wouter'
import { Book } from '../../book/Book'
import { call, words } from '../../lib/api'
import type { OwnBook, Visibility } from '../../lib/types'
import { Icon, type IconName } from '../../ui/icons'
import { Button, complain, cx, Dialog, Loading, Menu, Nothing, say, Tabs, useCopy } from '../../ui/kit'
import { useSpan } from '../../ui/span'
import { Top } from '../Shell'
import { address, arrange, load, now, plural, put, readers, toMac, use, useLoaded } from '../store'

export const WHO: Record<Visibility, { name: string; icon: IconName; words: string }> = {
  public: { name: 'Public', icon: 'globe', words: 'On your page, for anyone' },
  link: { name: 'By link', icon: 'link', words: 'Only people you send the link to' },
  private: { name: 'Private', icon: 'lock', words: 'Only you, signed in' },
}

export function Remove({ book, close, done }: { book: OwnBook | null; close: () => void; done?: () => void }) {
  const [busy, set] = useState(false)
  return (
    <Dialog open={!!book} onClose={close} title={`Take “${book?.title}” off the web?`}>
      <p>
        Its pages, cover and reader numbers are deleted from Suddenly for good, and links to it stop working. The comic
        on your Mac isn’t touched, so you can publish it again.
      </p>
      <div className="actions">
        <Button onClick={close}>Keep it</Button>
        <Button
          kind="danger"
          busy={busy}
          onClick={async () => {
            set(true)
            try {
              await call('DELETE', `/api/books/${book!.id}`)
              put({ books: use_().filter((b) => b.id !== book!.id) })
              say(`“${book!.title}” is off the web.`)
              load('me')
              close()
              done?.()
            } catch (e) {
              complain(words(e))
            } finally {
              set(false)
            }
          }}
        >
          Delete from the web
        </Button>
      </div>
    </Dialog>
  )
}
const use_ = () => now().books ?? []

type Which = 'all' | Visibility
/** Fingers scroll, so there is no dragging with them. */
const TOUCH = matchMedia('(hover: none)').matches
export function Shelf() {
  const books = useLoaded('books'),
    numbers = useLoaded('numbers'),
    me = use('me')!,
    [which, show] = useState<Which>('all'),
    [held, hold] = useState<string | null>(null),
    [gone, remove] = useState<OwnBook | null>(null),
    [, copy] = useCopy(),
    [boards, wide] = useSpan<HTMLDivElement>(),
    small = wide < 580,
    most = small ? wide / 2 - 34 : 218
  const shown = useMemo(() => (books ?? []).filter((b) => which === 'all' || b.visibility === which), [books, which])
  const count = (v: Visibility) => books?.filter((b) => b.visibility === v).length ?? 0
  const move = (id: string, by: number) => {
    const l = [...books!],
      i = l.findIndex((b) => b.id === id),
      j = Math.min(l.length - 1, Math.max(0, i + by))
    if (i === j) return
    const [b] = l.splice(i, 1)
    l.splice(j, 0, b)
    arrange(l)
  }
  const over = (id: string) => {
    if (!held || held === id) return
    const l = [...books!],
      i = l.findIndex((b) => b.id === held),
      j = l.findIndex((b) => b.id === id),
      [b] = l.splice(i, 1)
    l.splice(j, 0, b)
    put({ books: l })
  }
  return (
    <div className="shelf-screen">
      <Top trail={<b>Shelf</b>}>
        <Button size="s" kind="quiet" href={me.profile!.url} target="_blank" icon="out">
          Your page
        </Button>
        <Button size="s" kind="main" icon="plus" onClick={() => toMac('publish')}>
          Publish from your Mac
        </Button>
      </Top>
      <div className="page-head">
        <h1>Your shelf</h1>
        <p>
          {books?.length
            ? TOUCH
              ? 'The menu under a book moves it along. Your page keeps the same order.'
              : 'Drag books around to change the order on your page.'
            : ''}
        </p>
      </div>
      {!books ? (
        <Loading />
      ) : !books.length ? (
        <Nothing title="An empty shelf">
          <p>Open a comic in Suddenly on your Mac and choose File, then Publish. It turns up here as a book.</p>
          <Button kind="main" href="/" target="_blank" icon="mac">
            Get Suddenly for Mac
          </Button>
        </Nothing>
      ) : (
        <>
          <Tabs
            label="Which books"
            value={which}
            onChange={show}
            tabs={[
              { id: 'all', name: 'All', count: books.length },
              ...(['public', 'link', 'private'] as const).map((v) => ({ id: v, name: WHO[v].name, count: count(v) })),
            ]}
          />
          <div className="boards" ref={boards}>
            {shown.map((b) => {
              const n = readers(numbers, b.id),
                ratio = Math.min(1.7, Math.max(0.6, b.cover.w / b.cover.h)),
                width = Math.min(most, (small ? 188 : 262) * ratio)
              return (
                <motion.div
                  layout="position"
                  key={b.id}
                  className={cx('spot', held === b.id && 'held')}
                  transition={{ type: 'spring', bounce: 0.14, duration: 0.45 }}
                >
                  <div
                    draggable={which === 'all'}
                    onDragStart={(e) => {
                      e.dataTransfer.effectAllowed = 'move'
                      hold(b.id)
                    }}
                    onDragEnter={() => over(b.id)}
                    onDragOver={(e) => e.preventDefault()}
                    onDragEnd={() => {
                      hold(null)
                      arrange(use_())
                    }}
                  >
                    <Link href={`/app/books/${b.id}`} className="place" draggable={false}>
                      <Book book={b} author={me.profile!.name} width={width} className="peeks" lively />
                    </Link>
                    <div className="label">
                      <span>
                        <Link href={`/app/books/${b.id}`}>
                          <b>{b.title}</b>
                        </Link>
                        <small>
                          <Icon name={WHO[b.visibility].icon} size={13} />
                          {WHO[b.visibility].name}
                          {n > 0 && <>, {plural(n, 'reader')}</>}
                        </small>
                      </span>
                      <Menu
                        label={b.title}
                        items={[
                          { name: 'Dress it up', icon: 'brush', href: `/app/books/${b.id}` },
                          { name: 'Read it', icon: 'play', href: address(b, me) },
                          {
                            name: 'Copy its link',
                            icon: 'link',
                            onPick: () => {
                              copy(address(b, me))
                              say('Link copied.')
                            },
                          },
                          '-',
                          { name: 'Move left', icon: 'left', onPick: () => move(b.id, -1) },
                          { name: 'Move right', icon: 'right', onPick: () => move(b.id, 1) },
                          '-',
                          { name: 'Delete from the web', icon: 'bin', danger: true, onPick: () => remove(b) },
                        ]}
                      >
                        <Button kind="quiet" size="s" icon="more" aria-label={`More about ${b.title}`} />
                      </Menu>
                    </div>
                  </div>
                </motion.div>
              )
            })}
            {!shown.length && (
              <p className="none">None of your books are {WHO[which as Visibility].name.toLowerCase()} right now.</p>
            )}
          </div>
        </>
      )}
      <Remove book={gone} close={() => remove(null)} />
    </div>
  )
}
