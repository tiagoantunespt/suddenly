# Suddenly

A comic maker for the Mac. Drop in photos or drawings, type a script, and get lettered pages you can print or share. Native, free and open source.

![The editor](docs/editor.png)

## What it does

- **A guided start.** Pick a story (family, bedtime, a lesson, a birthday, the pet’s day, a trip, a superhero, a gag strip or your own idea), say who is in it, choose a look, then go over the script and the pictures. Every step works by hand, with AI or with your own agent.
- **A cast.** Give everybody a photo, or one photo of all of you: people and pets are cut out of it and put into the panels the script has them in. Drawn actors play whoever has no photo. Move them, bring them closer or send them somewhere else. All of this happens on the Mac.
- **Pages.** Ready-made layouts for nine page sizes, from comic books to newspaper strips. Drag across a panel to cut it in two at any angle, drag gutters to move them, or let the layout fit itself to your pictures.
- **Pictures.** Eight looks turn photos into ink, bold colors, newsprint, pop, noir, manga, storybook watercolor or cartoon, all worked out on the Mac. A subject can break out of its panel, or be cut out and placed anywhere on the page: hold Option while dropping.
- **Lettering.** Speech, thought, shout, whisper, electric and caption balloons that shape themselves to their words, with tails that stay on whoever is talking. Sound effects with warps, depth and bursts. The comic fonts were drawn for this app.
- **Script.** Write the whole comic as plain text and have the pages lettered from it. Balloons are placed around faces and in reading order.
- **Reading and sharing.** Read panel by panel, print, or export PDF, CBZ and PNG.
- **A page of your own.** Publish a comic and it becomes a book on a page on the web, in one of eight designs you can change down to the CSS. Give it a binding and a cover, and share it with everybody, with whoever has the link, or with nobody. Others can read two of your comics for free, and all of them with a plan.
- **Agents.** Claude, Codex, Cursor and others that speak MCP can make and change comics in the app while you watch. Every step can be undone.

![The sample comic](docs/sample.png)

![The looks](docs/looks.png)

## Build it

You need macOS 14 or later and Xcode 16 or later. There are no other dependencies.

```bash
scripts/build-app.sh
```

```bash
open build/Suddenly.app
```

### Give it to others

```bash
scripts/release.sh 1.1 "What is new"
```

That tests the app, sets the version, builds it for Apple silicon and Intel Macs, signs it, has Apple check it, and puts it on GitHub as the newest release. The site links to the newest release. Copies people already have look for it once a day and offer to install it, with [Sparkle](https://sparkle-project.org); "Check for Updates…" in the app's menu looks at once. Version 1.0 can't do that yet.

It needs three things in the keychain, once per Mac:

- A "Developer ID Application" certificate from an Apple Developer account.
- A key for Apple's check, from App Store Connect, saved with `xcrun notarytool store-credentials suddenly`.
- The key that signs updates, account `suddenly`. `.build/artifacts/sparkle/Sparkle/bin/generate_keys --account suddenly` makes it, and with `-x file` or `-f file` takes it to another Mac. Its public half is `SUPublicEDKey` in `scripts/Info.plist`. Keep a copy somewhere safe: without it, updates get much harder.

`scripts/download.sh` only makes the zip. Without `SIGN_IDENTITY` and `NOTARY_PROFILE` the app is signed for the Mac that built it, and others refuse to open it. For a server of your own, add `SERVER=https://…`.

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

Whoever is in the cast is put where the description names them. It also says where they are (a kitchen, a beach, at night), how they feel and how close we are ("Close on Mia").

## AI, if you want it

Everything above works without AI. If you want some, there are three ways, and you pick in Settings:

- **Your own agent.** Settings, Agents has a Connect button for Claude, Codex and Cursor. Claude asks whether to install Suddenly, and has it right away. Then ask for a comic: the agent asks what your story is about, and does the rest. They write, draw simple art, letter and look at their pages, on the subscription you have with them. The app never runs an agent by itself: it fills in the request, and you send it. To connect another one, give it this command: `/Applications/Suddenly.app/Contents/Helpers/suddenly mcp`. It takes no keys and opens no ports. An agent that can run commands but isn't connected can use the same tools with `suddenly agent`, which explains itself.
- **Your own keys.** An [OpenRouter](https://openrouter.ai) key writes scripts from an idea and draws panels from their descriptions. A [TypeSafe](https://docs.typesafe.ai) key lets Jev decide how each line is said, match pictures to the script and find who is who in a drawing. Keys are kept in your keychain, and requests go straight from your Mac to the provider.
- **A plan.** With an account, Suddenly's server does the writing and drawing. The first few are free.

These parts send your words, and small copies of the pictures they have to see. An agent was tested with the real Claude. The rest has been tested against stand-ins that imitate the services, not yet against the real ones.

## From the command line

`build/Suddenly.app/Contents/Helpers/suddenly` makes comics from photos and scripts, exports and publishes them, and shows a photo in every look. Run it without arguments for its options.

## For developers

`Sources/ComicCore` holds the comic model, layout, lettering, drawing, files, AI, publishing and the tools agents use. `Sources/Suddenly` is the app and `Sources/suddenly-cli` the command line. A `.suddenly` comic is a folder with `comic.json` and its pictures.

- `scripts/test.sh` runs the unit tests.
- `scripts/rehearse.sh` plays the lists of steps in `Tests/Rehearsals` through the real interface of a debug build. `monkey.txt` uses the app at random and checks that undo, redo and saving lose nothing.
- [server](server/README.md) holds accounts, pages, plans and Suddenly's own AI: Rust, PostgREST and Postgres. `docker compose up --build` starts all of it.
- [web](web/README.md) is the web app behind the sign-in, people's pages and the reader.
- [site](site/README.md) is the landing page.
- [video](video/README.md) holds the one-minute film that presents the app, made with Remotion.

## Why

[Comic Life](https://plasq.com/apps/comiclife/macwin/) is the well-known comic maker for the Mac, and it is paid and closed. A search in December 2026 found no maintained open-source one made for macOS. The nearest were [TBO](https://github.com/danigm/TBO) for Linux, [Balloonist](https://github.com/dhorlick/balloonist) in Java and [Comic book editor](https://sourceforge.net/projects/comicbookedit/), last updated in 2014. Suddenly shares no code or artwork with any of them and is not connected to plasq.

## License

The code and the sample comic are under the [MIT License](LICENSE). The fonts are under the [SIL Open Font License](Sources/ComicCore/Resources/Fonts/OFL.txt).
