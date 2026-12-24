# Fugma progress

## Version 0.3
Hold the scroll wheel to move the board. The app looks for updates once a day (or on request), checks the download and its key, and replaces itself on restart (`Updates.swift`). Every build is signed with one key, made once by `release/make-key.sh`; the private copy stays outside the project. To release: set the version in `build-app.sh`, write `release/notes.md`, and push the tag `vX.Y`. GitHub then builds, signs and publishes `Fugma.dmg` (`.github/workflows/release.yml`).

## Now: 24 December, version 0.2
No new features until this version is out. Everything a designer needs for the files Fugma was made for is in, and was tried by hand: `HANDTEST.md` has the list, with what was also opened in Figma.

| Part | State |
|---|---|
| Opening, browsing, inspecting, comparing, find and replace | Done |
| Making and changing: shapes, text, pictures, auto layout, grids, components, styles, variables | Done |
| Prototypes: wiring and playing | Done |
| The agent connection (Claude, Codex), off until switched on | Done, on the same Mac. Over SSH comes later |
| Picture adjustments (exposure, contrast and so on) | Measured against Figma: one step of 255 away on average |
| The download, with the steps to install it in its window | `release/package.sh` |

**Not in it:** noise, glass, gradual blur, "sticky" layers, live teamwork, plugins.
**Slow spots:** on the fullest pages, changing a font takes about 10 seconds and replacing words across the whole file about 25.

## Went in on the night of 23 to 24 December
All tested without a visible window, together with everything else. None of it was tried with a real mouse yet.

| Part | For | Good to know |
|---|---|---|
| Command panel (⌘K), find and replace (⌥⌘F) | Browsing | |
| Notes, layout grids, rulers and guides | Browsing | |
| Rules for resizing, images, scaling | The designer | |
| Components, variants and their properties | The designer | Changing the words of a copy inside another copy does not resize the outer one yet |
| Shared styles, lists and links in text | The designer | |
| Light and dark versions (M), variables (⇧M) | Browsing and making | Changing a variable can hold the app for up to 60 ms |
| Pen tool, points, combining shapes | The designer | Lines with a hand-drawn look can be resized, but not changed point by point |
| Prototype links, and motion while playing | The designer | Some clicks while playing still pause for 30 to 90 ms |
| Speed of the new tools | Everyone | 1.6 to 3 times faster. A font on the fullest page still takes 7 to 9 s |

## Done on 23 December
| Part | State | In your app |
|---|---|---|
| **Create a new design**: ⌘N, ⌘S, ready screen sizes, unsaved work comes back | Built; tested without a window. Drawing by mouse in a new design and the save window still need a short look. Opening the file in Figma is not tried yet | Yes |
| **Play prototypes**: links, hover and click states, back, scrolling | Done; checked in the real app on both files, mostly in a hidden window. State changes and smart animate have no motion yet | Yes |
| **Compare two versions** of a design | Done; tested without a visible window, not yet with two real exports | Yes |
| **Settings**, clearer tabs, panels that can be dragged, designs of last time | Done; tested without a visible window. Dragging with a real mouse still needs a look | Yes |
| **Second round of speed** (table below) | Done. A crash it caused was found before installing and fixed: 3 of 3 runs before, 0 of 18 after | Yes |
| Layers with "first on top" stacking | Done, so opened menus lie over the content below | Yes |
| **Blank squares while scrolling** (your recording) | Fixed: 16 s down to about 1 s for the slowest screen, with a rough picture first | Yes, 23 Dec 09:40 |
| Very fast flicks into new areas | Done, checked in the real app | Yes |
| Pages, shadows, gradients, lines and arrows | Done, checked in the real app | Yes |
| Shortcuts, wording, saving when closing, the name Fugma, new icon | Done, checked in the real app | Yes |
| Damaged files, keyboard use, fewer pauses | Done; tested without the window, only partly in the real app | Yes |
| Speed on every page, drawing on several cores | Done, checked in the real app | Yes |
| Border thickness, sizes inside copies, emoji, pattern fills, pasting into other files | Done; tested without the window, only partly in the real app | Yes |
| Frames that grow with their contents | Done, checked in the real app | Yes |
| Editing inside component copies | Done, checked in the real app | Yes |
| Landing page | Live at rabeeh-ta.github.io/fugma | Yes |
| Faster SVG and PDF export | Done; tested without the window, only partly in the real app | Yes |

## Next
1. The parts above, tried with a real mouse and compared with how Figma behaves.
2. A saved file tried in Figma. If that fails, it comes before any new tool.
3. SSH setup, together.
4. Last: the download on GitHub and the website.

## Speed goals
Measured without a window on an 8 GB M1 Mac, 23 December.

| What | At the start of the day | Now | Goal |
|---|---|---|---|
| Slowest known screen gets sharp | 14 to 16 s | 0.34 s, again 0.1 s | 0.2 s, again 0.1 s |
| Rough picture on that screen | blank | 0.18 s, again 0.03 s | 0.03 s |
| 42 MB file: page showing, fully drawn | not measured, 0.9 s | 0.3 s, 1.16 s | 0.15 s, 0.3 s |
| 255 MB file: page showing, fully drawn | not measured, 0.81 s | 0.3 s, 0.75 s | 0.4 s, 0.7 s |

Second round, afternoon of 23 December:

| What | Before | After |
|---|---|---|
| Leaving a very big page | 178 to 282 ms | no wait |
| Changing a component used 19,000 times | 231 ms | 43 ms |
| Selecting 20 layers | 59 to 76 ms | about 9 ms |
| Undoing a move | 29 ms | 12 ms |
| Drawing the 255 MB file again | 4.6 ms | 2.8 ms |
| Drawing the 42 MB file again | 17.8 ms | 17.2 ms |
| Opening a design | 114 to 341 ms | 96 to 308 ms |

How many times faster than Figma this is isn't known yet: Figma hasn't been timed on the same files.

## Waiting for a screen session
- The end of the long session on the 255 MB file: repeated edits, undo and export (the test script stopped early, not the app)
- Keyboard use inside the right panel's fields
- How it feels with a real trackpad, and VoiceOver by ear

## Screen session 3, 23 December
- 42 checks, no crash. Fast scrolling on the page that used to stay blank: the design showed in every frame.
- Saving when closing, growing frames, component copies, pages, gradients, lines, Inspect, dark mode: work.
- An agent changed text, colour and a property inside component copies, reset one and detached one.
- Fixed: right-click on empty canvas had no menu; Auto layout was missing from the shortcut list.
- Still slow: new page 0.14 s, go to the main component 0.12 s, changing page about 0.09 s.

## Screen sessions
| Date | Length | Checked | Passed | Problems found |
|---|---|---|---|---|
| 23 Dec, 09:24 to 09:36 | 3 min 21 s in 3 parts, 2 of them wasted by script mistakes | Scrolling and zooming at the spot in the recording | Movement on time; 4 of 5 scrolls showed the design 99 to 100% of the time | The fastest flick had gaps in 18 of 80 frames |

## Round three: a drop-in for the designer (started 24 December, evening)
Branches `r3-variables` (formulas, libraries, use counts), `r3-colour` (picker, paint rows), `r3-drawing` (noise, glass, gradual blur, brushes), `r3-memory` (endurance, leaks, speed guard), `r3-canvas` (gestures, keys, layer list), `r3-inside` (components, text, auto layout). Rules: `.claude/ROUND3.md`. When all are in: merge, full tests, speed guard before and after, then every CHECK.md by hand, in Fugma and in Figma.
