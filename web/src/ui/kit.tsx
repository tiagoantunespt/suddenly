import { AnimatePresence, motion } from 'motion/react'
import {
  type ButtonHTMLAttributes,
  cloneElement,
  type InputHTMLAttributes,
  type KeyboardEvent,
  type ReactElement,
  type ReactNode,
  type TextareaHTMLAttributes,
  useCallback,
  useEffect,
  useId,
  useLayoutEffect,
  useRef,
  useState,
} from 'react'
import { INKS } from '../book/look'
import { Icon, type IconName } from './icons'

export const cx = (...c: (string | false | null | undefined)[]) => c.filter(Boolean).join(' ')

type ButtonProps = Omit<ButtonHTMLAttributes<HTMLButtonElement>, 'type'> & {
  kind?: 'main' | 'plain' | 'quiet' | 'danger' | 'yellow'
  size?: 's' | 'm' | 'l'
  icon?: IconName
  busy?: boolean
  href?: string
  target?: string
  submit?: boolean
}
export function Button({
  kind = 'plain',
  size = 'm',
  icon,
  busy,
  href,
  target,
  submit,
  children,
  className,
  disabled,
  ...rest
}: ButtonProps) {
  const inner = (
    <>
      {icon && <Icon name={icon} size={size === 's' ? 16 : 18} />}
      {children && <span>{children}</span>}
      {busy && <i className="spin" aria-hidden="true" />}
    </>
  )
  const c = cx('btn', kind, size, !children && 'only', busy && 'busy', className)
  if (href)
    return (
      <a
        className={c}
        href={href}
        target={target}
        rel={target ? 'noreferrer' : undefined}
        aria-label={rest['aria-label']}
        title={rest.title}
        onClick={rest.onClick as never}
      >
        {inner}
      </a>
    )
  return (
    <button type={submit ? 'submit' : 'button'} className={c} disabled={disabled || busy} {...rest}>
      {inner}
    </button>
  )
}

export function Field({
  label,
  hint,
  error,
  children,
  row,
}: {
  label: string
  hint?: ReactNode
  error?: string
  children: (id: string) => ReactNode
  row?: boolean
}) {
  const id = useId()
  return (
    <div className={cx('field', row && 'row')}>
      <label htmlFor={id}>{label}</label>
      {children(id)}
      {error ? (
        <p className="bad" role="alert">
          {error}
        </p>
      ) : (
        hint && <p className="hint">{hint}</p>
      )}
    </div>
  )
}
export const Input = (p: InputHTMLAttributes<HTMLInputElement>) => <input className="input" {...p} />
/** A password, which can be looked at. */
export function Secret(p: InputHTMLAttributes<HTMLInputElement>) {
  const [seen, see] = useState(false)
  return (
    <div className="secret">
      <Input {...p} type={seen ? 'text' : 'password'} autoCapitalize="none" spellCheck={false} />
      <button
        type="button"
        aria-pressed={seen}
        aria-label={seen ? 'Hide the password' : 'Show the password'}
        onClick={() => see(!seen)}
      >
        {seen ? 'Hide' : 'Show'}
      </button>
    </div>
  )
}
/** Google asks for its own mark in its own colors on buttons like this one. */
export const GoogleMark = () => (
  <svg className="g" viewBox="0 0 48 48" width="18" height="18" aria-hidden="true">
    <path
      fill="#EA4335"
      d="M24 9.5c3.54 0 6.71 1.22 9.21 3.6l6.85-6.85C35.9 2.38 30.47 0 24 0 14.62 0 6.51 5.38 2.56 13.22l7.98 6.19C12.43 13.72 17.74 9.5 24 9.5z"
    />
    <path
      fill="#4285F4"
      d="M46.98 24.55c0-1.57-.15-3.09-.38-4.55H24v9.02h12.94c-.58 2.96-2.26 5.48-4.78 7.18l7.73 6c4.51-4.18 7.09-10.36 7.09-17.65z"
    />
    <path
      fill="#FBBC05"
      d="M10.53 28.59c-.48-1.45-.76-2.99-.76-4.59s.27-3.14.76-4.59l-7.98-6.19C.92 16.46 0 20.12 0 24c0 3.88.92 7.54 2.56 10.78l7.97-6.19z"
    />
    <path
      fill="#34A853"
      d="M24 48c6.48 0 11.93-2.13 15.89-5.81l-7.73-6c-2.15 1.45-4.92 2.3-8.16 2.3-6.26 0-11.57-4.22-13.47-9.91l-7.98 6.19C6.51 42.62 14.62 48 24 48z"
    />
  </svg>
)
export function Area({ value, least = 2, ...p }: TextareaHTMLAttributes<HTMLTextAreaElement> & { least?: number }) {
  const el = useRef<HTMLTextAreaElement>(null)
  useLayoutEffect(() => {
    const e = el.current!
    e.style.height = 'auto'
    e.style.height = `${e.scrollHeight + 2}px`
  }, [value])
  return <textarea ref={el} className="input" rows={least} value={value} {...p} />
}

