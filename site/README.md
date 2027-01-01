# The landing page and the blog

One long comic page that shows what Suddenly does: a workbench that cuts, inks and letters by the app's own rules, the looks, books and their covers, the app, the page of your own, agents, prices and the film. Next to it is [the blog](#the-blog), with guides for people who make comics, picture books and covers. Vite, TypeScript, GSAP and Lenis.

```bash
cd site && npm install && npm run dev
```

It runs at http://localhost:5391. Links to the web app go to the server on this Mac, if `docker compose up` is running.

## Build it

```bash
scripts/download.sh
```

makes `public/Suddenly.zip`, the app people download. The page needs it, and says how big it is. Then:

```bash
cd site && SITE_URL=https://your.address npm run build
```

[Suddenly's own server](../server/README.md) serves `dist/` at `/`, next to the web app. On another web server, put it at the top, because the links to the blog start there, and point the links to the web app at the right address in `src/links.ts`. Without `SITE_URL` everything works, except that other sites show no picture for a link to it, and that searches get no `sitemap.xml`.

- **Links** to the download, the source and the web app are in `src/links.ts`. An empty one hides its buttons.
- **Prices** come from `server/plans.toml` and the version from `scripts/Info.plist` when the page is built.
- **Writers** get a first panel of their own at `/#writers`: it opens with the book in front, not with the comic. Link there from anything that is written for them.

The workbench follows the app's rules for cutting, inking and lettering, written again in TypeScript in `src/comic`. If those rules change in the app, open http://localhost:5391/dev/compare.html: it letters one page and lists each balloon next to where the app puts it.

## The blog

Every article is a folder in `blog/`, and the name of the folder is its address. Its `index.html` holds only the words. What the article is called, what a search shows, the color of its wall and what to read next stand at the top, in a comment. `blog/build.ts` puts the page around it, and makes the shelves, `sitemap.xml`, `robots.txt`, `llms.txt` and the feed. It stops when an article is on no shelf, links to something that isn't there, or says too much for a search.

To write a new one:

1. Copy a folder, change the words, and put its name on a shelf in `blog/build.ts`.
2. Give it a cover: a script in `art/blog/comics.mjs`, and a scene in `art/blog/scenes.mjs` if it needs one. Then run `art/blog.mjs` with its name.
3. Look at it at http://localhost:5391/blog/. Say only what the app does and what you have tried or can link to.

Pictures are `<pic name="…" alt="…">`. What does something, like the spine calculator, is a `data-live` in the article and a file in `src/blog/`. Those follow the app's rules too, so change both.

The landing page shows a few of the articles. Which ones is in its `<!-- shelf: … -->`.

## The pictures

Everything is the app's own work or shows the app itself.

| In `public/`                                     | What it is                                                                                                  | How to make it again                          |
| ------------------------------------------------ | ----------------------------------------------------------------------------------------------------------- | --------------------------------------------- |
| `art`, `photos`, `looks`                         | The toys, plain and drawn by the app                                                                        | `art/toys.sh`, then `art/images.mjs`          |
| `comics`                                         | Pages exported from the app                                                                                 | `art/comics.sh`, then `art/images.mjs`        |
| `windows`                                        | The real app, photographed by itself                                                                        | `art/windows.sh`, then `art/images.mjs`       |
| `blog`                                           | The covers, comics and windows in the articles, and what other sites show for a link to one                 | `art/blog.mjs`                                |
| `books`                                          | The covers in the Books part, cut where they fold, and a story told as a comic and as a storybook           | `art/covers.mjs`, and `art/blog.mjs … home-`  |
| `film`                                           | The film from `video/`                                                                                      | `art/film.sh`                                 |
| `fonts`                                          | The app's fonts                                                                                             | `art/fonts.mjs`                               |
| `share/page-*`, `share/book-*`, `share/reader.*` | Screenshots of the web app: one page in its eight designs, one comic in eight covers, the reader on a phone | By hand, from a server with a few books on it |
| `share/snail-*`                                  | A comic Claude made through the app's agent connection, in the four states the page went through            | By hand                                       |

The covers are made by the app from photos of the toys, so `art/toys.sh` comes first. Then `art/covers.mjs` has the app make each cover, cuts it, and has Blender photograph the one in the first panel as a printed book (`public/art/book-*`). How thick a page is, and when a spine is too thin for words, is the app's rule. The page follows it in `src/sections/books.ts`, so change both.

The pictures with Tom Sawyer in them need `BOOK=<folder>`. They show a real trial: Claude read [the book](https://www.planetebook.com/the-adventures-of-tom-sawyer/), suggested eleven scenes and three covers, and drew the cover and four scenes. Those drawings can't be made again, so keep what is in `public/`. The window with its suggestions can: put the PDF of the book and the comic into a folder and run

```bash
IDEAS="$PWD/site/art/windows/tom.json" OUT=<folder> scripts/rehearse.sh site/art/windows/book.txt
```

Without scripts, or without WebGL, the page shows finished pictures instead of the workbench. With less motion asked for, it stands still.
