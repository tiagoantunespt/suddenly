import { useEffect, useState, type FormEvent } from 'react'
import { get, post, words } from '../../lib/api'
import { Button, Field, Input, Loading } from '../../ui/kit'
import { Mark } from '../Mark'
import { toMac, use } from '../store'

const tidy = (s: string) => {
  const c = s
    .toUpperCase()
    .replace(/[^A-Z0-9]/g, '')
    .slice(0, 8)
  return c.length > 4 ? `${c.slice(0, 4)}-${c.slice(4)}` : c
}

/** Somebody’s Mac is asking. The code on both screens has to be the same. */
export default function Connect() {
  const me = use('me')!,
    [code, setCode] = useState(tidy(new URLSearchParams(location.search).get('code') ?? '')),
    [asked, ask] = useState<{ name: string; done: boolean } | null>(null),
    [bad, setBad] = useState(''),
    [busy, setBusy] = useState(false),
    [done, finish] = useState(false)
  const look = async (c: string) => {
    setBad('')
    setBusy(true)
    try {
      ask(await get(`/api/device/${c}`))
    } catch (e) {
      setBad(words(e))
    } finally {
      setBusy(false)
    }
  }
  useEffect(() => {
    if (code.length === 9) look(code)
  }, [])
  const yes = async () => {
    setBusy(true)
    try {
      await post(`/api/device/${code}/approve`)
      finish(true)
    } catch (e) {
      setBad(words(e))
    } finally {
      setBusy(false)
    }
  }
  return (
    <div className="whole connect">
      <div className="card-of">
        <Mark size={44} />
        {done || asked?.done ? (
          <>
            <h1>Connected</h1>
            <p>
              {asked?.name ?? 'Your Mac'} can publish to your shelf now. You can close this and go back to Suddenly.
            </p>
            <div className="both">
              <Button kind="main" onClick={() => toMac('open')}>
                Back to the app
              </Button>
              <Button href="/app">Go to your shelf</Button>
            </div>
          </>
        ) : asked ? (
          <>
            <h1>Is this your Mac?</h1>
            <p>
              <b>{asked.name}</b> wants to publish comics as {me.profile!.name} and use the pictures in your plan. Only
              say yes if its screen shows this code:
            </p>
            <p className="code">{code}</p>
            {bad && (
              <p className="bad" role="alert">
                {bad}
              </p>
            )}
            <div className="both">
              <Button kind="main" busy={busy} onClick={yes}>
                Yes, connect it
              </Button>
              <Button href="/app">No</Button>
            </div>
          </>
        ) : busy && !bad ? (
          <Loading />
        ) : (
          <form
            onSubmit={(e: FormEvent) => {
              e.preventDefault()
              look(code)
            }}
          >
            <h1>Connect your Mac</h1>
            <p>In Suddenly, open Settings, then Web, and press Connect. Type the code it shows here.</p>
            <Field label="Code" error={bad}>
              {(id) => (
                <Input
                  id={id}
                  autoFocus
                  value={code}
                  placeholder="ABCD-1234"
                  className="input big"
                  onChange={(e) => setCode(tidy(e.target.value))}
                />
              )}
            </Field>
            <Button kind="main" size="l" submit disabled={code.length < 9}>
              Find my Mac
            </Button>
          </form>
        )}
      </div>
    </div>
  )
}
