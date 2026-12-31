import { AnimatePresence, motion } from 'motion/react'
import { type FormEvent, useEffect, useRef, useState } from 'react'
import { get, post, Trouble, words } from '../../lib/api'
import { Icon } from '../../ui/icons'
import { Button, cx, Field, GoogleMark, Input, Secret } from '../../ui/kit'
import { Mark } from '../Mark'
import { googleTrouble, load, use } from '../store'

/** `choose` is a password for a new account or instead of a forgotten one. */
type Step = 'email' | 'password' | 'choose' | 'code' | 'name'
const SLUG = (s: string) =>
  s
    .toLowerCase()
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '')
    .slice(0, 30)

export function Six({ value, onChange, bad }: { value: string; onChange: (v: string) => void; bad: boolean }) {
  return (
    <div className={cx('six', bad && 'shake')}>
      <input
        id="code"
        autoFocus
        inputMode="numeric"
        autoComplete="one-time-code"
        maxLength={6}
        value={value}
        aria-label="The six numbers we sent you"
        onChange={(e) => onChange(e.target.value.replace(/\D/g, '').slice(0, 6))}
      />
      {Array.from({ length: 6 }, (_, i) => (
        <span key={i} aria-hidden="true" className={cx(i === value.length && 'here')}>
          {value[i]}
        </span>
      ))}
    </div>
  )
}