/** Writes while you type, and tells everyone else a moment later. */
export function Typed({
  value,
  onValue,
  area,
  least,
  wait = 0,
  ...p
}: { value: string; onValue: (v: string) => void; area?: boolean; least?: number; wait?: number } & Omit<
  InputHTMLAttributes<HTMLInputElement> & TextareaHTMLAttributes<HTMLTextAreaElement>,
  'value' | 'onChange'
>) {
  const [text, set] = useState(value),
    typing = useRef(false),
    timer = useRef(0),
    latest = useRef(onValue)
  latest.current = onValue
  useEffect(() => {
    if (!typing.current) set(value)
  }, [value])
  const props = {
    ...p,
    value: text,
    onFocus: () => {
      typing.current = true
    },
    onBlur: () => {
      typing.current = false
      if (text !== value) latest.current(text)
    },
    onChange: (e: { target: { value: string } }) => {
      const v = e.target.value
      set(v)
      clearTimeout(timer.current)
      if (wait) timer.current = window.setTimeout(() => latest.current(v), wait)
      else latest.current(v)
    },
  }
  return area ? (
    <Area {...(props as object)} least={least} value={text} />
  ) : (
    <Input {...(props as object)} value={text} />
  )
}

export function Tabs<T extends string>({
  tabs,
  value,
  onChange,
  label,
}: {
  tabs: { id: T; name: string; count?: number }[]
  value: T
  onChange: (id: T) => void
  label: string
}) {
  const group = useId(),
    keys = (e: KeyboardEvent) => {
      const i = tabs.findIndex((t) => t.id === value),
        n = e.key === 'ArrowRight' ? i + 1 : e.key === 'ArrowLeft' ? i - 1 : -9
      if (n === -9) return
      e.preventDefault()
      const t = tabs[(n + tabs.length) % tabs.length]
      onChange(t.id)
      ;(e.currentTarget.querySelector(`[data-tab="${t.id}"]`) as HTMLElement)?.focus()
    }
  return (
    <div className="tabs" role="tablist" aria-label={label} onKeyDown={keys}>
      {tabs.map((t) => (
        <button
          key={t.id}
          data-tab={t.id}
          role="tab"
          type="button"
          aria-selected={t.id === value}
          tabIndex={t.id === value ? 0 : -1}
          onClick={() => onChange(t.id)}
        >
          {t.name}
          {t.count !== undefined && <small>{t.count}</small>}
          {t.id === value && (
            <motion.i layoutId={group} transition={{ type: 'spring', bounce: 0.12, duration: 0.42 }} />
          )}
        </button>
      ))}
    </div>
  )
}

export function Choice<T extends string | number>({
  options,
  value,
  onChange,
  label,
  size = 'm',
}: {
  options: { id: T; name: ReactNode; title?: string }[]
  value: T
  onChange: (id: T) => void
  label: string
  size?: 's' | 'm'
}) {
  const group = useId()
  return (
    <div className={cx('choice', size)} role="radiogroup" aria-label={label}>
      {options.map((o) => (
        <button
          key={o.id}
          type="button"
          role="radio"
          aria-checked={o.id === value}
          title={o.title}
          aria-label={o.title}
          onClick={() => onChange(o.id)}
        >
          {o.id === value && <motion.i layoutId={group} transition={{ type: 'spring', bounce: 0.15, duration: 0.4 }} />}
          <span>{o.name}</span>
        </button>
      ))}
    </div>
  )
}

export function Switch({ on, onChange, label }: { on: boolean; onChange: (on: boolean) => void; label: string }) {
  return (
    <button
      type="button"
      role="switch"
      aria-checked={on}
      aria-label={label}
      className="switch"
      onClick={() => onChange(!on)}
    >
      <i />
    </button>
  )
}

