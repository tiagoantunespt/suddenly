import { type FormEvent, useEffect, useState } from 'react'
import { call, get, post, Trouble, words } from '../../lib/api'
import { Icon } from '../../ui/icons'
import { Button, complain, Dialog, Field, Input, Secret, say, Typed } from '../../ui/kit'
import { Top } from '../Shell'
import { googleTrouble, load, put, save, use, useLoaded, when } from '../store'

/** Needs the current password, or six numbers sent to the account's address. */
function Password({ onDone }: { onDone: () => void }) {
  const me = use('me')!,
    [byCode, setByCode] = useState(!me.password),
    [current, setCurrent] = useState(''),
    [code, setCode] = useState(''),
    [password, setPassword] = useState(''),
    [dev, setDev] = useState<string>(),
    [bad, setBad] = useState<unknown>(),
    [busy, wait] = useState(false)
  // Only a weak password is about the second field.
  const weak = bad instanceof Trouble && bad.code === 'weak',
    first = bad && !weak ? words(bad) : ''
  const send = async () => {
    setBad(undefined)
    try {
      setDev((await post<{ code?: string }>('/api/auth/start', { email: me.email })).code)
    } catch (e) {
      setBad(e)
    }
  }
  useEffect(() => {
    if (byCode) send()
  }, [byCode])
  const change = async (e: FormEvent) => {
    e.preventDefault()
    wait(true)
    setBad(undefined)
    try {
      await post('/api/me/password', byCode ? { password, code } : { password, current })
      say(me.password ? 'Your password is changed.' : 'Your password is set.')
      load('me')
      load('devices')
      onDone()
    } catch (x) {
      setBad(x)
      wait(false)
    }
  }
  return (
    <form className="stack" onSubmit={change}>
      {byCode ? (
        <Field
          label="Six numbers"
          error={first}
          hint={dev ? <>This is a test server and sends no email. Yours are {dev}.</> : `We sent them to ${me.email}.`}
        >
          {(id) => (
            <Input
              id={id}
              autoFocus
              required
              inputMode="numeric"
              autoComplete="one-time-code"
              maxLength={6}
              value={code}
              onChange={(e) => setCode(e.target.value.replace(/\D/g, ''))}
            />
          )}
        </Field>
      ) : (
        <Field label="Current password" error={first}>
          {(id) => (
            <Secret
              id={id}
              autoFocus
              required
              autoComplete="current-password"
              value={current}
              onChange={(e) => setCurrent(e.target.value)}
            />
          )}
        </Field>
      )}
      <Field
        label="New password"
        error={weak ? words(bad) : ''}
        hint={
          me.password
            ? 'Everything else that is signed in gets signed out, Macs too.'
            : 'At least 8 characters. A few words that don’t belong together work well.'
        }
      >
        {(id) => (
          <Secret
            id={id}
            required
            minLength={8}
            maxLength={200}
            autoComplete="new-password"
            value={password}
            onChange={(e) => setPassword(e.target.value)}
          />
        )}
      </Field>
      <div className="actions">
        {byCode ? (
          <Button kind="quiet" onClick={send}>
            Send again
          </Button>
        ) : (
          <Button kind="quiet" onClick={() => setByCode(true)}>
            I forgot it
          </Button>
        )}
        <Button kind="main" submit busy={busy}>
          {me.password ? 'Change it' : 'Set it'}
        </Button>
      </div>
    </form>
  )
}

