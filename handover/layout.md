# Layout after Figma: where the work stands

Goal: someone who has used Figma for years finds everything where the hand expects it. The other files here: `PLACES.md` (every control, where Figma has it, where ours is, with the open questions at the top), `WORDS.md` (every changed word and its source), `DIFFERENCES.md` (what is still different; work through this one by hand beside Figma).

## Done in the code

- Tools in a floating bar at the bottom middle of the canvas, in groups that show the tool used last, with the switch between design and inspect (Shift D): `ToolDock.swift`.
- Top of the right side: Play, main button, tabs Design and Prototype, zoom with its menu. Top of the left side: file name with menu, hide button: `PanelHeads.swift`.
- The panel for selected layers: `Inspector.swift` holds the head, Position, Layout, Appearance; these stay and only take new values. Everything else is built for each selection into `Editor.extra` and put in order by `sortPanel`.
- Constraints unfold from a button after Y: a click chooses a side alone, Shift adds; Figma's words and order; dotted lines on the canvas (`HoldTies`). In a group the change goes to the layers inside.
- Lock aspect ratio beside W and H; Control lets go for one drag; a smallest or largest size sets the matching one on the other side.
- New in the panel: Clip content, blend mode of a layer (`LookChange.blend`).
- Shared styles have no group of their own. A button in the heads of Typography, Fill, Stroke, Effects and Layout guide opens them; a used style is one row with detach on hover and minus, everything else on right click.
- A color that follows a variable is one row without opacity. Contrast is only in the color picker.
- Component properties are bound at the setting itself; resets are a menu in the head of an instance.
- Flat neutral look, sizes and gaps measured from a picture at 1x: `Theme.swift`, `Controls.swift`.
- Words follow Figma, US spelling.

## Half done

- Item 5, left side: only the file head. Rows are 32 high with 24 of indent.
- Item 7, menus: words done, order not.
- Text style rows: while typing, the style row should follow the letters selected (`TextPanel.wear`). Written, never tried.

## Left, in this order

1. Look at everything under "Done" on screen, light and dark, small window, hidden panels. Most of it has only been compiled.
2. `DIFFERENCES.md`, first table: take the extras out of view, keep them in Actions and at the end of a menu.
3. Item 4, nothing selected: Page color, Styles (with plus), Export; nothing else.
4. Item 5: rail with File, Assets, Variables; Pages with search and plus; Layers with collapse all at the right of the word.
5. Item 6: color picker, order of tabs and buttons.
6. Item 7: order in the menu bar and the right-click menus.
7. Measure how long selecting a layer takes against release 0.3. It must not be slower. This was never measured for the new panel.

## Traps

- `Group` leaves a column of 32 points at the right for icons. A row that ends in an icon button or an `IconSlot` reaches into it, any other row stops before it (`Group.ends`). Build such rows with `Group.row` and `Group.pair`; don't set widths by hand.
- `Captioned` is a field with a grey word above it. Its second word lines up with the second field of a pair.
- `StylePanel` is no longer a visible panel. `Editor.showStyles` must run before the rows for text, fill, stroke and effects are built, because they ask it for their style row.
- `NSView` has a `menu`, `NSControl` a `stringValue`: don't name own properties like that.
- A button whose own action needs the button must hold it weakly, or each selection leaks one. Several older panels still do `var b: Button!; b = Button { ... b ... }`; worth cleaning up.
- `Editor.places` in `Inspector.swift` lists the section titles in order. A new or renamed section must be added there.
- Component properties and resets arrive a moment after the selection and stand above Position, so the panel can move down once. If that is felt, reserve the room or read them at once.
- Strings in code are changed, names of types, files and driver commands still say Colour and Notes.
- White on the blue of the main button has a contrast near 3, like Figma's. The gallery check allows it only there.
- `Gallery.swift` still checks heights and widths of the old controls in places; its picture checks have not been run since the new look.

## Open questions

They are the numbered list at the top of `PLACES.md`. In Figma's help pages these were settled: flow order Vertical, Horizontal, Grid with Wrap; constraints words, default and Shift; Lock aspect ratio with Control and Shift.
