# Components: copies, overrides, slots, and where new layers land

For whoever goes on with this part. It says how the code works, what is done, what is left, and what is easy to get wrong.
"Design A" and "design B" are two large private designs (about 150,000 and 500,000 records) that the checks were run on. They are not in the repository. Any large `.fig` with components, copies and slots will do for the same checks.

## How it works

**Layers and records.** `Scene` holds the records of the file; `Node` is a layer in the window. A copy (`INSTANCE`) has one record. The layers in it are built from the component's records and have `insideInstance == true`; they share the component's `index`. Two copies of a component therefore have layers with the same index: tell them apart by `outer`, the copy that has the record, and by the path from there (`spot(_:)`).

**What a copy changes** is in two lists in its record:
- `symbolOverrides`: what someone changed (words, colours, spacing, a swap). Read with `overrides(_:)`.
- `derivedSymbolData`: what was worked out from that (sizes, places, letters). Read with `derived(_:)`. **A size equal to the component's is left out**, here and in Figma's own files.

`Instances.swift` reads and writes both, `Component.swift` lists the differences and takes them back, `Copies.swift` renews what a change reaches.

**A change** goes through `scene.change`, `changeText`, `move` and so on, each returning a `Step`. `recorded { }` joins several into one undo step. In the window every change goes through `Editor.act`.

**Auto layout.** `Solver.swift` works out sizes and places and changes nothing. `Reflow.swift` runs during a step: it looks at the frames before the change, and settles them after it. A frame that the Solver would not have placed as the file has it (`Solver.agrees` is false) is left alone.

**When a component changes size or words**, `Making.swift` (`grown`, `grow`, `fresh`) updates all its copies, also the ones on other pages. Copies with nothing of their own are written on several cores.

**Slots** (`SlotEdit.swift`). A slot is a frame in a component tied to a slot property. A copy shows the component's layers there until something in the slot is changed. Then `fill` makes the copy's own layers: real records, kept apart from the page, named by the copy's slot property. The layer objects in the window stay the same ones; `slotted` holds the record of the contents. `Editor.act` does this through `filling` when a selected layer needs it. `resetSlot` goes back to the component's layers.

**Where new layers land** (`Landing.swift`). `landing(_:in:)` finds the innermost layer under a page point that takes layers: frames, sections, main components, and slots of copies. It passes over copies outside their slots, the room between variants, groups, and locked or hidden layers. `refusal(into:)` says why nothing can go there. `landed(in:at:)` makes the layer and puts it in the order the pointer shows, as one step. In the window, `Canvas.container` and `Canvas.taker` ask these, and `Editor.land` makes the layer. All drawing tools, text, pen, dropped and pasted pictures, SVG, pasted words, and components from the library use them.

## Done

- Typing in a copy inside copies: every frame around the words grows and shrinks.
- Gap, padding and side can be changed on a copy and on frames in it, and taken back.
- Slots: add, move, reorder, duplicate, delete, type, restyle, Reset Slot. The main component stays byte for byte the same.
- Copies with their own words as wide as the component's keep that width when the component's words change. Larger letters in the component reach copies with their own words. Before, such copies fell apart.
- Drawing into frames with auto layout, main components and slots, in the order under the pointer.
- A slot that fills makes its copy as high as its contents, up to the largest height. See below.
- Baseline alignment, spread of wrapped lines, grid styles, pictures in the library.
- Overrides one by one, after a swap, and single reset: `overridetest`.

## How high a slot is

The question: a slot that fills (`stackChildPrimaryGrow` 1) stands in a frame that fits its contents and has a largest height. Does Figma make it as high as its layers, or keep the component's height?

Counted in the sizes Figma stored (`figtool <file> fillsurvey`), for copies with their own layers in the slot:

| | Design A | Design B |
|---|---|---|
| As high as its layers | 77 | 348 |
| Frame at its largest height, slot smaller than its layers | 5 | 30 |
| Another size | 6 | 43 |
| Together | 88 | 421 |

So 82 of 88 and 378 of 421 follow one rule: **as high as the layers, up to the largest height**. The others don't point to a second rule. In A, 3 of the 4 looked at are 1 or 2 pixels too high. In B, most of those looked at stand in a frame 700 high that may be 720. Why is not known.

In every one of these the slot stood directly in the copy. **Neither design has a slot with another frame between it and the copy**, so that case is checked only on made-up components and not against Figma.

What the code does:
- The rule is used only for layers a change touches (`Solver.follows`). Opening a file moves nothing.
- A slot whose stored size the rule can't reproduce keeps it (`Solver.steady`). A row added there can be cut off. That is on purpose.
- `figtool <file> growbig` adds a layer to every such slot, and takes it back. A: 82 followed, 6 stayed. B: 417 followed, 34 stayed, 3 were refused, and 1 stood in a frame that was not in order. All came back as they were. B has more here than in the table, because this also counts hidden ones.

## Left

