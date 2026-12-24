# Fugma: read this first

Fugma is a native macOS app that opens, edits and exports `.fig` files. The goal: a designer who has used Figma for years opens it and works at once, only much faster. Speed is what it is known for.

**Then read [STATUS.md](STATUS.md)**: what is done, what is half done, what comes next. Keep it current: after every merge, hand test and report from the owner. `handover/` has the details for each area. `PROGRESS.md`, `BACKLOG.md`, `HANDTEST.md` and `GOALS.md` are older notes; where they differ, STATUS.md and this file win.

## What the owner decided
- **If Figma has it, ours has the same place, name, look and behavior**, even where ours seemed better. This also counts for everything built long ago. What only Fugma has leaves the screen, and stays reachable through Actions (Cmd+K) and the menu bar. No feature is deleted.
- Visible exceptions: opening and exporting `.fig`, updates, and agents when they are switched on.
- Our own: the name, the logo and the icon drawings. Never copy Figma's artwork.
- No AI features inside the app. Claude or Codex can join an open file from outside through `tern-mcp`, off by default.
- Nothing is done before someone has used it by hand: mouse, save, reopen. Passing tests is not enough.
- No gold or yellow accents. Short, plain words. American spelling, as in Figma.
- Don't claim "so many times faster than Figma": it was never timed on the same files. Give real times.
- The app is called Fugma in anything a person reads. "Tern" is the old working name and stays in code and folders.

## Build, check, test
Apple silicon, macOS 15, Command Line Tools with Swift 6.1 (no Xcode needed), `brew install zstd`.

| What | Command |
|---|---|
| Compile errors, in a minute or two | `tools/check.sh` |
| The app, to `build/Fugma.app` | `./build-app.sh` |
| All tests, no window, no design file | `TERN_FONTS=<folder> tools/test.sh` |
| One test | `TERN_FONTS=<folder> tools/test.sh canvastest` |
| Tests on a real design | `.build/release/figtool <file.fig> <command>`, see `Sources/figtool/main.swift` |

- Fonts for the tests, all free (Open Font License): Inter Regular, Medium, SemiBold, Bold (woff2, from rsms.me/inter), and from Google Fonts Inter Tight, Montserrat and Open Sans (variable), Poppins Regular and SemiBold. Put them in one folder.
- `TERN_SETTINGS=some.name` gives the app its own settings and `TERN_WORK=folder` its own unsaved work, so a test copy doesn't touch the installed app's.
- `Sources/Tern/Drive.swift`: `TERN_DRIVE=/path/script` drives the real app with real events.
- A release build takes several minutes. On an 8 GB Mac run one at a time.

## Where things are
- `Sources/FigCodec`: the engine. Document (original bytes and edits), Scene (Node, Props, children made when needed), Edit and Arrange (changes, `Step` for undo), Draw (Painter), Engine (drawing in the background), and one file for each feature.
- `Sources/Tern`: the app. `main.swift` (Editor, menus), `Canvas.swift`, the panels, and the controls (Theme, Controls, Popup, ColorPicker, Toast). Use these controls for all UI.
- `Sources/AgentKit`, `Sources/tern-mcp`: the connection for agents. `Sources/figtool`: tests and measuring.

## Rules learned the hard way
- Layers nobody touched are exported byte for byte. The schema inside the file drives decoding; never drop unknown fields. What we write is what Figma itself writes.
- The original file is never overwritten without the person saving.
- Every change goes through `act { }` (Selection.swift) with a `Step`. One action, one undo.
- Areas to redraw go through `painter.affected(_:)`, or blurred layers above stay stale.
- State of a file in `Editor` must also be kept in `Browser.stash()` and `resume()`, or it leaks between tabs.
- The drawing thread never waits for the main thread while it holds `Engine.access`. Never build all layers at once: memory went from 300 MB to 2 GB.
- Main thread: no pause over 16 ms while scrolling, zooming or selecting. Opening must not get slower.
- `Node.children` and `parent` need the engine alive: a test must hold its `Engine` (`withExtendedLifetime`).
- Shortcuts with only Option must not be menu keys: they would swallow accents.
- NSView already has `menu`; don't name a property that.

## Git and publishing
- The repository is public. Never put names, texts, pictures or paths from private designs into source, tests, notes or commit messages, and no private email address.
- **Before every push, build and test on your own Mac:** `tools/check.sh`, `./build-app.sh`, try it by hand, `tools/test.sh` with all tests passed. GitHub often has no free Mac, so its check may come late or not at all.
- **Every push to `main`** is built by GitHub (`.github/workflows/build.yml`) to see that it still compiles. It publishes nothing. If that check says "cancelled", or "The job was not acquired by Runner", GitHub had no Mac free: run it again.
- **A new version** goes to everyone, because installed apps update themselves from the latest release. So only when the owner says so, with all tests passed and a round by hand:
  1. Set the same version in `build-app.sh` (`CFBundleShortVersionString`) and in the first line of `release/notes.md` (`# Fugma 0.4`), and write what is new under it.
  2. Commit, push `main`, then push the tag: `git tag v0.4 && git push origin v0.4`.
  3. GitHub builds, signs, checks the signature and publishes `Fugma.dmg` (`release.yml`, about 12 minutes).
- **Signing:** all versions use one key, "Fugma Self-Signed". GitHub has it as a secret (environment `release`, only for `v*` tags), so nobody needs it on their own Mac. Never make a second one with `release/make-key.sh`: installed apps would refuse the update. A build on your own Mac is signed for that Mac only, can't update itself, and macOS may ask for its permissions again after each build. That is fine for testing.
