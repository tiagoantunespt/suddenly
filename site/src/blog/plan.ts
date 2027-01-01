// Spreads a story over the pages of a picture book. An empty line in the story turns the page.
import { one } from '../ui/env'

const safe = (s: string) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;')
const length = (s: string) => s.split(/\s+/).filter(Boolean).length

export const start = (el: HTMLElement) => {
  const story = one<HTMLTextAreaElement>('textarea', el),
    size = one<HTMLSelectElement>('[name=pages]', el),
    list = one('.spreads', el),
    note = one('.note', el)
  const show = () => {
    const n = Number(size.value),
      parts = story.value
        .split(/\n\s*\n/)
        .map((p) => p.trim())
        .filter(Boolean),
      // The title and the small print take three pages, and the last page stands alone.
      room = (n - 4) / 2 + 1
    const spread = (pages: string, words: string, more = '') =>
      `<li class="${more}"><span>${pages}</span><p>${words}</p></li>`
    list.innerHTML = [
      spread('1', 'Title', 'alone extra'),
      spread('2 and 3', 'Small print and dedication', 'extra'),
      ...Array.from({ length: room }, (_, i) => {
        const text = parts[i] ?? '',
          w = length(text),
          last = i === room - 1
        return spread(
          last ? `${n}` : `${4 + i * 2} and ${5 + i * 2}`,
          text ? `${safe(text.length > 90 ? `${text.slice(0, 88).trimEnd()}…` : text)}` : 'A picture on its own',
          `${last ? 'alone ' : ''}${w > 60 ? 'full' : w ? '' : 'empty'}`,
        )
      }),
    ].join('')
    const total = length(story.value),
      heavy = parts.slice(0, room).filter((p) => length(p) > 60).length
    note.textContent =
      `${total} ${total === 1 ? 'word' : 'words'} in ${parts.length} ${parts.length === 1 ? 'part' : 'parts'}. ` +
      (parts.length > room
        ? `This book has room for ${room}, so ${parts.length - room} won’t fit. Join a few, or take a longer book.`
        : heavy
          ? `${heavy === 1 ? 'One spread has' : `${heavy} spreads have`} more than 60 words. That is a lot to listen to before the page turns.`
          : parts.length < room
            ? `There is room for ${room - parts.length} more.`
            : 'It fits exactly.')
  }
  el.addEventListener('input', show)
  show()
}