export function Slider({
  value,
  min,
  max,
  step = 0.01,
  onChange,
  label,
}: {
  value: number
  min: number
  max: number
  step?: number
  onChange: (v: number) => void
  label: string
}) {
  return (
    <input
      type="range"
      className="slider"
      min={min}
      max={max}
      step={step}
      value={value}
      aria-label={label}
      style={{ '--at': `${((value - min) / (max - min)) * 100}%` } as object}
      onChange={(e) => onChange(+e.target.value)}
    />
  )
}

export function Colors({
  value,
  onChange,
  label,
  inks = INKS,
}: {
  value: string
  onChange: (c: string) => void
  label: string
  inks?: string[]
}) {
  const own = !inks.includes(value.toLowerCase())
  return (
    <div className="colors" role="group" aria-label={label}>
      {inks.map((c) => (
        <button
          key={c}
          type="button"
          style={{ '--c': c } as object}
          aria-label={c}
          aria-pressed={c === value.toLowerCase()}
          onClick={() => onChange(c)}
        />
      ))}
      <label className={cx('own', own && 'on')} style={{ '--c': value } as object} title="Any color">
        <input
          type="color"
          value={value}
          aria-label={`${label}, any color`}
          onChange={(e) => onChange(e.target.value)}
        />
      </label>
    </div>
  )
}

export function Meter({ value, max, label }: { value: number; max: number; label: string }) {
  const k = max ? Math.min(1, value / max) : 0
  return (
    <div
      className={cx('meter', k > 0.9 && 'low')}
      role="meter"
      aria-valuenow={value}
      aria-valuemin={0}
      aria-valuemax={max}
      aria-label={label}
    >
      <i style={{ transform: `scaleX(${k})` }} />
    </div>
  )
}

export type Item =
  { name: string; icon?: IconName; onPick?: () => void; href?: string; danger?: boolean; on?: boolean } | '-'
export function Menu({
  items,
  children,
  align = 'end',
  up,
  label,
}: {
  items: Item[]
  /** The button that opens it. */
  children: ReactElement<ButtonHTMLAttributes<HTMLButtonElement>>
  align?: 'start' | 'end'
  up?: boolean
  label: string
}) {
  const [open, set] = useState(false),
    el = useRef<HTMLDivElement>(null)
  useEffect(() => {
    if (!open) return
    const away = (e: Event) => {
      if (!el.current?.contains(e.target as Node)) set(false)
    }
    addEventListener('pointerdown', away)
    ;(
      el.current?.querySelector<HTMLElement>('.menu [aria-checked=true]') ??
      el.current?.querySelector<HTMLElement>('.menu [role^=menuitem]')
    )?.focus()
    return () => removeEventListener('pointerdown', away)
  }, [open])
  const keys = (e: KeyboardEvent) => {
    if (!open) return
    const all = [...el.current!.querySelectorAll<HTMLElement>('.menu [role^=menuitem]')],
      i = all.indexOf(document.activeElement as HTMLElement)
    if (e.key === 'Escape') {
      e.stopPropagation()
      set(false)
      el.current!.querySelector<HTMLElement>('button')?.focus()
    }
    if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
      e.preventDefault()
      all[(i + (e.key === 'ArrowDown' ? 1 : -1) + all.length) % all.length]?.focus()
    }
  }
  return (
    <div className="menu-of" ref={el} onKeyDown={keys}>
      <div className="menu-button">
        {cloneElement(children, { onClick: () => set((o) => !o), 'aria-haspopup': 'menu', 'aria-expanded': open })}
      </div>
      <AnimatePresence>
        {open && (
          <motion.div
            className={cx('menu', align, up && 'up')}
            role="menu"
            aria-label={label}
            onPointerMove={(e) => {
              const at = (e.target as HTMLElement).closest<HTMLElement>('[role^=menuitem]')
              if (at !== document.activeElement) at?.focus({ preventScroll: true })
            }}
            initial={{ opacity: 0, scale: 0.96, y: up ? 6 : -6 }}
            animate={{ opacity: 1, scale: 1, y: 0 }}
            exit={{ opacity: 0, transition: { duration: 0.08 } }}
            transition={{ type: 'spring', bounce: 0.1, duration: 0.24 }}
          >
            {items.map((x, i) =>
              x === '-' ? (
                <hr key={i} />
              ) : x.href ? (
                <a key={i} role="menuitem" href={x.href} onClick={() => set(false)}>
                  {x.icon && <Icon name={x.icon} size={18} />}
                  {x.name}
                </a>
              ) : (
                <button
                  key={i}
                  type="button"
                  role={x.on === undefined ? 'menuitem' : 'menuitemradio'}
                  aria-checked={x.on}
                  className={cx(x.danger && 'danger')}
                  onClick={() => {
                    set(false)
                    x.onPick?.()
                  }}
                >
                  {x.icon && <Icon name={x.icon} size={18} />}
                  {x.name}
                  {x.on && <Icon name="check" size={16} className="on" />}
                </button>
              ),
            )}
          </motion.div>
        )}
      </AnimatePresence>
    </div>
  )
}

