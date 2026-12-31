import { useEffect, useState } from 'react'
import { get, post, words } from '../../lib/api'
import type { Plan as One, Use } from '../../lib/types'
import { Button, Choice, complain, cx, Dialog, Field, Input, Loading, Meter, say } from '../../ui/kit'
import { Top } from '../Shell'
import { load, now, plural, use, useLoaded, when } from '../store'

const day = (iso: string | null) =>
  iso
    ? new Date(iso).toLocaleDateString('en', {
        day: 'numeric',
        month: 'long',
        year: Date.parse(iso) - Date.now() > 2e10 ? 'numeric' : undefined,
      })
    : ''
const size = (b: number) =>
  b < 1e6
    ? `${Math.ceil(b / 1e3)} KB`
    : b < 1e9
      ? `${(b / 1e6).toFixed(b < 1e7 ? 1 : 0)} MB`
      : `${+(b / 1e9).toFixed(1)} GB`
/** The law asks for a button that says exactly this, and for a second one that says the other. */
function Withdraw({ plan, until, email, name }: { plan: string; until: string; email: string; name: string }) {
  const [open, set] = useState(false),
    [who, call] = useState(name),
    [busy, wait] = useState(false)
  const send = async () => {
    wait(true)
    try {
      await post('/api/billing/withdraw', { name: who })
      set(false)
      say(`You have withdrawn. Your money comes back within 14 days. We sent the details to ${email}.`)
      await load('me')
    } catch (e) {
      complain(words(e))
    } finally {
      wait(false)
    }
  }
  return (
    <section className="undo">
      <div>
        <h2>Changed your mind?</h2>
        <p className="soft">
          Until {day(until)} you can take {plan} back and get back everything you paid for it. You don’t have to say
          why.
        </p>
      </div>
      <Button onClick={() => set(true)}>Withdraw from contract</Button>
      <Dialog open={open} onClose={() => set(false)} title="Withdraw from your contract">
        <p>
          Your plan, {plan}, ends now, and we pay back what you paid within 14 days. Your page and your comics stay. We
          send a confirmation to {email}.
        </p>
        <Field label="Your name">
          {(id) => (
            <Input id={id} autoComplete="name" maxLength={200} value={who} onChange={(e) => call(e.target.value)} />
          )}
        </Field>
        <div className="actions">
          <Button onClick={() => set(false)}>Keep {plan}</Button>
          <Button kind="danger" busy={busy} disabled={!who.trim()} onClick={send}>
            Confirm withdrawal
          </Button>
        </div>
      </Dialog>
    </section>
  )
}

const FROM: Record<string, string> = { app: 'the Mac app', agent: 'an agent', cli: 'the command line' }

