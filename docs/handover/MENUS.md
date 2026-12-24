# Menus, shortcuts, Variables window and Libraries: Figma beside Fugma

## Read this first

"Now" and "done" below mean written. There are two parts.

- **In the code:** the word "collection" in messages, and Figma's names for the places a variable may be used. Tests pass.
- **In `docs/handover/menus-app.patch`, not in the code:** everything else marked Now, changed, added or done in sections 1 to 5. Its app part has never been through a successful build: the only try stopped at two lines elsewhere that are repaired since. The compiler named no error in the patch, which is a good sign and no proof. Nobody has clicked through it.

To bring it in:
1. `git apply docs/handover/menus-app.patch` from the top of the repo. It was made on the commit that added this file.
2. `tools/check.sh` for compile errors, then a release build of figtool and Tern.
3. `figtool menustest Sources/Tern` must say 0 bad. At the last run one word was wrong ("Dev Mode", the item is called "Inspect"). That is corrected in the patch, the test has not run since. Its other checks, on order and lines, passed.
4. `tools/test.sh`, then try it by hand (section 7), commit, and delete the patch file.

In the patch: the order of every menu is one list in `Sources/FigCodec/MenuPlan.swift`; `Sources/Tern/MenuBar.swift` fills the menus from it and holds the new commands. An item the plan does not name lands at the end of a fitting menu in the bar and is left out of the right click. Menus inside menus are in `Popup.swift` (`MenuEntry.more`). Figma calls "Inspect" Dev Mode: rename it if the rest of the app follows.

Marks: **H** stated on a Figma help page. **?** known behaviour, please look in Figma (help pages give no full menu order anywhere). Work: S under an hour, M half a day, L more.
Rule: right click shows only Figma's items. What only we have stays in Actions (Cmd+K) and at the end of the fitting menu in the menu bar. A Figma shortcut always wins.

## 1. Right click on a layer (canvas and layer list)

| Figma, in order | Source | Ours before | Now |
|---|---|---|---|
| Copy | ? | Copy | same |
| Paste here | H | in second place | same place as Figma |
| Paste to replace, Shift Cmd R | H | yes | yes |
| Copy/Paste as > code, SVG, PNG (Shift Cmd C), link (Cmd L), properties (Opt Cmd C, V) | H, order ? | seven single lines | one submenu |
| Select layer > layers under the pointer | H | Select layer… opened a second list | submenu, canvas only |
| Move to page > | H | missing | missing, M: two pages in one undo step |
| Bring to front, Send to back | H, order ? | yes | yes |
| Group selection, Frame selection, Ungroup, Rename, Flatten, Outline stroke, Use as mask | order ? | spread over three groups | one group |
| Set as thumbnail | ? | missing | missing, M |
| Add auto layout, Create component | order ? | spread | one group |
| More layout options > | ? | missing | missing, M |
| Instance: Swap instance > | H | missing | missing, M: list of related components. The panel swaps |
| Instance: Detach instance, Reset all changes, Main component > Go to, Push changes | H, order ? | single lines | submenu |
| Main component: Main component > Add variant | H | single line | submenu |
| Show/Hide, Lock/Unlock | ? | Show or Hide, Lock or Unlock | one word pair each |
| Flip horizontal, Flip vertical | H | missing | added |
| Plugins, Widgets | ? | none | left out, we have none |

Gone from the right click, now in the menu bar and in Actions: Cut, Paste, Duplicate, Delete, Paste over selection, Copy text, Select matching…, Export…, Edit object, union and the other three, Tidy up, Wrap in new section, Mark as ready for dev, Create multiple components, Combine as variants, Select matching layers, Replace every use…, Return to instance, Reset slot, Zoom to selection.

**Empty canvas.** Figma: Paste here / Show/Hide UI / Actions… (order ?). Comments and cursor chat: we have none. Gone from ours: Paste, Select all, Zoom to fit, Zoom to 100%.
**Page list.** Figma: Copy link to page ?, Duplicate page H, Rename page H, Delete page H. Gone from ours: Add new page, Add page divider, Move up, Move down (dragging does it), all under File > Page.
**While typing.** Cut, Copy, Paste, Select all: unchanged.

## 2. Menu bar

