# Suddenly

[![Checks](https://github.com/tiagoantunespt/suddenly/actions/workflows/checks.yml/badge.svg?branch=main)](https://github.com/tiagoantunespt/suddenly/actions/workflows/checks.yml)
[![Newest release](https://img.shields.io/github/v/release/tiagoantunespt/suddenly)](https://github.com/tiagoantunespt/suddenly/releases/latest)
[![MIT License](https://img.shields.io/github/license/tiagoantunespt/suddenly)](LICENSE)

A comic maker for the Mac. Drop in photos or drawings, type a script, and get lettered pages you can print or share. Native, free and open source.

**[Download it](https://github.com/tiagoantunespt/suddenly/releases/latest/download/Suddenly.zip)** for macOS 14 or later, on Apple silicon and Intel. Open the zip and drag Suddenly into Applications. [trysuddenly.com](https://trysuddenly.com) shows what it does.

![The editor](docs/editor.png)

## What it does

- **A guided start.** Pick a story (family, bedtime, a lesson, a birthday, the pet’s day, a trip, a superhero, a gag strip or your own idea), say who is in it, choose a look, then go over the script and the pictures. Every step works by hand, with AI or with your own agent.
- **A cast.** Give everybody a photo, or one photo of all of you: people and pets are cut out of it and put into the panels the script has them in. Drawn actors play whoever has no photo. Move them, bring them closer or send them somewhere else. All of this happens on the Mac.
- **Pages.** Ready-made layouts for twelve page sizes, from comic books and novels to newspaper strips. Drag across a panel to cut it in two at any angle, drag gutters to move them, or let the layout fit itself to your pictures.
- **Covers.** One in front, made from the title, the cast and the best picture, and one at the back. The title comes in comic letters or in one of six styles that books have. Change anything on them, or have them made anew.
- **Storybooks.** One picture to a page and the words under it, the way a picture book has them. A comic can turn into one, and back.
- **Pictures.** Eight looks turn photos into ink, bold colors, newsprint, pop, noir, manga, storybook watercolor or cartoon, all worked out on the Mac. A subject can break out of its panel, or be cut out and placed anywhere on the page: hold Option while dropping.
- **Lettering.** Speech, thought, shout, whisper, electric and caption balloons that shape themselves to their words, with tails that stay on whoever is talking. Sound effects with warps, depth and bursts. The comic fonts were drawn for this app.
- **Script.** Write the whole comic as plain text and have the pages lettered from it. Balloons are placed around faces and in reading order.
- **Reading and sharing.** Read panel by panel, print, or export PDF, CBZ and PNG.
- **Paperbacks.** Export the two files Amazon prints a book from: the pages, and one wide picture with the back, the spine and the front. They follow the sizes Amazon publishes, but nobody has had a book printed from them yet.
- **Covers for other books.** You wrote a novel somewhere else? Make its cover here. Say how many pages the finished book has and what it is printed on, and the back, the spine and the front come out as the one PDF Amazon asks for, with the spine as wide as the book is thick. This hasn't been printed yet, either.
- **Pictures for a book.** Open the PDF of a book you wrote. A model or your agent reads it and suggests scenes and covers, and you see each beside its page, with the words it comes from marked. Take the ones you like, change them, or describe your own. Then have them painted, drawn, or made from pictures you have. Every picture comes in the size of your book, and the cover with it.
- **A page of your own.** Publish a comic and it becomes a book on a page on the web, in one of eight designs you can change down to the CSS. Give it a binding and a cover, and share it with everybody, with whoever has the link, or with nobody. Others can read two of your comics for free, and all of them with a plan.
- **Agents.** Claude, Codex, Cursor and others that speak MCP can make and change comics in the app while you watch. Every step can be undone. They can also read a book you wrote, suggest pictures and a cover for it, and draw the ones you pick.

![The sample comic](docs/sample.png)

![The looks](docs/looks.png)

## Build it

You need macOS 14 or later and Xcode 16 or later. Swift fetches the only dependency, [Sparkle](https://sparkle-project.org), by itself.

```bash
scripts/build-app.sh
```

```bash
open build/Suddenly.app
```

To give the app to others, see [docs/release.md](docs/release.md).

## Scripts

```
PAGE 1
PANEL 1: Night. A dark lighthouse on a rock.
CAPTION: The light had been dark for nine years.
PANEL 2: A cat sits on the wall, unimpressed.
CAT (thinking): Nobody has fed me since *Tuesday*.
SFX: KLANG!
```

Panel descriptions are never printed. A note after the name, such as `(shouting)`, `(whispering)`, `(thinking)` or `(radio)`, picks the balloon. Stars mark stressed words.

The covers aren't in the script: page 1 is where the story starts. In a storybook, the captions are the words under the pictures.

Whoever is in the cast is put where the description names them. It also says where they are (a kitchen, a beach, at night), how they feel and how close we are ("Close on Mia").

## AI, if you want it

Everything above works without generative AI. Finding faces and cutting people out of photos uses the image recognition that comes with macOS, on your Mac. If you want a model to write or draw, there are three ways, and you pick in Settings:

- **Your own agent.** Settings, Agents has a Connect button for Claude, Codex and Cursor. Claude asks whether to install Suddenly, and has it right away. Then ask for a comic: the agent asks what your story is about, and does the rest. They write, draw simple art, letter and look at their pages, on the subscription you have with them. The app never runs an agent by itself: it fills in the request, and you send it. To connect another one, give it this command: `/Applications/Suddenly.app/Contents/Helpers/suddenly mcp`. It takes no keys and opens no ports. An agent that can run commands but isn't connected can use the same tools with `suddenly agent`, which explains itself. For a book you wrote, open its PDF in Suddenly and pick the agent, or just tell the agent where the PDF is. Suddenly sends the book nowhere then, but its words go to the agent, and so to the company that runs it.
- **Your own keys.** An [OpenRouter](https://openrouter.ai) key writes scripts from an idea, draws panels from their descriptions, and reads a book you wrote to suggest pictures for it. A [TypeSafe](https://docs.typesafe.ai) key lets Jev decide how each line is said, match pictures to the script, find who is who in a drawing, and say which ideas for a book are the best. Keys are kept in your keychain, and requests go straight from your Mac to the provider.
- **A plan.** With an account, Suddenly's server does the writing and drawing. The first few are free. It can't take in a whole novel at once, so of a long book it reads the start, the end, how the chapters begin and some pages in between.

These parts send your words, and small copies of the pictures they have to see. Before a book goes anywhere, Suddenly says where to, what becomes of it there and what that costs, and waits for your yes. An agent was tested with the real Claude. The rest has been tested against stand-ins that imitate the services, not yet against the real ones.

## From the command line

`build/Suddenly.app/Contents/Helpers/suddenly` makes comics from photos and scripts, exports and publishes them, makes covers for printed books, and shows a photo in every look. Run it without arguments for its options.

## How it was made

Claude, Anthropic’s AI model, helped write most of the code, the code that draws the actors included. The commits it worked on name it as a co-author.

## Take part

Bug reports, ideas and pull requests are welcome. [CONTRIBUTING.md](CONTRIBUTING.md) says how to set things up, what is checked and how a change gets in. Please report security problems [privately](SECURITY.md).

- [docs/architecture.md](docs/architecture.md) explains how the app, the server and the web app fit together.
- [server](server/README.md) holds accounts, pages, plans and Suddenly's own AI: Rust, PostgREST and Postgres. `docker compose up --build` starts all of it, without any keys.
- [web](web/README.md) is the web app behind the sign-in, people's pages and the reader.
- [site](site/README.md) is the landing page.
- [video](video/README.md) holds the one-minute film that presents the app.
- [docs/deploy.md](docs/deploy.md) puts a server of your own on the internet, and [docs/release.md](docs/release.md) gives the Mac app to others.

## Why

[Comic Life](https://plasq.com/apps/comiclife/macwin/) is the well-known comic maker for the Mac, and it is paid and closed. A search in December 2026 found no maintained open-source one made for macOS. The nearest were [TBO](https://github.com/danigm/TBO) for Linux, [Balloonist](https://github.com/dhorlick/balloonist) in Java and [Comic book editor](https://sourceforge.net/projects/comicbookedit/), last updated in 2014. Suddenly shares no code or artwork with any of them and is not connected to plasq.

## License

Suddenly is under the [MIT License](LICENSE), and its fonts are under the [SIL Open Font License](Sources/ComicCore/Resources/Fonts/OFL.txt). [THIRD-PARTY.md](THIRD-PARTY.md) lists what it is built with.
