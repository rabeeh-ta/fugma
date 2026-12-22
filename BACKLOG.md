# Tern backlog

Worked top to bottom. An item is ticked only after it has been used by hand (TERN_DRIVE) and, if it changes files, exported and reopened. Tern keeps its own design, name and icons.

## 1. Speed
- [x] 255 MB file fully drawn in under 1.5 s (0.87 s in the app, 22 Dec 2026; 42 MB file 0.46 s)
- [ ] No main-thread stall over 16 ms while scrolling, zooming, searching or drawing
- [x] Memory under 500 MB with the 255 MB file open (455 MB)
- [ ] Export of the 255 MB file still peaks near 1 GB: compress in a stream
- [ ] Hands-on session with the 255 MB file, including trackpad scroll and pinch

## 2. Looks exactly as designed
- [ ] Layer blur, background blur, noise
- [ ] Angular and diamond gradients, pattern fills
- [ ] Masks made from groups, alpha masks
- [ ] Emoji and text decoration (underline, strikethrough)
- [ ] Page background colour from the file
- [ ] Close-up check of 20 screens across both files

## 3. Browsing
- [x] Reopen where you left off
- [ ] Search the whole file, not only the current page
- [ ] Previous and next page and screen shortcuts
- [ ] Tabs for several open files
- [ ] Screen names above frames on the canvas
- [ ] Assets and colour variables browser
- [ ] Full-screen view with panels hidden

## 4. Getting things out
- [ ] Save or copy any layer as PNG (1x, 2x, 3x)
- [ ] Save as SVG and PDF
- [ ] Copy text, copy colour
- [x] Distances between layers while holding Option
- [x] Right-click menu

## 5. Editing
- [x] Move, resize, rotate, flip, corners, opacity, fills, strokes, rename, hide, undo
- [x] Draw frame, rectangle, ellipse; duplicate, delete, reorder
- [ ] Edit text, with fonts installed on this Mac and a clear notice when one is missing
- [x] Select several layers, marquee, edit them together
- [x] Snapping and alignment guides
- [x] Copy, cut and paste, also between files
- [x] Group, ungroup, frame selection
- [ ] Effects editing, gradients editing, line tool
- [ ] Auto layout editing with reflow
- [ ] Edit layers inside component instances
- [x] Drag to reorder and change parent in the layer list
- [ ] Add, rename and delete pages

## 6. Interface polish
- [x] Component library merged: light and dark themes, colour picker, searchable dropdown, icons for opacity and corners
- [x] Menus and pickers stay inside the window; picker can be dragged
- [ ] Right-click menu in the app's own style
- [ ] App icon
- [ ] Shortcut sheet, tooltips with shortcuts
- [ ] Clear messages for damaged, unsupported or very large files
- [ ] VoiceOver and full keyboard check

## 7. Trust
- [ ] Autosave edits so a crash loses nothing
- [ ] Exported file imports into Figma (needs an upload; only if asked)
- [ ] Damaged-file tests for the reader

## Left out on purpose
AI features, prototyping, comments, sharing, live collaboration, plugins, pen tool, building components.

## 8. Claude and Codex as a second user
- [ ] Built-in local connection: an agent joins the open file with its own name, cursor and selection
- [ ] Read: pages, layer tree, properties, text, variables, selection, PNG of any layer
- [ ] Write: everything a person can do in Tern, shown live and undoable in one step
- [ ] Join and leave are visible; off switch and read-only switch