Figma (? throughout, help names only a few): Figma, File, Edit, View, Object, Text, Arrange, Vector, Plugins, Widgets, Window, Help.
Ours before: Fugma, File, Edit, Arrange, Shape, Component, Page, View, Go, Window, Agent Access, Help.
Now: Fugma, File, Edit, View, Object, Text, Arrange, Vector, Window, Help. Component went into Object, Shape into Object and Vector, Go into View and Window, Page into File, Agent Access under Fugma. No item was removed.

Missing: Save to version history H (L), Set default properties ? (M), Copy as text of several (have), Slice, Comments (L), Pixel preview H (M), Pixel grid H (M), Resize to fit H (S/M), Suggest auto layout H (we guess on Shift A), Pack, Distribute left and so on ? (S), Create link H (the Text panel has it), Smooth join ? (M), Hide other layers ? (S).

## 3. Shortcuts

Wrong before, changed:

| Keys | In Figma | Ours was | Now |
|---|---|---|---|
| Opt Cmd A | Select matching layers H | Add auto layout | as Figma; auto layout keeps Shift A |
| Shift Cmd E | Export (H for versions, ? else) | Export .fig | Export selected; Export .fig has none |
| Shift M | Measure H | Variables | free, measure is missing; Variables is in the rail and menus |
| Shift Cmd \ | Minimize UI H | nothing, Shift \ did it | as Figma; Shift \ is gone |
| Opt Cmd O | Outline stroke ? | Shift Cmd O | Opt Cmd O, the old one still works |

Missing before, added: A Frame tool H, Shift T annotation H, I and Ctrl C pick color H, Shift G layout guides H (beside Ctrl G), Shift Cmd ' snap to pixel grid H, Shift Cmd 7 and 8 lists on whole text layers H, Shift Cmd X strikethrough on whole layers ?, Ctrl Opt Cmd K main component ?.

Still missing: Shift Enter duplicate variable H (S), Cmd ' pixel grid H, Ctrl P pixel preview H, Opt Shift Cmd R resize to fit H, Ctrl Shift A suggest auto layout H, Opt Cmd S version history H, Shift Cmd U link H, Shift M measure H, Shift I insert H, Opt 1/2/3 left rail H, Shift C and C comments ?, S slice ?, Opt Space box selection H.

