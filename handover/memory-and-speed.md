# Memory and speed

State of 24 December 2026, branch `r3-memory`. Two private designs were used for measuring: **A**, 42 MB, and **B**, 255 MB. They are not in the repository. Any large design works for the tests.

## The short version

A design left alone for eight seconds gives back everything that can be built again quickly. The same session by hand (zoom, picker, variables, exchanging a set, search, undo, a second tab) ended at 907 MB before and at 310 to 405 MB now. Repeated work levels off, and no leaks were found.
All numbers here come from `figtool`, which uses the same library without a window. **The app itself has not been measured yet: the hand steps below are open.**

## Who lets go of what, and when

| When | What goes | Where |
|---|---|---|
| The view and the design rest for 8 s | Contents of layers far from the view (about 20,000 stay, the nearest), drawings of layers that changed since, squares beyond 60 | `Tern/Resting.swift`, `FigCodec/Folding.swift` |
| A tab in the background that can't sleep, because it is unsaved or has steps to undo | The same, for its whole page | `Resting.away` |
| A tab in the background without changes | The whole engine; it is read again when the tab is shown. The last one used stays awake 60 s, or 20 s when it is very large | `Browser.tidy` |
| The Mac is short of memory | At once: nearly everything that can be made again; about 4,000 layers stay | `Browser.swift`, `Resting.short`, `Engine.ease` |
| A mode or variable changes | Old drawings, at once, layer by layer | `FigCodec/Modes.swift` (`Relook`): every `copy = nil` there matters |
| A large exchange of variables | Its records move to a temporary file (from 8 MB on, if the disk has room) | `FigCodec/Packing.swift` |
| Another page opens | Steps for undo let go of layers and keep records only | `Scene.loosenSteps` |

Folding puts contents back to "not read yet"; looking at a layer builds it again. It works in turns of about 4 ms on the main thread and stops as soon as somebody does something.

### The rule for new code

**Code that keeps a `Node` while nobody does anything must be known to `Resting`.** Otherwise the layer it holds may be replaced and its changes go nowhere. There are three ways:

- `whole`: nothing inside this layer is touched. The selection, opened rows of copies, and the layer the colour window is open for.
- `keep`: the layer stays the same object, its contents may go. Rows, names on the canvas, the layer under the pointer.
- `free`: no folding at all meanwhile. Pop-ups, trials, typing, editing points, link mode, comparing, a mode change that is still running.

Checked so far: the colour window and its library, colours in the selection, the variables list and comparing sets (both in a pop-up or keeping only numbers), counting the use of modes, names on the canvas, slots. Steps for undo protect their own layers, and so do background blurs and patterns.

A thread that reads the page through `Engine.shared` or `Engine.sync` is noticed by itself (`Engine.isRead`, `FigCodec/Reads.swift`): folding waits until one second after it is done. Layers handed to the window later than that have to be looked up again.

### The file of an open design

The app keeps a private copy of an open file (on the same disk it takes no room). Pictures are read from the original while nobody has touched it, because the Mac often still has it in memory; after any change to the file they come from the copy. Reading goes through a buffer, not a mapping, so it can't crash when the file is cut short.

### Saving

Every part of a saved file carries a checksum. The note `meta.json` is written anew each time and needs its own. Until December 2026 a design made in Fugma got a wrong one when it was saved again. Such files open without complaint and are right after the next save.

## How to measure

Build with `swift build -c release --product figtool`.

| Command | What it shows |
|---|---|
| `figtool <file> handsteps [page]` | The session by hand, step by step: footprint, highest, held by the program, layers, squares. `HAND_LOOK=1` also compares pictures before and after folding, and edits and undo across it. `HAND_OTHER` is the file for the second tab, `HAND_KEPT` a folder for unpacked data |
| `figtool <file> keepertest [page]` | Folds while something still needs layers: colour window, colours in the selection, names, reading threads, slots |
| `figtool <file> touchtest` | The file is written over, cut short, deleted, replaced, or changed while drawing. Same pictures, same saved design, nothing holds the file after closing |
| `figtool <folder> sumtest [file]` | Checksums of saved files, through three saves, closing, opening and saving again |
| `figtool <file> holdtest` | The file is emptied while open; memory asked back; copy and paste of all layers |
| `figtool <file> soak <seconds>` | A long session; says whether the least held grows |
| `figtool <file> guard new.txt before.txt` | Speed against an earlier build |

In the app: `footprint $(pgrep -x Tern) | grep Footprint`, or the Memory column in Activity Monitor.

## Numbers

| | Before (8229f5e) | b845c18 | 73d2aea merged | 9019c99 merged, pictures from the file |
|---|---|---|---|---|
| A, page 1, after the session, left alone | 907 MB | 310 to 381 | 407 | 405 |
| of that held by the program | 706 MB | 152 | 161 | 155 |
| A, in another tab for a while | | | 279 | 266 |
| B, page 56, left alone | 923 MB | 374 | 343 | 379 |
| of that held by the program | | | 240 | 243 |
| B, in another tab for a while | | | 264 | 279 |

The last two columns were measured side by side in the same minutes, one run each; differences of 40 MB between runs are normal. Reading pictures from the original costs no memory at rest.

- Opening, before and at b845c18: A 96 to 100 and 98 to 102 ms; B 252 to 259 and 253 to 266 ms.
- Longest turn of folding: 4 to 6 ms. A step of scrolling is as fast afterwards as before, within the noise.
- Replacing a word in all of B: 34 to 39 s for 109,244 changes. It took 19 to 26 s before, but then left out about 34,000 texts.

