# Fugma progress

**Main app: 47 of 53 items in the app** (full list in `BACKLOG.md`). Updated 23 December, 15:43.

## Now: extras, one at a time
1. **Review and speed**: all code from today is reviewed; speed work must keep every picture, file and test the same
2. Then: compare two versions, comments, command panel, find and replace

## Done on 23 December
| Part | State | In your app |
|---|---|---|
| **Create a new design**: ⌘N, ⌘S, ready screen sizes, unsaved work comes back | Built; tested without a window. Drawing by mouse in a new design and the save window still need a short look. Opening the file in Figma is not tried yet | Not yet |
| **Play prototypes**: links, hover and click states, back, scrolling | Done; checked in the real app on both files, mostly in a hidden window. State changes and smart animate have no motion yet | Yes |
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
1. SSH setup, together.
2. The remaining pauses.
3. The first extras from section 9 of `BACKLOG.md`.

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
