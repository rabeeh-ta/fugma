# Fugma: where everything stands

**Updated 24 December 2026, night, for the handover.** Start here. This is the one file that is kept current; `PROGRESS.md`, `BACKLOG.md`, `HANDTEST.md` and `GOALS.md` are older notes. Rules, build and tests are in [CLAUDE.md](CLAUDE.md), the details of each area in [handover/](handover/).

**Goal:** a designer who has used Figma for years opens Fugma and works at once, only much faster.

**The rule for everything, old and new:** if Figma has it, ours has the same place, name, look and behavior. What only Fugma has leaves the screen and stays reachable through Actions (⌘K) and the menu bar. The name, the logo and the icon drawings are our own.

| Mark | Meaning |
|---|---|
| ✅ | Tried by hand and works |
| 🧪 | Built, passes the automatic tests, not tried by hand |
| 🔨 | Half done |
| ⬜ | Not started |

## Build on your own Mac, then push

Always in this order. Don't count on GitHub to find a mistake first: it often has no free Mac.

1. `tools/check.sh` finds compile errors.
2. `./build-app.sh` builds the app. Open `build/Fugma.app` and try the change by hand.
3. `TERN_FONTS=<folder> tools/test.sh` must end with `ALL 21 PASSED`. The fonts are named in `CLAUDE.md`.
4. Update this file, commit, push `main`.

After a push GitHub builds it once more. A red X that says "The job was not acquired by Runner" means no Mac was free, not that the code is wrong: open Actions and press Re-run jobs. On 24 December this happened to the handover version twice, so it has **not been built on GitHub yet**. It was built on a Mac and passed all 21 tests.

New versions for users are still built and signed by GitHub, because only GitHub has the signing key. Wait for a green build before releasing one.

## Start here: the next jobs, in this order

1. ⬜ **Look at the new layout beside Figma**, part by part, in light and dark, in a small window. The questions to settle in Figma are numbered at the top of `handover/PLACES.md`.
2. 🔨 **Take our own extras off the screen.** The list is the first table of `handover/DIFFERENCES.md`.
3. ⬜ **Nothing selected:** page color, styles with a plus, export. Nothing else.
4. 🔨 **Left side:** rail with File, Assets, Variables; pages; layers with "collapse all".
5. ⬜ **Color picker:** order of tabs and buttons.
6. 🔨 **Menus, shortcuts and the Variables window:** `handover/MENUS.md`. The menus and shortcuts follow Figma now, the Variables window mostly not.
7. ⬜ **One small settings window beside the right panel.** Figma opens type settings, effects and stroke settings there; ours unfold in the panel. Four of the five parts below need it.
8. ⬜ **The finished parts, compared with Figma:** text, effects and images, export and inspect, prototype and Play, pen tools. Line by line in `handover/PARTS.md`.
9. ⬜ **Start screen** like Figma's.
10. ⬜ **The designer uses it for 10 minutes without help.** Every pause is a difference that was missed.

After each: build, all tests, by hand, update this file.

## Which version has what

| Version | State |
|---|---|
| 0.3 | Public on GitHub: scroll wheel hand mode, updates inside the app, one signature for all versions |
| `main` | Everything below. **Not released.** The version number in `build-app.sh` still says 0.3 |

**Worth releasing soon:** 0.2 and 0.3 write a wrong checksum into the small `meta.json` inside saved files. Fugma opens them and repairs them at the next save. Whether Figma refuses them was never tested. The fix is in `main`. The owner decides about a release.

With the next release, change the website too: `docs/index.html` still says that noise, glass and gradual blur aren't there yet. True for 0.3, no longer true for `main`.

## Done since 0.3

