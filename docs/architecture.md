# How Suddenly is put together

```
Suddenly.app ──────┐
suddenly (command) ┼── ComicCore ── comics on this Mac (.suddenly)
agents, over MCP ──┘       │
                           └── only when asked ── AI services
                                               └─ the server ── web app, personal pages
```

The Mac app does everything by itself. The server is only there for publishing and for AI that people pay for through it.

## The Mac app

| Folder | What is in it |
| --- | --- |
| `Sources/ComicCore` | Everything that isn't a window. Nothing in it knows about the interface, so the command line, agents and tests use it too |
| `Sources/Suddenly` | The app: AppKit for the page and the documents, SwiftUI for the panels around them |
| `Sources/suddenly-cli` | The command line, which is also what agents talk to (`suddenly mcp`) |
| `Tools` | Programs that draw the fonts, the icon and the pictures for the guides |

Inside `ComicCore`:

| Folder | Its job | Begin with |
| --- | --- | --- |
| `Model` | What a comic is: covers, pages, panels, balloons, cast. Plain values that are saved as JSON | `Comic.swift`, `Binding.swift` |
| `Geometry`, `Layout` | Cutting a page into panels, and ready-made layouts | `PanelTree.swift` |
| `Script` | Reading a script, making pages and covers for it, staging the cast and placing the balloons | `Script.swift`, `Staging.swift`, `AutoLetterer.swift`, `Jacket.swift`, `TitleStyle.swift`, `Commission.swift` |
| `Looks` | Finding faces and people in a picture, and inking it on the graphics chip | `SceneReader.swift`, `Inker.swift` |
| `Lettering`, `Render` | Breaking words into lines, drawing balloons, effects and finished pages | `PageRenderer.swift` |
| `Files` | Opening, saving and exporting, and reading a book somebody wrote | `ComicPackage.swift`, `ComicFile.swift`, `Paperback.swift`, `Volume.swift`, `Manuscript.swift` |
| `Sample` | The drawn actors, places and the sample comic. All of it is code | `SampleComic.swift` |
| `AI` | Writing and drawing with outside services, and reading a book for them | `Studio.swift`, `Scout.swift` |
| `Agent` | The tools an agent gets, and how it is connected | `Tools.swift`, `Playbook.swift` |
| `Cloud` | Publishing to the server | `Edition.swift`, `Cloud.swift` |

**One way to change a comic.** `Editor` holds the comic of a window. Every change goes through it as one step, which is what makes undo, saving and the agents' changes work alike.

**Several programs, one comic.** The app, the command line and an agent can have the same comic open. `ComicFile` locks it for the moment of writing, and the app picks up what the others changed.

**The script doesn't know the covers.** They are pages like any other, with a `role`. So `pages` and the pages of the script don't always line up, and whatever goes from one to the other asks `story`, `storyPage` or `written` in `Binding.swift`. People and agents count the same way: page 1 is where the story starts. For agents, 0 is the cover and -1 the back.

**A storybook is a comic told differently.** `style.storybook` is what makes it one. Its captions are plain words under the pictures instead of boxes inside them, and `Page.words` is how much of the page is kept for those. `Storybook.swift` turns one into the other, and gives the words more room when they grow.

**A cover can be for another book.** `style.titles` sets its letters like a book's instead of a comic's. `volume` says how many pages that book has and what it is printed on, which is all a cover has to know: how thick it is. `Wrap` then puts the back, the spine and the front side by side in one flat picture, because Amazon asks for that.

**A book is only read.** `Manuscript` takes the text, the chapters and the printed page numbers out of its PDF, for an agent or for the guide, and nothing of it is kept. `Scout` has a model read it and suggest scenes and covers, once its writer has said yes to where it goes, and looks up every passage the model quotes: one that isn't in the book was made up. `Director` asks Jev which of them are the best. What the writer takes is a `Commission`, and that becomes a comic with a page for every picture.

**A `.suddenly` comic** is a folder: `comic.json`, which people can read, and the original pictures. Files from older versions have to go on opening. A file that is too new is refused, never guessed at, so a comic only asks for the newest format when it uses something from it (`neededFormat`).

## The server

One Rust program (`server/src`) answers everything. PostgREST sits behind it for plain reading and editing, and rules in the database (`server/migrations`) decide whose rows somebody may see or change. `web.rs` says who answers what, and [server/README.md](../server/README.md) has the rest.

Migrations only move forward. Never edit one that has been released: add another.

## The web app and the landing page

- `web` is React. `src/app` is behind the sign-in, `src/site` draws personal pages, and `src/read` is the reader. [Its README](../web/README.md) says more.
- `site` is the landing page, without a framework. It letters its demo by the app's own rules, written again in TypeScript in `src/comic`. If you change those rules in the app, compare the two as [its README](../site/README.md) describes.

Names, prices and amounts of the plans are only in `server/plans.toml`. Everything else reads them from there.

## Tests

| Where | What they are |
| --- | --- |
| `Tests/ComicCoreTests` | Unit tests for `ComicCore` |
| `Tests/Rehearsals` | Lists of steps that a debug build plays through its real interface. `monkey.txt` uses the app at random and checks that nothing is lost. Lists that start in the window for a new comic need a Mac that isn't locked |
| `server/tests/whole.rs` | The whole server with a real Postgres and stand-ins for the paid services |

## From a change to the people using it

- **The web side:** a push to `main` runs the tests and builds the image. When both are fine the branch `live` moves, and the site is updated from it. See [deploy.md](deploy.md).
- **The Mac app:** a maintainer runs `scripts/release.sh`. See [release.md](release.md).