- **Preferred values** of a swap property are shown but can't be set. Figma names them by a component key. The keys stored in A and B match no component in the same file, so it is not known which key to write for a component that was never published.
- Slots and spacing in scaled copies are refused.
- Width and height of layers inside a copy can be Fixed, Hug or Fill, or a number, where the layer has auto layout or stands in a frame that has it (`SizeInside.swift`). The size of other layers in a copy stays the component's, and so do rows and columns. The squares on the canvas don't show for layers in a copy, and their width and height can't follow a variable yet.
- Copies that arranged their own layers follow a new gap, padding, side or layer in the component, also when the component stays as large (`CopyLayout.swift`). That works for components with auto layout. In others, a frame with auto layout further inside keeps the places it had in such a copy.
- Direction and wrap stay the component's. No copy in A or B overrides them.
- The handles for gap and padding on the canvas don't show on copies.
- "Paste Here" goes into the frame under the pointer, but to the end of its order, and moves up to the next frame without saying so when that one takes nothing.
- While drawing, no line shows where the layer will go. Dragging has one.
- When a component changes, copies are worked out anew without the check for odd slot sizes (`Reflow.arrange` is not careful), so an odd one can take the usual height then.
- Copies duplicated in version 0.2 can share the layers of a slot.
- Changes by agents don't make a slot the copy's own first.
- Words in copies whose font is not on the Mac can't be typed over. That is most of the texts still closed: 372 of 378 in A.

## Not tested

- With the mouse: drawing into auto layout, main components and slots, copies with their own words, and slots that fill. The checks call the same engine code as the window, but not the window itself. Typing in nested copies, spacing on a copy, and typing, duplicating and deleting in a slot were tried by hand and worked.
- By any check: baseline alignment, spread lines, pictures in the library, clicking a grid style.
- Colours tried live on a slot nobody has filled, and fields going back after a refusal there.
- `pickertest` failed 1 of 83 once under load and passed twice after. Which check it was is not known.

## Traps

- `Scene` caches by record. After writing a record by hand, use `patch` or `put`, never `doc.edits` alone.
- Layers made since the file was opened have an index beyond `doc.nodes.count`. `changed(_:)` always says "no" for them. This hid a fault for a long time.
- During `recorded`, `recorder` is the outer step and `making` the inner one. In a plain change `recorder` is nil.
- `Solver` trusts sizes it is given. A layer must be in `touched` to be worked out again.
- After a change compare the window with a fresh read (`scene.layer(index)`). Most faults here were a difference between the two.
- Undo has to give back the same bytes, not only the same look.
- In figtool `zip` is a variable. Write `Swift.zip`.
- A crash loses what figtool printed, unless the command sets line buffering with `setvbuf`.
- A test that calls `create` with a parent doesn't test where the pointer lands. Use `landing` and `landed`.
- `layouttest` and `flowtest` pick layers at random, so their counts differ from run to run.
- `instancetest` needs a page with copies and a main component. On another page it reports a failure that means nothing.

## Checks

`figtool <folder> <command>` makes its own design: `slottest`, `landtest`, `ownwords`, `nesttest`, `overridetest`, `insidetest`, `makingtest`, `sizestest`, `canvastest`.
`figtool <file> <command>` uses a real one and never writes to it: `slotbig <out>`, `nestbig`, `insidebig <out>`, `instancetest <page> <out>`, `layoutcheck`, `growbig`, `fillsurvey`, `slotwhy`.

Last run: slottest 126, landtest 220, ownwords 75, nesttest 221, overridetest 318, insidetest 113, makingtest 221, sizestest 80, canvastest 167, none failed. `instancetest`, `slotbig`, `nestbig` and `insidebig` passed on A; the last three passed on B too. `layoutcheck` agrees with the file for 51,126 of 51,127 shown frames in A and 196,550 of 196,570 in B, as before.

## By hand

1. **Drawing.** Make three rectangles, Shift+A. Press R and draw between the first two, inside the frame. The new one stands second and the frame grows. Cmd+Z once takes it back. Do the same with O, L, Shift+L, T, P, F and a star, and drop a picture there.
2. **Drawing into a main component** and into the slot of a copy: the same. Over a copy without a slot, the new layer goes to what is behind the copy.
3. **A slot that fills.** In a component that hugs its height and has a largest height, set the slot to Fill. In a copy, duplicate a row in the slot: the copy grows, and stops at the largest height. Delete rows: it shrinks, with no empty room.
4. **The same with a frame between** the slot and the component. If you have Figma, compare: this is the case no file proved.
5. **Own words.** Component with a text `2112`, and a copy with `1221`. Type something long in the component: the copy stays as it is. Make the letters larger in the component: the copy's letters grow, and the copy with them.
6. **Typing in a copy inside a copy.** Both grow, the main components stay. Shorter words: both shrink.
7. **A text in a slot.** Change colour, size and words. Other copies and the component stay.
8. **Moving into a slot.** Drag a shape from the page into it, reorder with the arrow keys, delete one. Each is one undo.
9. **Reset Slot** brings the component's layers back.
10. **Two copies never share.** Duplicate a copy with its own slot layers, delete one in the second. The first keeps it.
11. **Spacing.** Padding 30 on a copy: it grows, the component doesn't. Take "Spacing" back under "Changed here".
12. **A refusal.** Change the padding of a scaled copy. A note says why, and the field goes back.
13. **Save, close, open.** Everything from 1 to 11 looks the same.
14. **Options.** "By the first line of text" and "Spread out" in the auto layout options.
15. **Library.** The button beside the search switches to pictures. Click a grid style with a frame selected.
