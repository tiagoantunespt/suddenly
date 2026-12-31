import { useState } from 'react'
import { Link } from 'wouter'
import { Icon } from '../../ui/icons'
import { Button, Choice, cx, Loading } from '../../ui/kit'
import { plural } from '../store'
import { Top } from '../Shell'
import {
  ago,
  count,
  kept,
  Metrics,
  money,
  PERIODS,
  Ranked,
  remember,
  Table,
  useAsked,
  Who,
  type Count,
  type Metric,
  type PageRow,
} from './Admin'

type Person = {
  days: number
  step: number
  start: string
  currency: string
  metrics: Record<string, Metric>
  pages: PageRow[]
  who: {
    name: string
    handle: string
    joined: string
    seen: string | null
    open: boolean | null
    comics: number
    public: number
    plan: string | null
  }
  sources: Count[]
  places: Count[]
  systems: Count[]
  browsers: Count[]
}

/** One person's page and comics, for whoever runs this. */
export default function AdminPerson({ handle }: { handle: string }) {
  const [days, set] = useState(kept),
    {
      value: o,
      late,
      trouble,
    } = useAsked<Person>(`/api/admin/people/${encodeURIComponent(handle)}?days=${days}`, 60_000)
  const pick = (d: number) => {
      set(d)
      remember(d)
    },
    cash = o && money(o.currency),
    ai =
      o &&
      [
        o.metrics.pictures.now && plural(o.metrics.pictures.now, 'picture'),
        o.metrics.scripts.now && plural(o.metrics.scripts.now, 'script'),
      ]
        .filter(Boolean)
        .join(' and ')
  return (
    <div className="admin">
      <Top
        trail={
          <>
            <Link href={`/admin?days=${days}`}>Admin</Link>
            <Icon name="right" size={14} />
            <b>{o?.who.name ?? `@${handle}`}</b>
          </>
        }
      >
        <Choice options={PERIODS} value={days} onChange={pick} label="Time to look at" size="s" />
      </Top>
      {trouble && (
        <p className="oops" role="alert">
          {trouble}
        </p>
      )}
      {!o ? (
        !trouble && <Loading label="Adding things up" />
      ) : (
        <div className={cx('told', late && 'late')} aria-busy={late}>
          <header className="whose">
            <div>
              <h1>{o.who.name}</h1>
              <p>
                @{o.who.handle}, joined {ago(o.who.joined)}
                {o.who.seen && `, last here ${ago(o.who.seen)}`}.{' '}
                {o.who.comics
                  ? `${plural(o.who.comics, 'comic')}, ${o.who.public === o.who.comics ? 'all' : count(o.who.public)} public.`
                  : 'No comics yet.'}
                {o.who.open === false && ' The page is closed to visitors.'}
              </p>
            </div>
            <Button icon="out" href={`/@${o.who.handle}`} target="_blank">
              See the page
            </Button>
          </header>
          <section>
            <Metrics
              o={o}
              currency={o.currency}
              what={
                o.days === 1
                  ? [
                      ['visitors', 'Visitors'],
                      ['views', 'Views'],
                    ]
                  : [
                      ['visitors', 'Visitors'],
                      ['views', 'Views'],
                      ['readers', 'Readers'],
                      ['finished', 'Read to the end'],
                    ]
              }
            />
          </section>
          <section>
            <header>
              <h2>Page by page</h2>
            </header>
            {o.pages.length ? (
              <Table
                rows={o.pages}
                sort="views"
                first="Page or comic"
                lead={(r) => (
                  <>
                    <b>
                      {r.address ? (
                        <a href={r.address} target="_blank" rel="noreferrer">
                          {r.name}
                        </a>
                      ) : (
                        'A comic that isn’t public'
                      )}
                    </b>
                    <small>{r.area === 'page' ? 'Personal page' : 'Comic'}</small>
                  </>
                )}
              />
            ) : (
              <p className="none">Nobody came by in this time.</p>
            )}
          </section>
          <section className="halves">
            <Ranked
              title="Where they came from"
              rows={o.sources.map((s) => ({
                name: s.name === 'direct' ? 'Straight here, or unknown' : s.name,
                n: s.n,
              }))}
              none="Nobody came by in this time."
            />
            <Who o={o} />
          </section>
          <section>
            <header>
              <h2>Our AI</h2>
              <p>
                {ai
                  ? `${ai} in this time, for ${cash!(o.metrics.cost.now)}.`
                  : 'Nothing drawn or written in this time.'}
              </p>
            </header>
          </section>
        </div>
      )}
    </div>
  )
}
