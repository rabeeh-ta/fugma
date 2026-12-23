# Fugma progress

**Main app: 38 of 52 items in the app** (full list in `BACKLOG.md`). Updated 23 December, 14:13.

## Now: coding, no windows
| Part | State | In your app |
|---|---|---|
| **Blank squares while scrolling** (your recording) | Fixed: 16 s down to about 1 s for the slowest screen, with a rough picture first | Yes, 23 Dec 09:40 |
| Very fast flicks into new areas | Combined and passing every test that needs no window; waiting for the screen session | No |
| Pages, shadows, gradients, lines and arrows | Combined and passing every test that needs no window; waiting for the screen session | No |
| Shortcuts, wording, saving when closing, the name Fugma, new icon | Combined and passing every test that needs no window; waiting for the screen session | No |
| Damaged files, keyboard use, fewer pauses | Combined and passing every test that needs no window; waiting for the screen session | No |
| Border thickness, sizes inside copies, emoji, pattern fills, pasting into other files | Combined and passing every test that needs no window; borders compared by eye | No |
| Frames that grow with their contents | Combined and passing every test that needs no window; waiting for the screen session | No |
| Editing inside component copies | Combined and passing every test that needs no window; waiting for the screen session | No |
| Landing page | Live at rabeeh-ta.github.io/fugma | Yes |
| Faster SVG and PDF export | Combined and passing every test that needs no window; waiting for the screen session | No |

## Next
1. Combine these parts and test them without windows.
2. Screen session 1, about 5 minutes: everything in the list below.
3. Fix what it finds, then put the new version in the app.
4. SSH setup, together.

## Speed goals
| What | Now | Goal |
|---|---|---|
| Open the 42 MB file, fully drawn | about 0.44 s | 0.3 s |
| Open the 255 MB file, fully drawn | about 0.96 s | 0.7 s |
| Slowest known screen gets sharp (was 14 to 16 s) | 0.2 to 0.6 s, next update | 0.1 to 0.2 s |
| Rough picture on that screen (was blank) | 0.08 to 0.26 s, next update | 0.03 s |
| Movement while scrolling and zooming | 60 frames a second, none late in tests | Keep it |
| Clicks and edits | some still 0.02 to 0.1 s | under 0.016 s |

How many times faster than Figma this is isn't known yet: Figma hasn't been timed on the same files.

## Waiting for a screen session
Tests that open Fugma windows interrupt the person using this Mac, so they are saved up and run together, by the main session only.

| Part | What to check |
|---|---|
| App icon and right-click menu | Look right by eye (the menu didn't show in session 1's picture) |
| Very fast flicks | No gaps |
| Pages, effects, lines | 8 scripts ready |
| Pauses, keyboard, 255 MB session | 8 scripts ready |
| Agent connection | Still joins, reads, edits and undoes with everything combined |

## Screen sessions
| Date | Length | Checked | Passed | Problems found |
|---|---|---|---|---|
| 23 Dec, 09:24 to 09:36 | 3 min 21 s in 3 parts, 2 of them wasted by script mistakes | Scrolling and zooming at the spot in the recording | Movement on time; 4 of 5 scrolls showed the design 99 to 100% of the time | The fastest flick had gaps in 18 of 80 frames |
