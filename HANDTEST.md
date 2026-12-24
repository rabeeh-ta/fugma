# Tried by hand

A feature is done only when it was used with the mouse and keyboard in the real app, from start to finish: make it, change it, undo and redo, save, close, open again, play it if it can be played, and open the file in Figma. Tests in code come on top of that; they don't replace it.

"Works" means seen working in the app. Everything else is open, also when its tests in code pass.

| Feature | In Fugma | After save and reopen | In Figma |
|---|---|---|---|
| Open, export, close and quit dialogs inside the window | Works (24 Dec) | Works | - |
| Prototype: links, scrolling, fixed bar, pop-ups | Works (24 Dec) | Works | Works |
| Component from the list, variant, words in a copy | Works (24 Dec) | Works | Works |
| Stroke, shadow, dragging a number | Works (24 Dec) | Works | Open |
| **Variables:** make a set, light and dark, colours and numbers; use them on a fill and on corners; switch the mode; change a value; undo and redo | Works (24 Dec) | Works | Works |
| Variables: one following another, rename, duplicate, delete | Works (24 Dec) | Works | Works |
| Variables: gaps | Works (24 Dec) | Open | Open |
| Variables: a list of 3,000 | Works (24 Dec) | - | - |
| Styles: make, use, change everywhere, detach | Works (24 Dec) | Works | Works |
| Auto layout: put around a text, padding, hug | Works (24 Dec) | Works | Works |
| Auto layout: direction, gap, fill, reorder by dragging | Works (24 Dec) | Open | Open |
| Grid layout: columns, gap, swapping cells by dragging | Works (24 Dec) | Works | Works |
| Add a variant, change it, switch a copy to it | Works (24 Dec) | Works | Works |
| Make a component by hand; its copy keeps its own words and grows with them | Works (24 Dec) | Works | Works |
| Component properties | Works (24 Dec): words and yes/no | Works | Works |
| Take back all changes of a copy | Works (24 Dec) | - | - |
| Separate corners and border sides | Works (24 Dec) | Open | Open |
| Draw a section, drag layers into it | Works (24 Dec) | Works | Works |
| Page dividers, ready mark | Works (24 Dec) | Works | Divider works |
| Lists, trim to capitals, letter shapes | Works (24 Dec) | Works | List works |
| Links in text | Works (24 Dec) | Works | Works |
| Pictures: place | Works (24 Dec) | Works | Works |
| Pictures: fit, fill, crop | Works (24 Dec) | Works | Open |
| Pictures: exposure, contrast and the other adjustments | Works (24 Dec) | Works | Same colours |
| Noise, progressive blur, glass | Left out for now | - | - |
| Copy and paste look, selection colours, rename many, outline view | Works (24 Dec) | Works | Open |
| Contrast of text | Works (24 Dec) | - | - |
| Select same | Works (24 Dec) | - | - |
| Export a picture, keep the settings with the layer, export all | Works (24 Dec) | Open | Open |
| Scrolling and fixed layers set by hand in the Prototype tab | Works (24 Dec) | Works | Works |
| Compare two versions, find and replace | Works (24 Dec) | - | - |
| Several files, tabs dragged into another order, light and dark look | Works (24 Dec) | - | - |
| Auto layout: wrap, row gap | Works (24 Dec) | Works | Works |
| A whole app made through the agent connection (13 screens, 5 pop-ups, 31 components), played | Works (24 Dec) | Works | Works, plays the same |
| An agent working in an open file while a person looks on | Works (24 Dec), undone in one step | Works | - |

**Last run, all in one (24 Dec):** a small app of two screens designed from an empty file by hand, with five variables in light and dark, a component and its copy, auto layout and links both ways. Saved as Habits, played, opened in Figma: same look, all variables, links work there too. Opened again in Fugma: the same.

**Found and fixed along the way:** an empty page kept the rulers and colour of the page before; rulers were gone after closing a comparison; a divider opened like a page; a new page had another colour; layers that stay in place lost that in Figma unless they were in front; a copy's property showed the component's words instead of its own; Tab stayed in the same field after a change; a copy's own link lost against its component's; ⇧A, ⌘B, ⌘I and ⌘U on a selected layer did nothing; a double-click on a name in the layer list didn't rename; a copied screen landed on top of the original; a copy kept its old width after taking changes back; several texts together had no text settings; a new page had another grey than the first; adding a divider opened it.

## Version 0.3, by hand on 24 December
- [x] Holding the scroll wheel moves the board as far as the mouse, and leaves the selection alone (a real middle-button drag).
- [x] A newer version shows an Update button by itself. A damaged download and one signed with another key are refused, and nothing changes.
- [x] Updating with unsaved changes asks first. Keep for Next Time, Cancel then Restart, and Save all keep the change, and the design opens again.
- [x] Settings: Check now says when this version is the latest.
- [ ] Updating from a real GitHub release (0.2 can't: it has no updater, so 0.3 to 0.4 will be the first).