Same: V, H ?, K ?, F, Shift S, R, L, Shift L, O, P, Shift P ?, T, Shift Cmd K; Shift 1, Shift 2, Cmd + and -, Shift 0 ?, Z ?; Cmd A, Shift Cmd A, Enter, Shift Enter, Tab; Cmd C X V D, Shift Cmd V, Shift Cmd R, Shift Cmd C, Opt Cmd C and V ?, Cmd L ?; Cmd G, Shift Cmd G, Cmd Delete, Opt Cmd G, Cmd R; Shift A, Opt Shift A; Opt Cmd K, Opt Cmd B ?; Ctrl Cmd M, Opt Shift U S I E, Opt Shift F, Cmd E ?; Shift H, Shift V; Cmd ] [ with and without Opt; Opt A H D W V S; Ctrl Opt H V T ?; Cmd B I U, Opt Cmd L T R J ?, the < > keys; Shift X, Shift /, Opt / ?; Shift Cmd H, Shift Cmd L ?; Shift R ?, Shift O ?, Ctrl G; Shift D, Shift E; Shift Space ?, Opt Cmd Enter ?, N, Shift N ?, Page up and down ?; Cmd K, Cmd /, Cmd F, Ctrl Shift ?; Cmd \ ?; Opt L ?.

Only ours, on no Figma key I know: M next mode, Ctrl N annotations, Ctrl Cmd arrows earlier view, Cmd P go to page, Opt Cmd I inspect, Shift Cmd T reopen tab.

## 4. Variables window

| Part | Figma | Ours now | State |
|---|---|---|---|
| Name | collection | collection | messages in the code, window in the patch |
| Where a variable may be used | Frame fill, Shape fill, Text fill, Stroke, Effects, Corner radius, Gap, Opacity and so on | same words | in the code |
| Bottom | Create variable H, nothing else | Create variable, Details, a note | wrong, S |
| Types | Color, Number, String, Boolean H; True, False | Color, Number, Text, Yes or No; Yes, No | wrong, S |
| Left | collections, groups of the open one under it, a click filters H | collections only, groups are heads in the table | wrong, M |
| More options button | Create, Rename, Delete, Reorder collections H | a button to create, one for JSON files | wrong, S; the Reorder popup with Sort A to Z M |
| Row on hover | Edit variable icon H | none | missing, S |
| Edit variable | name, description, code syntax, hide from publishing, a tab Scope H | a Details panel with description, code names, places and hiding | wrong, S/M |
| Several | Cmd and Shift click, Edit variables H | one at a time | missing, M |
| Row, right click | Edit variable, Duplicate variable ?, New group with selection, Copy, Paste, Delete variable H, order ? | eleven items of ours | wrong, M: copy, paste and new group need code in FigCodec |
| Value, right click | Create alias, Detach alias H | five wordings | wrong, S |
| Group, right click | Ungroup, Duplicate group, Delete group H | New, Rename, Delete | wrong, S/M |
| Mode, right click | Set as default, Move column left, Move column right, Duplicate mode H, Rename mode, Delete mode ? | same deeds, other words | wrong, S |
| Mode, right click | Import mode, Export mode H | only whole collections | missing, M |
| Collection, right click | Export modes H, Rename, Delete ? | ten items | wrong, S |
| Rows | name and values | also how many layers use it | extra, S: put it in the tooltip |
| Timing, Easing types | H | none | missing, L |
| Minimize, Expand | H | window over the canvas | missing, M |

Only ours, to move to Edit > Variables in the menu bar once the right click is Figma's: show layers that use it, compare collections, use another collection, duplicate collection, opacity of an alias, import and export JSON. They work on the open collection or chosen variable and are off when the window is closed. Until then they stay where they are.

The code: `VariableList.swift` (window and table), `VariableSets.swift` (details, files, use another collection), `VariableDetails.swift` and `VariableEdit.swift` in FigCodec. Notes for whoever does it:
- The left list keeps its lines as heading or collection. Make that heading, collection or group, and keep the open group as state; the table then shows only names starting with it.
- Paste should give a value to the mode of the same name, else to the one at the same place. An alias to something the other file does not have becomes the value it had. Links between variables pasted together must lead to the new ones.
- Several edits become one undo step with `scene.recorded { }`.
- `DriveFixVariables.swift` finds types by their words, change it along.

## 5. Libraries tab and Apply variable

| Figma | Ours now | State |
|---|---|---|
| All libraries H | same | in the patch |
| Search | same | in the patch |
| Number field: Apply variable, Detach variable H | same | in the patch |
| list or grid H, by library and folder H | yes | done before |
| Rows: swatch and name | also the color code at the right | extra, S: put it in the tooltip, keep it searchable |
| Right click: Edit style H, Edit variable ? | nothing | missing, S: `edits(_:)` in `LibraryTab.swift` already opens both |
| = in a number field opens the list H | nothing | missing, S/M |

## 6. Open questions, to look up in Figma

1. The exact order and the lines between groups in the right click on a frame, a text, an instance, a main component, several layers, the empty canvas and a page.
2. The full order of File, Edit, View, Object, Text, Arrange and Vector in the menu bar.
3. Help pages give both Ctrl G and Shift G for layout guides, and Shift Cmd V for two things. Which are true today?
4. Is it Shift Cmd E or something else that exports the selection? Is outline stroke Opt Cmd O or Shift Cmd O?
5. Which of the shortcuts marked "?" in section 3 hold.
6. The order of the right click on a variable, a mode and a collection.

## 7. Order to do it in

1. Bring in the patch (top of this page). Try sections 1 to 3 by hand: right click on each kind of layer, the menus inside menus with mouse and arrow keys, every key in section 3, typing in a text layer with A, I and Shift T.
2. Answer the questions in section 6 and correct `MenuPlan.swift`.
3. Variables window, small things: types, bottom row, value, mode and collection menus, hover icon.
4. Groups at the left, then several at once, then copy, paste and groups.
5. Edit > Variables in the menu bar, and take our own commands out of the right click.
6. Libraries: rows, right click, the = key.
7. Missing menu items: Move to page, Swap instance, pixel grid and preview, resize to fit, measure.
8. Large: version history, comments, Timing and Easing variables.