export default function Plan() {
  const me = use('me')!,
    sale = useLoaded('plans'),
    a = me.allowance,
    [every, bill] = useState<'month' | 'year'>(a.every ?? 'month'),
    [busy, wait] = useState(''),
    [uses, setUses] = useState<Use[]>()
  const [paid] = useState(() => new URLSearchParams(location.search).has('paid'))
  useEffect(() => {
    load('me')
    get<Use[]>('/rest/uses?order=created_at.desc&limit=40')
      .then(setUses)
      .catch((e) => complain(words(e)))
    // Back from paying. The bank tells the server in its own time, so look again a few times.
    if (!paid) return
    history.replaceState(null, '', '/app/plan')
    let on = false
    const look = async (n: number) => {
      if (on) return
      await load('me')
      const p = now().me?.allowance.plan
      on = !!p?.month
      if (on) say(`Thank you. ${p!.name} is on.`)
      else if (!n) say('Thank you. Your plan is being switched on.')
    }
    const again = [0, 1200, 3000, 6000, 12000].map((t, i) => setTimeout(() => look(i), t))
    return () => again.forEach(clearTimeout)
  }, [])
  if (!sale) return <Loading />
  const away = (f: () => Promise<{ url: string }>, id: string) => async () => {
    wait(id)
    try {
      location.href = (await f()).url
    } catch (e) {
      complain(words(e))
      wait('')
    }
  }
  const portal = away(() => post('/api/billing/portal'), 'portal'),
    money = (n: number) =>
      new Intl.NumberFormat('en', {
        style: 'currency',
        currency: sale.currency,
        maximumFractionDigits: n % 1 ? 2 : 0,
      }).format(n)
  const paying = a.plan.month > 0,
    rank = sale.plans.findIndex((p) => p.id === a.plan.id)
  const button = (p: One, i: number) => {
    if (p.id === a.plan.id)
      return paying ? (
        <Button busy={busy === 'portal'} onClick={portal}>
          Manage it
        </Button>
      ) : (
        <Button disabled>Yours now</Button>
      )
    if (paying)
      return (
        <Button
          kind={i > rank ? 'main' : 'plain'}
          busy={busy === p.id}
          onClick={away(() => post('/api/billing/portal'), p.id)}
        >
          {i > rank ? `Move up to ${p.name}` : p.month ? `Move down to ${p.name}` : 'Stop paying'}
        </Button>
      )
    return (
      <Button
        kind="main"
        busy={busy === p.id}
        disabled={!me.selling}
        onClick={away(() => post('/api/billing/checkout', { plan: p.id, every }), p.id)}
      >
        {a.status === 'past_due' ? 'Fix the payment' : `Get ${p.name}`}
      </Button>
    )
  }
  return (
    <div className="narrow plan">
      <Top trail={<b>Plan</b>}>
        {paying && (
          <Button size="s" kind="quiet" busy={busy === 'portal'} onClick={portal}>
            Cards and receipts
          </Button>
        )}
      </Top>
      <div className="page-head">
        <h1>Pictures and plan</h1>
        <p>
          The app and your page are free. A plan lets others read as many of your comics as you like, and has Suddenly’s
          own AI draw and write for you.
        </p>
      </div>
      {a.status === 'past_due' && (
        <div className="trouble">
          <b>Your last payment didn’t go through.</b>
          <p>Check your card, and the pictures keep coming.</p>
          <Button size="s" busy={busy === 'portal'} onClick={portal}>
            Fix it
          </Button>
        </div>
      )}
      <section className="usage">
        <div>
          <h2>{a.plan.name}</h2>
          <p>
            {!paying
              ? a.status === 'past_due'
                ? 'What you have until the payment goes through.'
                : 'Free. The pictures here are to try it once.'
              : a.ending
                ? `Ends on ${day(a.renews)}. After that you are back on Pencils.`
                : `Paid by the ${a.every}. Next month’s pictures arrive on ${day(a.until)}.`}
          </p>
        </div>
        <dl>
          <div>
            <dt>Pictures</dt>
            <dd>
              {a.pictures_used} of {a.plan.pictures}
            </dd>
            <Meter label="Pictures used" value={a.pictures_used} max={a.plan.pictures} />
          </div>
          <div>
            <dt>Scripts</dt>
            <dd>
              {a.scripts_used} of {a.plan.scripts}
            </dd>
            <Meter label="Scripts used" value={a.scripts_used} max={a.plan.scripts} />
          </div>
          <div>
            <dt>Comics others can read</dt>
            <dd>{me.sharing.most === null ? me.sharing.used : `${me.sharing.used} of ${me.sharing.most}`}</dd>
            {me.sharing.most !== null && (
              <Meter label="Comics others can read" value={me.sharing.used} max={me.sharing.most} />
            )}
          </div>
          <div>
            <dt>Space for books</dt>
            <dd>
              {size(me.storage.used)} of {size(me.storage.most)}
            </dd>
            <Meter label="Space used" value={me.storage.used} max={me.storage.most} />
          </div>
        </dl>
      </section>
      <section className="stages">
        <header>
          <h2>Three stages of a comic</h2>
          <Choice
            label="Pay by"
            size="s"
            value={every}
            onChange={bill}
            options={[
              { id: 'month', name: 'Monthly' },
              { id: 'year', name: 'Yearly, two months free' },
            ]}
          />
        </header>
        <div className="strip">
          {sale.plans.map((p) => (
            <div key={p.id} className="stage-pic">
              <img src={`/app/art/plan-${p.id}.webp`} width="760" height="754" alt="" />
              {p.id === a.plan.id && <b className="box">You are here</b>}
            </div>
          ))}
        </div>
        <div className="plans">
          {sale.plans.map((p, i) => (
            <article key={p.id} className={cx(p.id === a.plan.id && 'mine')}>
              <h3>{p.name}</h3>
              <p className="price">
                {p.month ? (
                  <>
                    <b>{money(every === 'year' ? p.year / 12 : p.month)}</b> a month
                  </>
                ) : (
                  <b>Free</b>
                )}
              </p>
              <p className="soft">{p.words}</p>
              <ul>
                <li>
                  {p.published === null
                    ? 'Publish as many comics as you like'
                    : `Publish ${plural(p.published, 'comic')}`}
                </li>
                <li>
                  {p.month
                    ? `${p.pictures} pictures every month`
                    : `${p.pictures} pictures and ${p.scripts} scripts to try`}
                </li>
                {p.month > 0 && <li>{p.scripts} scripts every month</li>}
                <li>{size(p.storage_mb * 1e6)} for books</li>
                {!p.credit && <li>No “Made with Suddenly” on your page</li>}
              </ul>
              {button(p, i)}
              {every === 'year' && p.month > 0 && <small className="soft">{money(p.year)} once a year</small>}
            </article>
          ))}
        </div>
        {me.selling && me.legal && !paying && (
          <p className="soft small">
            A plan renews by itself until you stop it. For 14 days you can take it back and get all your money. See the{' '}
            <a href="/terms">terms</a>.
          </p>
        )}
        {!me.selling && <p className="soft small">Plans can’t be bought on this server yet: it has no payment keys.</p>}
      </section>
      {a.undo && <Withdraw plan={a.plan.name} until={a.undo} email={me.email} name={me.profile?.name ?? ''} />}
      <section className="other">
        <h2>Three ways to pay nothing for AI</h2>
        <ul>
          <li>
            <b>Make it yourself.</b> Photos, panels, looks and lettering never needed AI.
          </li>
          <li>
            <b>Use your agent.</b> Claude or Codex can write, draw simple art and letter with the subscription you have
            with them.
          </li>
          <li>
            <b>Bring a key.</b> Put your own OpenRouter key in the Mac app and pay them directly.
          </li>
        </ul>
      </section>
      {!!uses?.length && (
        <section className="history">
          <h2>Where they went</h2>
          <ul>
            {uses.map((u) => (
              <li key={u.id}>
                <span>{u.kind === 'picture' ? 'A picture' : 'A script'}</span>
                <span className="soft">for {FROM[u.source] ?? u.source}</span>
                <time className="soft">{when(u.created_at)}</time>
              </li>
            ))}
          </ul>
          {uses.length === 40 && <p className="soft small">The last {plural(40, 'one')}.</p>}
        </section>
      )}
    </div>
  )
}