## Tests on this branch

Run on the build with 9019c99 merged in, on A, B and a small design made in Fugma:

- `touchtest` 21 of 21 on each of the three. `sumtest` 30 of 30 with A as the other file; with B and the small one on the build before. `holdtest` 14 of 14 on A and the small one.
- The colour window, colours in the selection, names, reading threads, slots: see `keepertest` below.
- All others passed: `edittest`, `toolstest`, `structtest`, `arrangetest`, `pastetest`, `textedit`, `fidelity`, `replacetest`, `makingtest`, `newtest`, `damage`, `exits`, `threads`, `stress`, `endure`, `fuzz`, `replacememory`, `variablesmore`, `variablestest`, `canvastest`, `insidetest`, `gapstest`, `pickertest`, `slottest`.
- `kepttest` passes only with more than 4 GB free on the disk. With less, the app doesn't keep an unpacked copy, on purpose, and the test ends with "Index out of range". The test should say so; it doesn't yet.
- `keepertest`: everything in it is right on A, on page 56 of B and on the small design, including a colour window open for a layer in a slot (in A and B).

## By hand, in the real app

Open each design once and wait 20 seconds before you start: the first time, its unpacked data is still being written to disk and counts as memory (160 MB for A, 360 MB for B). Work on copies. The limits are estimates from the numbers above plus up to 170 MB for pictures, until steps 1 and 2 were done once.

1. **The session that ended at 564 MB.** On a copy of the 42 MB design repeat it: zoom to one screen; the picker with Libraries, pick a variable, undo; the Variables window; exchange a set; search; give a variable another value; undo three times; colours on this page; a second tab with one rectangle and a gradient. Close all pop-ups, go to A, clear the search, and leave the mouse alone for 15 seconds. Memory falls by itself. Expected: 200 to 350 MB. Without a window the same steps went from 907 to 310-380 MB.
2. **Nothing changed on screen while it did.** During those 15 seconds the canvas doesn't flicker. Then scroll, zoom out to the whole page, open rows in the layer list, click a layer deep in a component copy, change its colour, undo. All as usual, and no pause.
3. **Undo from before.** Change a layer and a main component with copies, scroll far away, wait 15 seconds, press Command-Z twice. Scroll back: both are as they were, also in the copies.
4. **Blurs.** Find a layer with a background blur, wait 15 seconds, then change the colour of something behind it. The blurred area changes too.
5. **Rows, selection and open windows.** Open a few frames and copies in the layer list and close some again, select a layer inside a copy, open its colour window, wait 15 seconds. The selection, the rows and the panel stay, and the colour window still changes that layer. Do it again with "Colours in selection", and with Select Same pressed exactly when the 8 seconds are over: everything it finds is selected.
6. **Save three times.** Make a new design, save, change something, save, once more, close it, open it, save again. In Terminal `unzip -t` on the file says "No errors detected". Older files that say "bad CRC" for meta.json open without a word and are right after the next save. If possible, open one in Figma. (`figtool <folder> sumtest <file>` does the same without a window.)
7. **A long session.** Open B. For 15 minutes scroll, zoom, select, move, recolour, undo and redo on the seven fullest pages. Write down the memory every 3 minutes, 15 seconds after you stop. It stays under 450 MB at rest and 900 MB at any time, and the last three numbers lie within 80 MB of each other. A number that keeps rising is a fault.
8. **Closing gives it back.** Close B without saving, with the component list open. After 10 seconds memory is below 250 MB. Open and close B five more times: at most 40 MB more than after the first.
9. **Many tabs.** Open A, B and six small files; change something in A. Look at each, then wait 90 seconds. Under 600 MB. Click A: the same page, place and selection, and undo works.
10. **Replace a word in the whole file of B** that occurs thousands of times. The line counts up; Esc stops it with nothing changed. When it runs to the end, no text is refused because of the size of the job. It takes up to 40 seconds. Memory falls below 900 MB within a minute.
11. **Short of memory.** With B open run `sudo memory_pressure -S -l critical`. Nothing goes blank, and memory falls.
12. **The file goes away.** Open A from a USB stick, wait 10 seconds, pull the stick out. Go to other pages with photographs: they show, and Fugma doesn't quit. Export to the desktop and open that: complete.
13. **Copy, then leave.** Copy a frame, a section and a main component in A, close A, open B and paste each. They appear with pictures and text.
14. **Agents.** Duplicate a section through an agent. It is copied; undo takes it back.
15. **Speed.** `figtool <file> guard new.txt before.txt` on both designs. A line that says SLOWER counts only if it does so three times with nothing else running.

## What is left

- Folding with slots that a copy filled itself has no finished test. In a first version these held: undo and redo while the step still knows the layers, the same picture after folding, a layer borrowed for a trial. Not shown: undo after another page was open in between. The test kept old layers after `Scene.renew`, which puts new ones on the page, and failed the same way without folding. Look the copies up again after `renew`.
- None of the 15 steps has been done in the app. Steps 1, 2, 5 and 11 matter most: folding with a real layer list, the colour window and real memory pressure were never run there.
- No file saved by this branch has been opened in Figma. Other programs unpack them without complaint.
- Changing a font everywhere takes about 8 s on the fullest page of A. Skipping the arrangement of text in copies brought 4.6 s, but left 51 copies with wrong lines, so it was taken out. Leave it unless there is a way that keeps the arrangement.
- An agent that copies a section uses the same code as Duplicate; it was not tried through a real agent.
- Opening times were not measured again after the pictures began to come from the original file.
