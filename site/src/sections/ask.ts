// A real page an agent made, step by step, from the sentence on the left.
import gsap from 'gsap'
import { all, one, quiet, soon } from '../ui/env'
import { balloon } from '../ui/balloon'

/** Where the page has its panels, in fractions of its size. */
const panels = [
  [0.045, 0.029, 0.91, 0.316],
  [0.045, 0.35, 0.454, 0.301],
  [0.51, 0.35, 0.445, 0.301],
  [0.045, 0.656, 0.91, 0.316],
]

export const ask = () => {
  const el = one('.ask'),
    said = one('.said p', el),
    tabs = all<HTMLButtonElement>('[role=tab]', el),
    sheets = all('[role=tabpanel]', el),
    stack = one('.sheets', el),
    D = quiet.matches ? 0 : 1
  let on = tabs.length - 1,
    run = 0,
    timer: gsap.core.Tween | undefined
  balloon(said, { kind: 'speech', to: (w, h) => ({ x: w * 0.04, y: h + 58 }), seed: 5, unit: 22, bend: -0.35 })

  const show = async (i: number) => {
    if (i === on) return
    const mine = ++run,
      img = one<HTMLImageElement>('img', sheets[i]),
      forward = i > on
    on = i
    tabs.forEach((t, k) => {
      t.setAttribute('aria-selected', `${k === i}`)
      t.tabIndex = k === i ? 0 : -1
    })
    await soon(img)
    if (mine !== run) return
    all('.piece', stack).forEach((p) => p.remove())
    const done = () => {
      sheets.forEach((s, k) => s.classList.toggle('on', k === i))
      all('.piece', stack).forEach((p) => p.remove())
    }
    if (!D || !forward) {
      done()
      return
    }
    // Going on, the page changes panel by panel, in reading order.
    const pieces = panels.map(([x, y, w, h]) => {
      const p = document.createElement('i')
      p.className = 'piece'
      p.style.cssText = `left:${x * 100}%;top:${y * 100}%;width:${w * 100}%;height:${h * 100}%;background-image:url("${img.currentSrc}");background-size:${100 / w}% ${100 / h}%;background-position:${(x / (1 - w)) * 100}% ${(y / (1 - h)) * 100}%`
      return p
    })
    stack.append(...pieces)
    gsap.fromTo(
      pieces,
      { scale: 0.6, opacity: 0, rotate: (k) => (k % 2 ? 4 : -4) },
      {
        scale: 1,
        opacity: 1,
        rotate: 0,
        duration: 0.5,
        ease: 'back.out(1.5)',
        stagger: 0.11,
        onComplete: () => {
          if (mine === run) done()
        },
      },
    )
  }
  const stop = () => {
    timer?.kill()
    timer = undefined
  }
  tabs.forEach((t, i) => {
    t.tabIndex = i === on ? 0 : -1
    t.addEventListener('click', () => {
      stop()
      void show(i)
    })
    t.addEventListener('keydown', (e) => {
      const k = {
        ArrowDown: (i + 1) % tabs.length,
        ArrowRight: (i + 1) % tabs.length,
        ArrowUp: (i + tabs.length - 1) % tabs.length,
        ArrowLeft: (i + tabs.length - 1) % tabs.length,
        Home: 0,
        End: tabs.length - 1,
      }[e.key]
      if (k === undefined) return
      e.preventDefault()
      stop()
      tabs[k].focus({ preventScroll: true })
      void show(k)
    })
  })

  const copy = one<HTMLButtonElement>('.copy', el),
    code = one('code', el)
  copy.addEventListener('click', async () => {
    try {
      await navigator.clipboard.writeText(code.textContent!)
      copy.textContent = 'Copied'
    } catch {
      getSelection()!.selectAllChildren(code)
      copy.textContent = 'Press ⌘C'
    }
    setTimeout(() => {
      copy.textContent = 'Copy'
    }, 1800)
  })
  if (!D) return

  // The sentence types itself, then the page goes through its four states and stays on the last one.
  void show(0)
  const words = said.lastChild as Text,
    text = words.data,
    live = document.createElement('span'),
    rest = document.createElement('span')
  rest.style.opacity = '0'
  live.append(text.slice(0, 0))
  rest.append(text)
  const both = document.createElement('span')
  both.setAttribute('aria-hidden', 'true')
  both.append(live, rest)
  const whole = document.createElement('span')
  whole.className = 'away'
  whole.textContent = text
  words.replaceWith(whole, both)
  const type = { n: 0 }
  gsap.to(type, {
    n: text.length,
    duration: text.length * 0.021,
    ease: 'none',
    scrollTrigger: { trigger: said, start: 'top 80%', once: true },
    onUpdate: () => {
      const n = Math.round(type.n)
      live.textContent = text.slice(0, n)
      rest.textContent = text.slice(n)
    },
    onComplete: () => {
      both.replaceWith(text)
      whole.remove()
      if (on === 0 && run <= 1) go(1)
    },
  })
  const go = (i: number) => {
    timer = gsap.delayedCall(i === 1 ? 0.7 : 2.3, () => {
      void show(i)
      if (i < tabs.length - 1) go(i + 1)
    })
  }
  gsap.from(stack, {
    y: 150,
    rotate: 7,
    duration: 1.1,
    ease: 'back.out(1.2)',
    clearProps: 'transform',
    scrollTrigger: { trigger: stack, start: 'top 78%', once: true },
  })
}
