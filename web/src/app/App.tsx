import { lazy, Suspense, useEffect } from 'react'
import { Redirect, Route, Switch, useLocation } from 'wouter'
import { look } from '../lib/pulse'
import { Loading } from '../ui/kit'
import { Shell } from './Shell'
import { load, use } from './store'
import { Home } from './screens/Home'
import { Shelf } from './screens/Shelf'

const Signin = lazy(() => import('./screens/Signin')),
  Connect = lazy(() => import('./screens/Connect')),
  BookScreen = lazy(() => import('./screens/Book')),
  PageScreen = lazy(() => import('./screens/Page')),
  Agents = lazy(() => import('./screens/Agents')),
  Plan = lazy(() => import('./screens/Plan')),
  Settings = lazy(() => import('./screens/Settings')),
  Admin = lazy(() => import('./screens/Admin')),
  AdminPerson = lazy(() => import('./screens/AdminPerson'))

export function App() {
  const me = use('me'),
    [at] = useLocation()
  useEffect(() => {
    load('me')
  }, [])
  const there =
    me === undefined
      ? null
      : at.startsWith('/connect')
        ? '/connect'
        : !me?.profile
          ? '/signin'
          : at.startsWith('/admin')
            ? ''
            : at
  useEffect(() => {
    if (there !== null) look(there)
  }, [there])
  if (me === undefined)
    return (
      <div className="whole">
        <Loading label="Opening Suddenly" />
      </div>
    )
  if (at.startsWith('/connect'))
    return (
      <Suspense
        fallback={
          <div className="whole">
            <Loading />
          </div>
        }
      >
        {me?.profile ? <Connect /> : <Signin />}
      </Suspense>
    )
  if (!me?.profile)
    return (
      <Suspense
        fallback={
          <div className="whole">
            <Loading />
          </div>
        }
      >
        <Signin />
      </Suspense>
    )
  if (at === '/signin' || at === '/') return <Redirect to="/app" replace />
  return (
    <Shell>
      <Suspense fallback={<Loading />}>
        <Switch>
          <Route path="/app">
            <Home />
          </Route>
          <Route path="/app/shelf">
            <Shelf />
          </Route>
          <Route path="/app/books/:id">{(p) => <BookScreen key={p.id} id={p.id} />}</Route>
          <Route path="/app/page">
            <PageScreen />
          </Route>
          <Route path="/app/agents">
            <Agents />
          </Route>
          <Route path="/app/plan">
            <Plan />
          </Route>
          <Route path="/app/settings">
            <Settings />
          </Route>
          {me.admin && (
            <Route path="/admin">
              <Admin />
            </Route>
          )}
          {me.admin && <Route path="/admin/:handle">{(p) => <AdminPerson key={p.handle} handle={p.handle} />}</Route>}
          <Route>
            <Redirect to="/app" replace />
          </Route>
        </Switch>
      </Suspense>
    </Shell>
  )
}