/** An ordinary night, until the numbers are right. */
export default function Signin() {
  const me = use('me'),
    [step, go] = useState<Step>(me && !me.profile ? 'name' : 'email'),
    [email, setEmail] = useState(''),
    [code, setCode] = useState(''),
    [dev, setDev] = useState<string>(),
    [busy, setBusy] = useState(false),
    [bad, setBad] = useState(googleTrouble)
  const [password, setPassword] = useState(''),
    [forgot, setForgot] = useState(false),
    [google, setGoogle] = useState(false),
    [legal, setLegal] = useState(false)
  const [name, setName] = useState(''),
    [handle, setHandle] = useState(''),
    [own, setOwn] = useState(false),
    [free, setFree] = useState<boolean | null>(null),
    lit = step === 'name',
    asked = useRef(0)
  const connecting = location.pathname.startsWith('/connect')
  const attempt = async (f: () => Promise<void>) => {
    setBusy(true)
    setBad('')
    try {
      await f()
    } catch (e) {
      setBad(words(e))
    } finally {
      setBusy(false)
    }
  }
  const to = (s: Step) => {
      setBad('')
      go(s)
    },
    chosen = password || undefined
  useEffect(() => {
    get<{ google: boolean; legal: boolean }>('/api/auth/ways').then(
      (w) => {
        setGoogle(w.google)
        setLegal(w.legal)
      },
      () => {},
    )
  }, [])
  const start = (e?: FormEvent) => {
    e?.preventDefault()
    attempt(async () => {
      const r = await post<{ code?: string }>('/api/auth/start', { email, password: chosen })
      setDev(r.code)
      setCode('')
      go('code')
    })
  }
  const finish = (c: string) =>
    attempt(async () => {
      try {
        await post('/api/auth/finish', { email, code: c, password: chosen })
      } catch (e) {
        setCode('')
        throw e
      }
      await load('me')
      go('name')
    })
  const enter = (e: FormEvent) => {
    e.preventDefault()
    attempt(async () => {
      await post('/api/auth/password', { email, password })
      await load('me')
      go('name')
    })
  }
  const emailField = (error: string, hint?: string) => (
    <Field label="Email" error={error} hint={hint}>
      {(id) => (
        <Input
          id={id}
          type="email"
          name="email"
          autoComplete="email"
          autoFocus={!email}
          required
          value={email}
          placeholder="you@example.com"
          onChange={(e) => setEmail(e.target.value)}
        />
      )}
    </Field>
  )
  useEffect(() => {
    if (code.length === 6 && !busy) finish(code)
  }, [code])
  useEffect(() => {
    if (!own) setHandle(SLUG(name))
  }, [name, own])
  useEffect(() => {
    setFree(null)
    if (handle.length < 3) return
    const n = ++asked.current,
      t = setTimeout(async () => {
        try {
          const r = await get<{ free: boolean }>(`/api/me/free/${handle}`)
          if (n === asked.current) setFree(r.free)
        } catch {
          /* Said when it is chosen. */
        }
      }, 260)
    return () => clearTimeout(t)
  }, [handle])
  const claim = (e: FormEvent) => {
    e.preventDefault()
    attempt(async () => {
      try {
        await post('/api/me/claim', { handle, name: name.trim() })
      } catch (x) {
        if (x instanceof Trouble && x.code === 'taken') setFree(false)
        throw x
      }
      await load('me')
    })
  }

  return (
    <div className="signin">
      <section className="form">
        <a className="brand" href="/">
          <Mark size={30} />
          <span>Suddenly</span>
        </a>
        <AnimatePresence mode="wait" initial={false}>
          <motion.div
            key={step}
            className="step"
            initial={{ opacity: 0, x: 22 }}
            animate={{ opacity: 1, x: 0 }}
            exit={{ opacity: 0, x: -22, transition: { duration: 0.12 } }}
            transition={{ type: 'spring', bounce: 0, duration: 0.4 }}
          >
            {step === 'email' && (
              <form onSubmit={start}>
                <h1>{connecting ? 'Connect your Mac' : 'Put your comics on the web'}</h1>
                <p>
                  {connecting
                    ? 'Sign in first. Then you can say yes to the Mac that asked.'
                    : 'A shelf of your own, a page you design, and a reader that goes panel by panel.'}
                </p>
                {google && (
                  <>
                    <a
                      className="btn plain l google"
                      href={`/api/auth/google?then=${encodeURIComponent(connecting || location.pathname === '/admin' ? location.pathname + location.search : '/app')}`}
                    >
                      <GoogleMark />
                      <span>Continue with Google</span>
                    </a>
                    <p className="or">
                      <span>or</span>
                    </p>
                  </>
                )}
                {emailField(bad, 'We send you six numbers to type in. No password needed.')}
                <div className="ways">
                  <Button kind="main" size="l" submit busy={busy}>
                    Send me the numbers
                  </Button>
                  <Button kind="quiet" onClick={() => to('password')}>
                    Use a password
                  </Button>
                </div>
              </form>
            )}
            {step === 'password' && (
              <form onSubmit={enter}>
                <h1>Welcome back</h1>
                <p>
                  {connecting
                    ? 'Sign in first. Then you can say yes to the Mac that asked.'
                    : 'Sign in with your password.'}
                </p>
                {emailField('')}
                <Field label="Password" error={bad}>
                  {(id) => (
                    <Secret
                      id={id}
                      name="password"
                      autoComplete="current-password"
                      autoFocus={!!email}
                      required
                      value={password}
                      onChange={(e) => setPassword(e.target.value)}
                    />
                  )}
                </Field>
                <div className="ways">
                  <Button kind="main" size="l" submit busy={busy}>
                    Sign in
                  </Button>
                  <Button
                    kind="quiet"
                    onClick={() => {
                      setForgot(true)
                      setPassword('')
                      to('choose')
                    }}
                  >
                    I forgot it
                  </Button>
                </div>
                <div className="again">
                  <Button
                    kind="quiet"
                    size="s"
                    icon="left"
                    onClick={() => {
                      setPassword('')
                      to('email')
                    }}
                  >
                    Another way
                  </Button>
                  <Button
                    kind="quiet"
                    size="s"
                    onClick={() => {
                      setForgot(false)
                      setPassword('')
                      to('choose')
                    }}
                  >
                    Make an account
                  </Button>
                </div>
              </form>
            )}
            {step === 'choose' && (
              <form onSubmit={start}>
                <h1>{forgot ? 'A new password' : 'Make an account'}</h1>
                <p>
                  {forgot
                    ? 'Choose one, then type the six numbers we send you. Everything else that is signed in gets signed out, Macs too.'
                    : 'Choose a password, then type the six numbers we send you, so we know the address is yours.'}
                </p>
                {emailField('')}
                <Field
                  label="New password"
                  error={bad}
                  hint="At least 8 characters. A few words that don’t belong together work well."
                >
                  {(id) => (
                    <Secret
                      id={id}
                      name="new-password"
                      autoComplete="new-password"
                      autoFocus={!!email}
                      required
                      minLength={8}
                      maxLength={200}
                      value={password}
                      onChange={(e) => setPassword(e.target.value)}
                    />
                  )}
                </Field>
                <div className="ways">
                  <Button kind="main" size="l" submit busy={busy}>
                    Send me the numbers
                  </Button>
                  <Button
                    kind="quiet"
                    onClick={() => {
                      setPassword('')
                      to('password')
                    }}
                  >
                    Back
                  </Button>
                </div>
              </form>
            )}
            {step === 'code' && (
              <form
                onSubmit={(e) => {
                  e.preventDefault()
                  if (code.length === 6) finish(code)
                }}
              >
                <h1>Six numbers, please</h1>
                <p>They are on their way to {email}.</p>
                <Six
                  value={code}
                  onChange={(c) => {
                    setBad('')
                    setCode(c)
                  }}
                  bad={!!bad}
                />
                {bad ? (
                  <p className="bad" role="alert">
                    {bad}
                  </p>
                ) : (
                  dev && (
                    <p className="dev">
                      This is a test server and sends no email. Yours are{' '}
                      <button type="button" onClick={() => setCode(dev)}>
                        {dev}
                      </button>
                    </p>
                  )
                )}
                <div className="again">
                  <Button kind="quiet" size="s" icon="left" onClick={() => to(chosen ? 'choose' : 'email')}>
                    Another email
                  </Button>
                  <Button kind="quiet" size="s" icon="turn" busy={busy} onClick={() => start()}>
                    Send again
                  </Button>
                </div>
              </form>
            )}
            {step === 'name' && (
              <form onSubmit={claim}>
                <h1>Who made this?</h1>
                <p>
                  Your name goes on your covers, and your address is where people find them. The name can change later.
                  The address can’t.
                </p>
                <Field label="Name">
                  {(id) => (
                    <Input
                      id={id}
                      autoFocus
                      required
                      maxLength={60}
                      value={name}
                      placeholder="The name on the cover"
                      onChange={(e) => setName(e.target.value)}
                    />
                  )}
                </Field>
                <Field
                  label="Address"
                  error={bad || (free === false ? 'Somebody has that one already.' : '')}
                  hint={
                    handle.length > 0 && handle.length < 3
                      ? 'At least three letters.'
                      : free
                        ? `${location.host}/@${handle} is yours if you want it.`
                        : 'Small letters, numbers and dashes.'
                  }
                >
                  {(id) => (
                    <div className="with" style={{ '--pad': '31px' } as object}>
                      <span>@</span>
                      <Input
                        id={id}
                        required
                        minLength={3}
                        maxLength={30}
                        value={handle}
                        autoCapitalize="none"
                        spellCheck={false}
                        onChange={(e) => {
                          setOwn(true)
                          setHandle(e.target.value.toLowerCase().replace(/[^a-z0-9-]/g, ''))
                        }}
                      />
                      {free && <Icon name="check" className="good" />}
                    </div>
                  )}
                </Field>
                <Button
                  kind="main"
                  size="l"
                  submit
                  busy={busy}
                  disabled={!name.trim() || handle.length < 3 || free === false}
                >
                  Open my shelf
                </Button>
              </form>
            )}
          </motion.div>
        </AnimatePresence>
        <p className="foot">
          The Mac app is free and works without an account. You only need one to publish, or to use our AI.
          {legal && (
            <>
              {' '}
              By making one you agree to the <a href="/terms">terms</a>. The <a href="/privacy">privacy policy</a> says
              what we keep.
            </>
          )}
        </p>
      </section>
      <section className={cx('scene', lit && 'lit')} aria-hidden="true">
        <div className="panel wide">
          <img src="/app/art/night.webp" alt="" />
          <p className="box">An ordinary night.</p>
        </div>
        <div className="panel left">
          <img src="/app/art/lamp.webp" alt="" />
          <b>KLANG!</b>
        </div>
        <div className="panel right">
          <img src="/app/art/startled.webp" alt="" />
        </div>
        <i className="flash" />
      </section>
    </div>
  )
}