### Layout after Figma
| Part | State |
|---|---|
| Tools bar at the bottom of the canvas, in Figma's groups | ✅ |
| Design and Prototype tabs, zoom, Play and Save at the top right | ✅ |
| Position, Layout, Auto layout, Appearance, Fill, Stroke, Effects in Figma's order | ✅ for a rectangle, a frame, auto layout and a text |
| Constraints behind the button beside X and Y, dotted lines on the canvas | ✅ opens and shows; 🧪 clicking the sides, Shift |
| Lock aspect ratio beside W and H, Clip content, blend mode of a layer | 🧪 |
| Styles through a button in each section, no group of their own | 🧪 |
| Figma's words everywhere | 🧪 unsure ones are marked in `handover/WORDS.md` |
| Menu bar, right-click menus and shortcuts in Figma's order and words | ✅ right click on a shape, its submenu, a few shortcuts; 🧪 the rest. The exact order was not compared with Figma yet |
| Neutral grays, Figma's blue | ✅ dark and light in Fugma; ⬜ light beside Figma |
| Save, close, reopen with the new layout | ✅ |

### Working in a design
| Part | State |
|---|---|
| Drawing into an auto layout frame, at the place under the pointer | ✅ |
| Drawing into main components and slots | 🧪 |
| A dialog grows with what is in its slot, up to its largest height | 🧪 fits 460 of 509 real cases; one case open, see `handover/components.md` |
| Copies with their own words keep their width | 🧪 |
| Typing in nested copies, padding on a copy, slots: add, delete, reset | ✅ |
| Whole pixels when drawing, moving, resizing | ✅ |
| Brush and hand-drawn lines always centered | 🧪 |
| Glass, noise, texture, progressive blur | ✅ in Fugma; ⬜ beside Figma |

### Colors and variables
| Part | State |
|---|---|
| A linked color shows only the variable's name, detach first | ✅ |
| Contrast check in the picker with one press to a color that passes | ✅ |
| Variables window, compare sets, exchange a set (47,691 layers) with exact undo | ✅ |
| Message when a mode changes nothing or only a few layers | 🧪 |

### Everything else
| Part | State |
|---|---|
| Right-click a recent design to remove it, with undo | ✅ |
| Search goes close enough to see the layer | ✅ |
| Work comes back after a crash or forced quit | ✅ |
| Agents (Claude, Codex) join an open file on the same Mac | ✅ off by default |

## Known faults and gaps

- Changing a font on the fullest page takes several seconds; replacing words in the whole 255 MB design about 25.
- Undo inside a filled slot after another page was open is not tested.
- The app keeps no unpacked copy of a design when less than 4 GB of disk is free; opening it again is slower then.
- Slots and spacing in scaled copies are refused.
- Hug, Fill and Fixed can't be changed on layers inside a copy.
- Double-click on a frame's name zooms to it; Figma renames it there.
- Missing beside Figma: underline details, balanced wrapping, hanging quotes and lists; saved measurements; prototype actions with variables or conditions, sticky layers; paint bucket, shape builder, eraser and variable width for the pen.
- A brush on a closed shape and the light line on glass were never compared with Figma.

## Speed and memory (M1, 8 GB)

| What | Number |
|---|---|
| First page of the 255 MB design fully drawn | 721 ms |
| 42 MB design, two big pages, at rest | 238 MB, it was 326 |
| After changing 47,691 layers and undoing | 230 MB, it was 299 |

- ⬜ Measure selecting a layer: the new right panel was never timed against 0.3. It must not be slower.
- ⬜ The 15 steps in `handover/memory-and-speed.md`, above all a long session with the biggest design.
- ⬜ The same files timed in Figma. Until then no "so many times faster".

## Files going back to Figma

- ✅ Earlier files made in Fugma opened in Figma.
- ⬜ Files saved by the current code opened in Figma, side by side: brush lines, glass, slots, variables.

## Later

- ⬜ Agents over SSH: Claude or Codex on a server, Fugma on the Mac.
- Not planned, because it needs Figma's own service or isn't part of a `.fig` file: live multiplayer, comments, team sharing, plugins.

## Not in git

- **Design files.** The two large private designs used for testing come from the owner. The tests in `tools/test.sh` don't need them.
- **The signing key.** GitHub has it for releases; nobody needs it on their own Mac.
