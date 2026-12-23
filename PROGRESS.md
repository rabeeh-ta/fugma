# Fugma progress

**Main app: 38 of 52 items in the app** (full list in `BACKLOG.md`). Updated 23 December, 14:32.

## Now: coding, no windows
| Part | State | In your app |
|---|---|---|
| **Blank squares while scrolling** (your recording) | Fixed: 16 s down to about 1 s for the slowest screen, with a rough picture first | Yes, 23 Dec 09:40 |
| Very fast flicks into new areas | Combined and passing every test that needs no window; waiting for the screen session | No |
| Pages, shadows, gradients, lines and arrows | Combined and passing every test that needs no window; waiting for the screen session | No |
| Shortcuts, wording, saving when closing, the name Fugma, new icon | Combined and passing every test that needs no window; waiting for the screen session | No |
| Damaged files, keyboard use, fewer pauses | Combined and passing every test that needs no window; waiting for the screen session | No |
| Speed on every page, drawing on several cores | Combined and passing every test that needs no window; one core and several draw the same | No |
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
Measured without a window on an 8 GB M1 Mac, 23 December.

| What | At the start of the day | Now | Goal |
|---|---|---|---|
| Slowest known screen gets sharp | 14 to 16 s | 0.34 s, again 0.1 s | 0.2 s, again 0.1 s |
| Rough picture on that screen | blank | 0.18 s, again 0.03 s | 0.03 s |
| 42 MB file: page showing, fully drawn | not measured, 0.9 s | 0.3 s, 1.16 s | 0.15 s, 0.3 s |
| 255 MB file: page showing, fully drawn | not measured, 0.81 s | 0.3 s, 0.75 s | 0.4 s, 0.7 s |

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
