import { downloaded, look } from '../../../web/src/lib/pulse'
import { near } from '../ui/env'

/** The pieces an article can have that do something. Each is fetched shortly before it comes into view. */
const pieces: Record<string, () => Promise<{ start: (el: HTMLElement) => unknown }>> = {
  balloon: () => import('./balloon'),
  blank: () => import('./blank'),
  booklet: () => import('./booklet'),
  photo: () => import('./photo'),
  plan: () => import('./plan'),
  sizes: () => import('./sizes'),
  spine: () => import('./spine'),
  writing: () => import('./writing'),
}
for (const el of document.querySelectorAll<HTMLElement>('[data-live]')) {
  // Return in a text field would otherwise send the form to nobody.
  el.addEventListener('submit', (e) => e.preventDefault())
  near(el, async () => (await pieces[el.dataset.live!]()).start(el))
}

for (const el of document.querySelectorAll<HTMLElement>('.copy')) {
  const button = document.createElement('button')
  button.type = 'button'
  button.textContent = 'Copy'
  button.addEventListener('click', async () => {
    try {
      await navigator.clipboard.writeText(el.querySelector('pre')!.textContent!.trim())
      button.textContent = 'Copied'
    } catch {
      getSelection()?.selectAllChildren(el.querySelector('pre')!)
      button.textContent = 'Press ⌘C'
    }
    setTimeout(() => (button.textContent = 'Copy'), 2000)
  })
  el.append(button)
}

// Vite alone has nobody to tell.
if (!import.meta.env.DEV) {
  look(location.pathname)
  for (const a of document.querySelectorAll('[data-download]')) a.addEventListener('click', downloaded)
}
