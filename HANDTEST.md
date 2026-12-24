# Tried by hand

A feature is done only when it was used with the mouse and keyboard in the real app, from start to finish: make it, change it, undo and redo, save, close, open again, play it if it can be played, and open the file in Figma. Tests in code come on top of that; they don't replace it.

"Works" means seen working in the app. Everything else is open, also when its tests in code pass.

| Feature | In Fugma | After save and reopen | In Figma |
|---|---|---|---|
| Open, export, close and quit dialogs inside the window | Works (24 Dec) | Works | - |
| Prototype: links, scrolling, fixed bar, pop-ups | Works (24 Dec) | Works | Works |
| Component from the list, variant, words in a copy | Works (24 Dec) | Saved, not looked at again | Works |
| Stroke, shadow, dragging a number | Works (24 Dec) | Saved, not looked at again | Open |
| **Variables:** make a set, light and dark, colours and numbers; use them on a fill and on corners; switch the mode; change a value; undo and redo | Works (24 Dec) | Works | Works |
| Variables: one following another, rename, duplicate, delete | Works (24 Dec) | Works | Works |
| Variables: gaps, a list of 3,000 | Open | Open | Open |
| Styles: make, use, change everywhere, detach | Works (24 Dec) | Saved, not looked at again | Works |
| Auto layout: put around a text, padding, hug | Works (24 Dec) | Open | Works |
| Auto layout: direction, gap, wrap, fill, reorder by dragging | Open | Open | Open |
| Grid layout: columns, gap, swapping cells by dragging | Works (24 Dec) | Works | Works |
| Add a variant, change it, switch a copy to it | Works (24 Dec) | Saved, not looked at again | Works |
| Make a component by hand; its copy keeps its own words and grows with them | Works (24 Dec) | Open | Works |
| Component properties | Open | Open | Open |
| Take back all changes of a copy | Fixed, to be tried again | Open | - |
| Separate corners and border sides | Open | Open | Open |
| Draw a section, drag layers into it | Works (24 Dec) | Works | Works |
| Page dividers, ready mark | Open | Open | Open |
| Lists, trim to capitals, letter shapes | Works (24 Dec) | Saved, not looked at again | List works |
| Links in text | Open | Open | Open |
| Pictures: place, fit, fill, crop | Open | Open | Open |
| Noise, progressive blur, glass | Open | Open | Open |
| Copy and paste look, selection colours, rename many, outline view | Works (24 Dec) | Works | Open |
| Contrast of text | Works (24 Dec) | - | - |
| Select same | Open | - | - |
| Export a picture, keep the settings with the layer | Works (24 Dec) | Saved, not looked at again | Open |
| Scrolling and fixed layers set by hand in the Prototype tab | Open | Open | Open |
| Compare two versions, find and replace | Open | - | - |
| Several files, tabs dragged into another order, window size remembered | Open | - | - |
| An agent working in an open file while a person looks on | Open | Open | - |

**Last run, all in one (24 Dec):** a small app of two screens designed from an empty file by hand, with five variables in light and dark, a component and its copy, auto layout and links both ways. Saved as Habits, played, opened in Figma: same look, all variables, links work there too. Still to do: open it again in Fugma.

**Found and fixed along the way:** Tab stayed in the same field after a change; a copy's own link lost against its component's; ⇧A, ⌘B, ⌘I and ⌘U on a selected layer did nothing; a double-click on a name in the layer list didn't rename; a copied screen landed on top of the original.