export function Dialog({
  open,
  onClose,
  title,
  children,
  wide,
}: {
  open: boolean
  onClose: () => void
  title: string
  children: ReactNode
  wide?: boolean
}) {
  const el = useRef<HTMLDialogElement>(null),
    id = useId()
  useEffect(() => {
    const d = el.current!
    if (open && !d.open) d.showModal()
    if (!open && d.open) d.close()
  }, [open])
  return (
    <dialog
      ref={el}
      className={cx('dialog', wide && 'wide')}
      aria-labelledby={id}
      onClose={onClose}
      onClick={(e) => {
        if (e.target === el.current) onClose()
      }}
    >
      {open && (
        <div className="inside">
          <header>
            <h2 id={id}>{title}</h2>
            <Button kind="quiet" size="s" icon="close" aria-label="Close" onClick={onClose} />
          </header>
          {children}
        </div>
      )}
    </dialog>
  )
}

// MARK: Things said at the foot of the screen, the way a narrator would.
type Said = { id: number; text: string; bad?: boolean; undo?: () => void; about?: string }
let tell: (s: Said) => void = () => {},
  count = 0
/** `about` replaces what was last said about the same thing, instead of piling up. */
export const say = (text: string, undo?: () => void, about?: string) => tell({ id: ++count, text, undo, about })
export const complain = (text: string) => tell({ id: ++count, text, bad: true })
export function Narrator() {
  const [all, set] = useState<Said[]>([])
  useEffect(() => {
    tell = (s) => {
      set((a) => [...a.filter((x) => !s.about || x.about !== s.about).slice(-2), s])
      setTimeout(() => set((a) => a.filter((x) => x.id !== s.id)), s.undo ? 8000 : s.bad ? 7000 : 3200)
    }
    return () => {
      tell = () => {}
    }
  }, [])
  return (
    <div className="narrator" role="status" aria-live="polite">
      <AnimatePresence>
        {all.map((s) => (
          <motion.p
            key={s.id}
            layout
            className={cx(s.bad && 'bad')}
            initial={{ opacity: 0, y: 26, rotate: 3, scale: 0.9 }}
            animate={{ opacity: 1, y: 0, rotate: -0.8, scale: 1 }}
            exit={{ opacity: 0, y: 10, transition: { duration: 0.15 } }}
            transition={{ type: 'spring', bounce: 0.35, duration: 0.45 }}
          >
            {s.text}
            {s.undo && (
              <button
                type="button"
                onClick={() => {
                  s.undo!()
                  set((a) => a.filter((x) => x.id !== s.id))
                }}
              >
                Undo
              </button>
            )}
          </motion.p>
        ))}
      </AnimatePresence>
    </div>
  )
}

export function useCopy() {
  const [done, set] = useState(false)
  const copy = useCallback(async (text: string) => {
    try {
      await navigator.clipboard.writeText(text)
      set(true)
      setTimeout(() => set(false), 1600)
    } catch {
      complain('Your browser didn’t allow copying.')
    }
  }, [])
  return [done, copy] as const
}
export function Copy({ text, children = 'Copy', ...p }: { text: string } & ButtonProps) {
  const [done, copy] = useCopy()
  return (
    <Button {...p} icon={done ? 'check' : 'copy'} onClick={() => copy(text)}>
      {children === null ? undefined : done ? 'Copied' : children}
    </Button>
  )
}

export const Loading = ({ label = 'Loading' }: { label?: string }) => (
  <div className="loading" role="status" aria-label={label}>
    <i />
    <i />
    <i />
  </div>
)

export function Nothing({
  title,
  children,
  art = 'cat-sticker-360',
}: {
  title: string
  children?: ReactNode
  art?: string
}) {
  return (
    <div className="nothing">
      <img src={`/app/art/${art}.webp`} width="180" height="180" alt="" />
      <h2>{title}</h2>
      {children}
    </div>
  )
}
