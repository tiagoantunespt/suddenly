// Makes the blog: an article is a file with its words, and this puts the page around them, when it is asked for or when the site is built.
import { existsSync, readdirSync, readFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import type { Plugin } from 'vite'
import { asked, home, json, plain, who } from '../about.ts'

const near = (path: string) => new URL(path, import.meta.url)
const read = (path: string) => readFileSync(near(path), 'utf8')

/** What stands at the top of an article, in a comment. */
type Head = {
  /** What it is called on the page. */
  title: string
  /** What it is called in a search: at most 60 letters, the words people look for first. */
  search: string
  /** What a search shows below that: 120 to 160 letters. */
  about: string
  /** The sentence or two below the title. */
  lead: string
  /** What is on its cover, for people who can’t see it. */
  cover: string
  shelf: 'writers' | 'families' | 'makers'
  /** The color of the wall its cover hangs on, and of the dots on that. */
  wall: string
  day: string
  changed?: string
  /** Which three come next. */
  next: string
}
export type Article = Head & { slug: string; words: string; minutes: number; dark: boolean }

/** The shelves, from top to bottom, and what stands on them from left to right. */
const shelves = {
  writers: {
    name: 'You wrote a book',
    about: 'Pictures and a cover for it, without drawing either.',
    books: ['illustrate-a-book-without-drawing', 'kdp-cover-size', 'make-a-picture-book'],
  },
  families: {
    name: 'For family and school',
    about: 'True stories, presents and homework, starring people you know.',
    books: [
      'photos-into-a-comic-book',
      'personalized-comic-book-gift',
      'social-story-with-photos',
      'comic-strip-school-project',
      'print-a-comic-at-home',
    ],
  },
  makers: {
    name: 'The craft',
    about: 'Scripts, balloons, pages and tools, for people who make comics.',
    books: [
      'comic-script-format',
      'speech-bubble-placement',
      'comic-book-page-size',
      'make-a-comic-with-claude-or-chatgpt',
      'comic-life-alternative',
    ],
  },
}

/** How large the pictures are, so nothing jumps when they arrive. Written by art/blog.mjs. */
const pictures = (): Record<string, [number, number, number[]]> => JSON.parse(read('./pictures.json'))

const quoted = (text: string) => text.replace(/&/g, '&amp;').replace(/"/g, '&quot;').replace(/</g, '&lt;')
const long = (day: string) =>
  new Date(`${day}T12:00:00Z`).toLocaleDateString('en-GB', { day: 'numeric', month: 'long', year: 'numeric' })

export const slugs = () =>
  readdirSync(near('.'), { withFileTypes: true })
    .filter((d) => d.isDirectory() && existsSync(near(`./${d.name}/index.html`)))
    .map((d) => d.name)
/** Every page of the blog, for Vite. */
export const pages = () => ['blog/index.html', ...slugs().map((s) => `blog/${s}/index.html`)]

/** Whether white reads better on this color than ink. */
const isDark = (hex: string) => {
  const [r, g, b] = [1, 3, 5].map((i) => (parseInt(hex.slice(i, i + 2), 16) / 255) ** 2.2)
  return 0.2126 * r + 0.7152 * g + 0.0722 * b < 0.2
}

const parse = (slug: string, text: string): Article => {
  const head = text.match(/^\s*<!--\n([\s\S]*?)\n-->\n/)
  if (!head) throw new Error(`${slug} doesn’t say what it is about.`)
  const facts = Object.fromEntries(
    head[1].split('\n').map((l) => [l.slice(0, l.indexOf(':')), l.slice(l.indexOf(':') + 1).trim()]),
  ) as unknown as Head
  for (const k of ['title', 'search', 'about', 'lead', 'cover', 'shelf', 'wall', 'day', 'next'] as const)
    if (!facts[k]) throw new Error(`${slug} has no “${k}”.`)
  // Searches cut off what is longer.
  if (facts.search.length > 60)
    throw new Error(`What ${slug} is called in a search is ${facts.search.length} letters long.`)
  if (facts.about.length < 110 || facts.about.length > 160)
    throw new Error(`What a search says about ${slug} is ${facts.about.length} letters long.`)
  const words = text.slice(head[0].length)
  return {
    ...facts,
    slug,
    words,
    minutes: Math.max(2, Math.round(plain(words).split(' ').length / 220)),
    dark: isDark(facts.wall.split(' ')[0]),
  }
}
/** All of them. While somebody is still writing, what isn’t there yet is no reason to stop. */
export const articles = (writing = false) => {
  const all = new Map(slugs().map((s) => [s, parse(s, read(`./${s}/index.html`))]))
  const listed = Object.values(shelves).flatMap((s) => s.books)
  for (const s of all.keys()) if (!listed.includes(s)) throw new Error(`${s} isn’t on any shelf in blog/build.ts.`)
  if (writing) return all
  for (const a of all.values()) {
    for (const n of a.next.split(' '))
      if (!all.has(n)) throw new Error(`After ${a.slug} comes ${n}, which isn’t there.`)
    for (const [, to, part] of a.words.matchAll(/href="(?:\/blog\/([\w-]+)\/)?(?:#([\w-]+))?"/g)) {
      const there = to ? all.get(to) : a
      if (!there || (part && !there.words.includes(`id="${part}"`)))
        throw new Error(`${a.slug} links to ${to ?? ''}#${part ?? ''}, which isn’t there.`)
    }
  }
  return all
}

/** <pic name="fence" alt="…" sizes="…"> becomes the picture in every size there is of it. */
const picture = (tag: string) => {
  const get = (k: string) => tag.match(new RegExp(`\\b${k}="([^"]*)"`))?.[1]
  const name = get('name')!,
    known = pictures()[name]
  if (!known) throw new Error(`There is no picture called ${name}. art/blog.mjs makes them.`)
  const [w, h, widths] = known,
    alt = get('alt')
  if (alt === undefined) throw new Error(`${name} doesn’t say what is in it.`)
  // A name with a folder in it is a picture the first page of the site has too.
  const file = name.includes('/') ? `/${name}` : `/blog/pictures/${name}`,
    set = (kind: string) => widths.map((x) => `${file}-${x}.${kind} ${x}w`).join(', '),
    sizes = get('sizes') ?? '(max-width: 860px) calc(100vw - 40px), 760px',
    top = Math.max(...widths)
  return `<picture><source type="image/avif" srcset="${set('avif')}" sizes="${sizes}"><img src="${file}-${top}.webp" srcset="${set('webp')}" sizes="${sizes}" width="${w}" height="${h}" alt="${alt}"${/\bfirst\b/.test(tag) ? ' fetchpriority="high"' : ' loading="lazy" decoding="async"'}></picture>`
}

const cover = (a: Article, alt: string, sizes: string, first = false) =>
  picture(`<pic name="cover-${a.slug}" alt="${quoted(alt)}" sizes="${sizes}"${first ? ' first' : ''}>`)

/** What a page says about itself to search engines, to other sites and to assistants. Most of it needs to know where the site is. */
const about = (
  url: string,
  at: { path: string; search: string; about: string; title: string; picture: string; alt: string; article?: Article },
  data: unknown[],
) => {
  const { article: a } = at
  return `<title>${quoted(at.search)}</title>
<meta name="description" content="${quoted(at.about)}">
<meta property="og:type" content="${a ? 'article' : 'website'}">
<meta property="og:site_name" content="Suddenly">
<meta property="og:title" content="${quoted(at.title)}">
<meta property="og:description" content="${quoted(at.about)}">
<meta property="og:image" content="${url}${at.picture}">
<meta property="og:image:width" content="1200">
<meta property="og:image:height" content="630">
<meta property="og:image:alt" content="${quoted(at.alt)}">
<meta name="twitter:card" content="summary_large_image">${
    a
      ? `\n<meta property="article:published_time" content="${a.day}">\n<meta property="article:modified_time" content="${a.changed ?? a.day}">`
      : ''
  }
<link rel="alternate" type="application/rss+xml" title="The Suddenly blog" href="/blog/feed.xml">${
    url
      ? `\n<link rel="canonical" href="${url}${at.path}">\n<meta property="og:url" content="${url}${at.path}">\n${data.map(json).join('\n')}`
      : ''
  }`
}
const crumbs = (url: string, ...steps: [string, string][]) => ({
  '@context': 'https://schema.org',
  '@type': 'BreadcrumbList',
  itemListElement: steps.map(([name, path], i) => ({
    '@type': 'ListItem',
    position: i + 1,
    name,
    item: `${url}${path}`,
  })),
})

const frame = (o: { head: string; body: string; classes: string; here?: boolean }) => `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
${o.head}
<meta name="theme-color" content="#14121a">
<link rel="icon" href="/icon-32.png" type="image/png" sizes="32x32">
<link rel="apple-touch-icon" href="/icon-180.png">
<link rel="preload" href="/fonts/letters-bold.woff2" as="font" type="font/woff2" crossorigin>
<link rel="preload" href="/fonts/boom.woff2" as="font" type="font/woff2" crossorigin>
<link rel="stylesheet" href="/src/styles/blog.css">
</head>
<body class="${o.classes}">
<a class="skip" href="#content">Skip to the content</a>

<header class="top">
  <a class="home" href="/"><img src="/icon-180.png" width="44" height="44" alt=""><span>Suddenly</span></a>
  <nav aria-label="Suddenly">
    <a href="/blog/"${o.here ? ' aria-current="page"' : ''}>Blog</a>
    <a href="/#app">The app</a>
    <a href="/#plans">Prices</a>
    <a class="get" href="{{file}}" data-download>Download</a>
  </nav>
</header>

<main id="content">
${o.body}
</main>

<footer class="credits">
  <p><b>Suddenly</b> is a free and open source comic maker for the Mac. Every cover on this blog was lettered in it.</p>
  <p><a href="/">Home</a> <a href="/blog/">Blog</a> <a href="/blog/feed.xml">Feed</a> <a href="https://github.com/tiagoantunespt/suddenly">Source</a> <span data-legal hidden><a href="/terms">Terms</a> <a href="/privacy">Privacy</a></span></p>
</footer>

<script type="module" src="/src/blog/page.ts"></script>
</body>
</html>
`

const invitation = `<section class="panel make-one" aria-labelledby="make-one">
  <div class="frame"><div class="art"><i class="tone foot"></i></div></div>
  <div class="inside">
    <h2 class="title" id="make-one">Your turn.</h2>
    <p class="lead">Suddenly turns photos and a script into a finished comic, a picture book or a cover. It is free, and your photos stay on your Mac.</p>
    <p><a class="btn" href="{{file}}" data-download><span>Download for Mac</span></a></p>
    <p class="fine">{{fine}}</p>
  </div>
</section>`

/** An article on a shelf: its cover stands on a plank, and a label below says what it is about. */
const item = (a: Article, sizes: string, first = false) => `<li>
      <a class="issue" href="/blog/${a.slug}/">
        <div class="floppy">${cover(a, '', sizes, first)}</div>
        <div class="label"><h3>${a.title}</h3><p>${a.lead}</p></div>
      </a>
    </li>`

/** An article with its page around it. */
const article = (a: Article, all: Map<string, Article>, url: string) => {
  const body = a.words.replace(/<pic [^>]+>/g, picture),
    parts = [...body.matchAll(/<section[^>]*\bid="([^"]+)"[^>]*>\s*<h2[^>]*>([\s\S]*?)<\/h2>/g)],
    [wall, dots] = a.wall.split(' '),
    path = `/blog/${a.slug}/`
  const head = about(
    url,
    {
      path,
      search: a.search,
      about: a.about,
      title: a.title,
      picture: `/blog/pictures/share-${a.slug}.jpg`,
      alt: a.cover,
      article: a,
    },
    [
      {
        '@context': 'https://schema.org',
        '@type': 'BlogPosting',
        headline: a.title,
        description: a.about,
        image: [`${url}/blog/pictures/share-${a.slug}.jpg`],
        datePublished: a.day,
        dateModified: a.changed ?? a.day,
        author: who(url),
        publisher: who(url),
        mainEntityOfPage: `${url}${path}`,
        inLanguage: 'en',
      },
      crumbs(url, ['Suddenly', '/'], ['Blog', '/blog/'], [a.title, path]),
      ...asked(body),
    ],
  )
  return frame({
    head,
    classes: 'article',
    body: `<section class="panel opening${a.dark ? ' dark' : ''}" style="--wall:${wall};--dots-on-it:${dots}" aria-labelledby="title">
  <div class="frame"><div class="art"><i class="tone foot"></i></div></div>
  <div class="inside">
    <div>
      <h1 class="title" id="title">${a.title}</h1>
      <p class="lead">${a.lead}</p>
      <p class="box"><time datetime="${a.changed ?? a.day}">${long(a.changed ?? a.day)}</time>, ${a.minutes} minutes to read</p>
    </div>
    <div class="floppy">${cover(a, a.cover, '(max-width: 760px) 58vw, 360px', true)}</div>
  </div>
</section>

<div class="columns">
<nav class="toc" aria-label="On this page">
  <ol>
${parts.map(([, id, h]) => `    <li><a href="#${id}">${h}</a></li>`).join('\n')}
  </ol>
</nav>
<article>
${body.trim()}
</article>
</div>

${invitation}

<section class="next" aria-labelledby="next">
  <h2 id="next">Next on the shelf</h2>
  <ul class="issues">
    ${a.next
      .split(' ')
      .flatMap((n) => all.get(n) ?? [])
      .map((n) => item(n, '(max-width: 760px) 42vw, 300px'))
      .join('\n    ')}
  </ul>
</section>`,
  })
}

/** <!-- shelf: … --> on the first page becomes the articles it names. */
const shelf = (html: string, all: Map<string, Article>) =>
  html.replace(/<!-- shelf: ([\w -]+) -->/, (_, names: string) =>
    names
      .split(' ')
      .flatMap((n) => {
        const a = all.get(n)
        if (!a) throw new Error(`The first page shows ${n}, which isn’t there.`)
        return item(a, '(max-width: 760px) 42vw, (max-width: 1180px) 29vw, 17vw')
      })
      .join('\n    '),
  )

/** The robot runs the shop, and it knows what shopkeepers usually say. */
const keeper = `<li class="keeper"><p><svg viewBox="0 0 260 150" aria-hidden="true"><path d="M130 4C204 4 256 30 256 66C256 98 214 122 156 127C152 138 148 144 138 149C138 142 137 136 132 128C58 129 4 102 4 66C4 30 56 4 130 4z" fill="#fff" stroke="#14121a" stroke-width="4" stroke-linejoin="round"/></svg><span>Read as long as you like. This <em>is</em> a library.</span></p><picture><source type="image/avif" srcset="/art/robot-sticker-360.avif 360w, /art/robot-sticker-760.avif 760w" sizes="300px"><img src="/art/robot-sticker-760.webp" width="760" height="760" alt="" loading="lazy"></picture></li>`

/** The wall all the covers hang on. `words` is what index.html says above them. */
const wall = (words: string, all: Map<string, Article>, url: string) => {
  const list = Object.values(shelves).flatMap((s) => s.books.flatMap((b) => all.get(b) ?? []))
  const head = about(
    url,
    {
      path: '/blog/',
      search: 'The Suddenly blog: make comics, picture books and covers',
      about:
        'Guides to making comics, picture books and book covers on a Mac: for writers, families and teachers, with free tools you can use right on the page.',
      title: 'The Suddenly blog',
      picture: '/blog/pictures/share-blog.jpg',
      alt: 'A shelf of comic covers made in Suddenly',
    },
    [
      {
        '@context': 'https://schema.org',
        '@type': 'Blog',
        name: 'The Suddenly blog',
        url: `${url}/blog/`,
        publisher: who(url),
        blogPost: list.map((a) => ({
          '@type': 'BlogPosting',
          headline: a.title,
          url: `${url}/blog/${a.slug}/`,
          datePublished: a.day,
          dateModified: a.changed ?? a.day,
        })),
      },
      crumbs(url, ['Suddenly', '/'], ['Blog', '/blog/']),
    ],
  )
  return frame({
    head,
    classes: 'wall',
    here: true,
    body: `${words.trim()}

${Object.entries(shelves)
  .map(
    ([id, s], i) => `<section class="panel shelf ${id}" aria-labelledby="${id}">
  <div class="frame"><div class="art"><i class="tone"></i></div></div>
  <div class="inside">
    <div class="tag"><h2 class="box" id="${id}">${s.name}</h2><p>${s.about}</p></div>
    <ul class="issues">
    ${s.books
      .flatMap((b) => all.get(b) ?? [])
      .map((a) => item(a, '(max-width: 760px) 42vw, 300px', !i))
      .join('\n    ')}${i ? '' : `\n    ${keeper}`}
    </ul>
  </div>
</section>`,
  )
  .join('\n\n')}

${invitation}`,
  })
}

const xml = (s: string) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')

/** What the site has for machines. Only a site that knows its own address can have these. */
export const forMachines = (url: string, all: Map<string, Article>): Record<string, string> => {
  const list = [...all.values()].sort((a, b) => (b.changed ?? b.day).localeCompare(a.changed ?? a.day)),
    newest = list[0] ? (list[0].changed ?? list[0].day) : ''
  const shelf = Object.values(shelves).map(
    (s) =>
      `## ${s.name}\n\n${s.books
        .flatMap((b) => all.get(b) ?? [])
        .map((a) => `- [${a.title}](${url}/blog/${a.slug}/): ${a.about}`)
        .join('\n')}`,
  )
  return {
    // Nothing is kept from them: people's public comics need what is under /app, too.
    'robots.txt': `User-agent: *\nAllow: /\n\nSitemap: ${url}/sitemap.xml\n`,
    'sitemap.xml': `<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
  <url><loc>${url}/</loc></url>
  <url><loc>${url}/blog/</loc><lastmod>${newest}</lastmod></url>
${list.map((a) => `  <url><loc>${url}/blog/${a.slug}/</loc><lastmod>${a.changed ?? a.day}</lastmod></url>`).join('\n')}
</urlset>
`,
    'blog/feed.xml': `<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:atom="http://www.w3.org/2005/Atom">
<channel>
<title>The Suddenly blog</title>
<link>${url}/blog/</link>
<description>How to make comics, picture books and covers.</description>
<language>en</language>
<atom:link href="${url}/blog/feed.xml" rel="self" type="application/rss+xml"/>
${list
  .map(
    (a) =>
      `<item><title>${xml(a.title)}</title><link>${url}/blog/${a.slug}/</link><guid>${url}/blog/${a.slug}/</guid><pubDate>${new Date(`${a.day}T09:00:00Z`).toUTCString()}</pubDate><description>${xml(a.about)}</description></item>`,
  )
  .join('\n')}
</channel>
</rss>
`,
    // For assistants that look for a summary before they read a site: https://llmstxt.org
    'llms.txt': `# Suddenly

> Suddenly is a free, open source comic maker for the Mac (macOS 14 or later). It turns photos and a typed script into lettered comic pages, storybooks and book covers. The inking, the cut-outs and the lettering happen on the Mac. AI is optional: agents such as Claude and Codex can use the app, and an OpenRouter key or a plan adds writing and painting.

- [What it does, with a workbench to try in the browser](${url}/)
- [Download for the Mac](${url}/#download)
- [Source code, MIT License](https://github.com/tiagoantunespt/suddenly)

${shelf.join('\n\n')}
`,
  }
}

/** `facts` come from vite.config.ts: where the site is, what the app needs and where its file is. */
export function blog(facts: () => Record<string, string>): Plugin {
  const url = () => facts().url
  let writing = false
  return {
    name: 'blog',
    config: (_, { command }) => {
      writing = command === 'serve'
    },
    transformIndexHtml: {
      order: 'pre',
      handler: (html, { filename }) => {
        if (filename === fileURLToPath(near('../index.html'))) return home(shelf(html, articles(writing)), facts())
        const slug = filename.replaceAll('\\', '/').match(/\/blog\/(?:([\w-]+)\/)?index\.html$/)
        if (!slug) return html
        const all = articles(writing),
          page = slug[1] ? article(parse(slug[1], html), all, url()) : wall(html, all, url())
        // The blog is one or two folders down from the file.
        return page.replaceAll('{{file}}', facts().download.replace(/^\.\//, '/') || '/#download')
      },
    },
    generateBundle() {
      if (!url()) return
      for (const [fileName, source] of Object.entries(forMachines(url(), articles())))
        this.emitFile({ type: 'asset', fileName, source })
    },
    configureServer: (server) => {
      // While writing, a changed article or picture shows at once.
      server.watcher.add(near('.').pathname)
      server.watcher.on('change', (file) => {
        if (/\/blog\/.*(index\.html|pictures\.json|build\.ts)$/.test(file)) server.ws.send({ type: 'full-reload' })
      })
    },
  }
}
