# Differences from Figma that are left

The rule: where Figma has a thing, ours looks, stands, is called and reacts the same. What Figma doesn't have leaves the normal view and stays reachable through Actions (Cmd K) and at the end of a fitting menu; nothing is deleted. Allowed in view because Fugma works with files: open, save and export .fig, updates, and agents only when switched on.

This list comes from reading the code, not from a screen. "check" marks lines where Figma's side is not certain.

## Extras in view that should go

| What | Where in the code | Why it is still there, what to do |
|---|---|---|
| Button that flips the variable mode of the page (Light, Dark), with an arrow | second line of the file head, `ModeSwitch.bar`, `FileHead` | not begun; Actions already reaches the variable modes |
| Button to search the whole file | file head, `FileHead` | not begun; Figma has a Find entry in the left rail, check |
| Word "Edited" | file head, `Editor.edited` | not begun; tab already shows a dot |
| Previous and next page, fold | head of the page list, `PageList` | not begun; the keys Page Up and Page Down stay |
| Field "Find" above the layers | `main.swift` layout, `search` | not begun; Figma searches from one place |
| Number and filter button beside "Layers" | `main.swift` layout, `count` and `hands.sieve` | not begun; put collapse all there instead |
| Tabs Layers, Components, Styles | `Browser.mode` | not begun; Figma has a rail with File, Assets, Variables |
| Help text with nothing selected | `NewDesign.swift`, `showSizes`, `empty` | not begun |
| Button "Add a screen" on an empty page | `NewDesign.swift`, `makeSizes` | Figma shows a list of sizes only while the Frame tool is chosen |
| Sentence under the kind of layer | `Editor.note`: `fill`, `fillMany`, `limit` | not begun; the greyed fields say it, a tooltip can explain |
| Go to the file's folder name | second line of the file head | stands where Figma shows the project; harmless, check |
| Annotations, Dev status, Variables as groups of the design panel | `ExtrasPanel`, `HandoffPanel`, `VariableSets` | Figma shows annotations and status in Dev Mode, check |
| Scale group while the Scale tool is off | `scaler.show()` | should only show with the Scale tool, check |
| Four boolean entries, mask and reset icons in the head | `Inspector.buttons` | order and presence not checked for several layers |

## Look

| What | Why |
|---|---|
| Icons are system symbols | on purpose: no artwork from Figma |
| Constraints button shows one fixed icon, blue while open | Figma's icon shows the held sides in blue all the time |
| Type settings and advanced stroke settings unfold in the panel | Figma opens a small window beside the panel, check |
| Left panel is a little narrower and has no rail | item 5 is not begun |
| Colors of the light look are derived, not measured | there was only a dark picture |
| Color picker: order of tabs, contrast button, eyedropper, format and opacity | item 6 is not begun |
| Nothing selected: page color, styles, export | item 4 is not begun; the list of styles is missing there |

## Behavior, read from the code

| Action | Ours | Same as Figma |
|---|---|---|
| One click | outermost layer, or the layer directly in a top frame | yes, check inside sections |
| Double click | one level deeper; text starts typing; a shape opens its points | yes |
| Double click on a frame's name | goes to it (zoom) | no: Figma renames it there |
| Double click in the layer list | on the name renames, on the picture zooms to it | yes, check |
| Cmd click | deepest layer | yes |
| Shift click | adds or takes away | yes |
| Return | into the frame: all children; text: typing; shape: points | yes |
| Shift Return, backslash | parent | yes |
| Escape | ends what is going on, then the tool, then the selection | yes, check that nothing more is needed |
| Escape in a field | back to the canvas, selection stays | check |
| Tab, Shift Tab | next, previous layer beside it | yes, direction to be checked |
| Option Tab | next control of the window | ours |
| Option drag | copy | yes |
| Hold Option | distances | yes |
| Cmd drag of a side | frame changes, constraints are ignored | yes |
| Control while resizing | the locked ratio is let go once | yes, new, not tried |
| Scroll, pinch, Cmd scroll, wheel button and drag | move, zoom, zoom, move | yes |
| Number fields | sums, arrows by 1, Shift arrows by the big step, drag on the label | yes; Option drag and Return behavior, check |
| Cmd R on one layer | types the name in the layer list; with the list hidden a small panel | yes |
| Click on a side of the constraints picture | that side alone, Shift adds; the middle sets Center twice | yes, the middle is a guess |
| N, Shift N | next, previous frame | yes, check |
| M, Shift M, Shift D, Shift E | mode, variables, inspect, prototype | M and Shift M are ours |
| Right click menus and menu bar | words follow Figma, the order doesn't yet | no |