export default function Settings() {
  const me = use('me')!,
    devices = useLoaded('devices'),
    [closing, close] = useState(false),
    [sure, setSure] = useState(''),
    [busy, wait] = useState(false),
    p = me.profile!,
    [choosing, choose] = useState(false),
    [google, setGoogle] = useState(false)
  useEffect(() => {
    const t = googleTrouble()
    if (t) complain(t)
    get<{ google: boolean }>('/api/auth/ways').then(
      (w) => setGoogle(w.google),
      () => {},
    )
  }, [])
  const part = async () => {
    try {
      await call('DELETE', '/api/me/google')
      put({ me: { ...me, google: null } })
      say('Google is disconnected.')
    } catch (e) {
      complain(words(e))
    }
  }
  const out = async (id: string, name: string) => {
    try {
      await call('DELETE', `/api/sessions/${id}`)
      if (id === me.session) {
        put({ me: null, books: undefined, site: undefined })
        return
      }
      say(`${name} is signed out.`)
      load('devices')
    } catch (e) {
      complain(words(e))
    }
  }
  const shut = async () => {
    wait(true)
    try {
      await call('DELETE', '/api/me')
      put({ me: null, books: undefined, site: undefined })
    } catch (e) {
      complain(words(e))
      wait(false)
    }
  }
  return (
    <div className="narrow settings">
      <Top trail={<b>Settings</b>} />
      <div className="page-head">
        <h1>Settings</h1>
      </div>
      <section className="rows">
        <div>
          <h2>You</h2>
        </div>
        <div className="stack">
          <Field label="Name" hint="On your covers and your page.">
            {(id) => (
              <Typed
                id={id}
                value={p.name}
                maxLength={60}
                onValue={(name) =>
                  name.trim() &&
                  save(`/rest/profiles?id=eq.${me.id}&select=id`, { name: name.trim() }, () =>
                    put({ me: { ...me, profile: { ...p, name: name.trim() } } }),
                  )
                }
              />
            )}
          </Field>
          <Field label="Address" hint="Other people link to it, so it stays as it is.">
            {(id) => <Input id={id} value={`${location.host}/@${p.handle}`} disabled />}
          </Field>
          <Field label="Email" hint="Where your sign-in numbers go. Nobody else sees it.">
            {(id) => <Input id={id} value={me.email} disabled />}
          </Field>
        </div>
      </section>
      <section className="rows">
        <div>
          <h2>Ways to sign in</h2>
          <p className="soft">The numbers by email always work, whatever else you set up.</p>
        </div>
        <ul className="devices">
          <li>
            <Icon name="mail" />
            <span>
              <b>Numbers by email</b>
              <small>{me.email}</small>
            </span>
          </li>
          <li>
            <Icon name="lock" />
            <span>
              <b>Password</b>
              <small>{me.password ? 'Set' : 'Not set'}</small>
            </span>
            <Button size="s" kind="quiet" onClick={() => choose(true)}>
              {me.password ? 'Change' : 'Set one'}
            </Button>
          </li>
          {(google || me.google) && (
            <li>
              <Icon name="globe" />
              <span>
                <b>Google</b>
                <small>{me.google ?? 'Not connected'}</small>
              </span>
              {me.google ? (
                <Button size="s" kind="quiet" onClick={part}>
                  Disconnect
                </Button>
              ) : (
                <Button size="s" kind="quiet" href="/api/auth/google?connect=1&then=/app/settings">
                  Connect
                </Button>
              )}
            </li>
          )}
        </ul>
      </section>
      <Dialog
        open={choosing}
        onClose={() => choose(false)}
        title={me.password ? 'Change your password' : 'Set a password'}
      >
        <Password onDone={() => choose(false)} />
      </Dialog>
      <section className="rows">
        <div>
          <h2>Signed in</h2>
          <p className="soft">Macs and browsers that can get to your shelf.</p>
        </div>
        <ul className="devices">
          {devices?.map((d) => (
            <li key={d.id}>
              <Icon name={d.kind === 'mac' ? 'mac' : 'globe'} />
              <span>
                <b>{d.name}</b>
                <small>{d.id === me.session ? 'This one' : `Last seen ${when(d.seen_at)}`}</small>
              </span>
              <Button size="s" kind="quiet" onClick={() => out(d.id, d.name)}>
                Sign out
              </Button>
            </li>
          ))}
        </ul>
      </section>
      <section className="rows">
        <div>
          <h2>Close your account</h2>
          <p className="soft">
            Everything here goes: your page, your books, their numbers, and your plan. Comics on your Mac stay.
          </p>
        </div>
        <div>
          <Button kind="danger" onClick={() => close(true)}>
            Close my account
          </Button>
        </div>
      </section>
      <Dialog
        open={closing}
        onClose={() => {
          close(false)
          setSure('')
        }}
        title="Close your account?"
      >
        <p>
          Your page and every book on it are deleted for good. Nobody can get them back, not even us.
          {me.allowance.plan.month > 0 && ' Your plan is cancelled today.'}
        </p>
        <Field label={`Type ${p.handle} if you mean it`}>
          {(id) => (
            <Input
              id={id}
              value={sure}
              autoCapitalize="none"
              spellCheck={false}
              onChange={(e) => setSure(e.target.value)}
            />
          )}
        </Field>
        <div className="actions">
          <Button onClick={() => close(false)}>Keep it</Button>
          <Button kind="danger" busy={busy} disabled={sure.trim().toLowerCase() !== p.handle} onClick={shut}>
            Close it for good
          </Button>
        </div>
      </Dialog>
      <p className="soft small bye">
        <button
          type="button"
          onClick={async () => {
            await post('/api/auth/out').catch(() => {})
            put({ me: null, books: undefined, site: undefined })
          }}
        >
          Sign out here
        </button>
        {me.legal && (
          <>
            <a href="/terms">Terms</a>
            <a href="/privacy">Privacy policy</a>
          </>
        )}
      </p>
    </div>
  )
}
