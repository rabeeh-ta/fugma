# Fugma backlog

Worked top to bottom. An item is ticked only after it has been used by hand (TERN_DRIVE) and, if it changes files, exported and reopened. Fugma keeps its own design, name and icons.

## 1. Speed
- [x] 255 MB file fully drawn in under 1.5 s (0.87 s in the app, 22 Dec 2026; 42 MB file 0.46 s)
- [ ] No main-thread stall over 16 ms while scrolling, zooming, searching or drawing
- [x] Memory under 500 MB with the 255 MB file open (455 MB)
- [x] Export of the 255 MB file compresses in a stream (6 MB on top of the open design, was 396 MB)
- [ ] Hands-on session with the 255 MB file, including trackpad scroll and pinch

## 2. Looks exactly as designed
- [x] Layer blur, background blur, noise
- [x] Angular and diamond gradients (no real file here uses them, so only tested on made-up layers)
- [x] Pattern fills (no real file here uses them, so only tested on made-up layers)
- [x] Masks made from groups, alpha masks
- [x] Underline and strikethrough
- [x] Check emoji on a real file (one emoji found; small ones were drawn too large)
- [x] Page background colour from the file
- [x] Close-up check of 27 screens across both files (inside and outside borders were twice as thick as they should be)
- [ ] Pasting a pattern into another file brings the layer it repeats

## 3. Browsing
- [x] Reopen where you left off
- [x] Search the whole file, not only the current page
- [x] Previous and next page and screen shortcuts
- [x] Tabs for several open files
- [x] Screen names above frames on the canvas
- [x] Assets and colour variables browser
- [x] Full-screen view with panels hidden

## 4. Getting things out
- [x] Save or copy any layer as PNG (0.5x to 4x)
- [x] Save as SVG and PDF
- [x] Copy text, copy colour
- [x] Distances between layers while holding Option
- [x] Right-click menu

## 5. Editing
- [x] Move, resize, rotate, flip, corners, opacity, fills, strokes, rename, hide, undo
- [x] Draw frame, rectangle, ellipse; duplicate, delete, reorder
- [x] Edit text, with fonts installed on this Mac and a clear notice when one is missing
- [x] Select several layers, marquee, edit them together
- [x] Snapping and alignment guides
- [x] Copy, cut and paste, also between files
- [x] Group, ungroup, frame selection
- [x] Effects editing, gradients editing, line tool
- [x] Auto layout editing with reflow
- [x] Edit layers inside component instances
- [x] Drag to reorder and change parent in the layer list
- [x] Add, rename and delete pages

## 6. Interface polish
- [x] Component library merged: light and dark themes, colour picker, searchable dropdown, icons for opacity and corners
- [x] Menus and pickers stay inside the window; picker can be dragged
- [x] Right-click menu in the app's own style
- [x] App icon
- [x] Shortcut sheet, tooltips with shortcuts
- [x] Clear messages for damaged, unsupported or very large files
- [ ] VoiceOver and full keyboard check

## 7. Trust
- [x] Autosave edits so a crash loses nothing
- [ ] Exported file imports into Figma (needs an upload; only if asked)
- [x] Damaged-file tests for the reader

## Left out on purpose
AI features, prototyping, comments, sharing, live collaboration, plugins, pen tool, building components.

## 8. Claude and Codex as a second user
- [x] Built-in local connection: an agent joins the open file with its own name, cursor and selection
- [x] Read: pages, layer tree, properties, text, variables, selection, PNG of any layer
- [x] Write: everything a person can do in Fugma, shown live and undoable in one step
- [x] Join and leave are visible; off switch and read-only switch
- [ ] Use it over SSH: Claude or Codex on a server, Fugma on this Mac (work out with the user after the main app is built)

## 9. Second round: functions people expect from a design tool
On hold: the user decided on 22 December 2026 to finish the main app (sections 1 to 8) first and do these later.
Built in Fugma's own design. Ordered by how useful they are to someone who mostly browses.

### Looking and handing over
- [x] Create a new design from nothing: start screen and ⌘N
- [x] Inspect view: size, spacing, colours, text style and CSS / Swift / Android values of a layer, click to copy
- [x] Export several layers at once; SVG, PDF, JPG, PNG; the designer's own export settings from the file
- [x] Compare two versions of a file and highlight what changed (File > Compare with…)
- [ ] Rulers, guides, layout grids and pixel grid, including the ones saved in the file
- [ ] Outline view, and pixel preview
- [x] Play a prototype: follow the links and transitions the designer already set (viewing only)
- [ ] Read, add and change annotations (comments are not part of a .fig file)
- [ ] Contrast check for text

### Finding and changing
- [x] Command panel: type any action or menu item
- [x] Find and replace text, colours and fonts across the file
- [ ] Select all with the same fill, stroke, font or component
- [ ] All colours in a selection, changed in one place
- [ ] Copy and paste properties between layers
- [ ] Batch rename

### Components and variables
- [x] Swap an instance, change its variant and properties
- [x] Edit overrides, reset them, detach, go to the main component
- [x] Switch variable modes (for example light and dark) to look at a page, or for good on a frame or page; list and change variables
- [ ] Apply and edit colour, text and effect styles

### Building
- [x] Auto layout: direction, gap, padding, alignment, wrap, fill / hug / fixed, with live reflow
- [ ] Constraints when a frame is resized
- [ ] Gradient, image fill, shadow and blur editing
- [ ] Line, arrow, polygon, star; combine shapes; masks
- [ ] Scale tool; place images by drag and drop or paste
- [ ] Pen tool and vector point editing

### Keeping work safe
- [ ] Local version history with names and restore

## 9b. For the designer who will work in it
Added 23 December 2026. Taken from what two real designs were built with, most used first (numbers: both together).
- [ ] Components: make one, variants and sets, properties for yes/no, text, swap and slot (15,000 components, 146,000 copies)
- [ ] Variables: use one for a colour, size, gap or corner while designing; make and edit sets and modes (3,000 variables)
- [ ] Shared styles for text, colour and effects: apply, make, change everywhere (111,000 texts use one)
- [ ] Prototype links: draw them between screens, hover and click states, transitions (65,000 layers)
- [ ] Constraints, smallest and largest size, fixed proportions (39,000 layers)
- [x] Vectors: pen and pencil, point editing, arcs, combining shapes, flatten, outlines of strokes (20,000 layers). Not yet: lines that look hand-drawn, shapes in component copies
- [ ] Images: place, fit, fill, crop (6,000 fills)
- [ ] Text: bullets, numbers, links, case, underline, cutting off after some lines
- [ ] Wrapping and grid auto layout, sections, dashed lines, corner smoothing
- [x] Masks, polygons, stars
- [x] Brushes, hand-drawn lines, changing widths, trims, repeated groups, noise, texture, glass and gradual blur
- [x] Compare noise, texture, glass, brushes and repeats with Figma side by side, and fit them to its pictures
- [x] Brushes join up where a closed shape starts and ends
- [ ] Compare brush lines on closed shapes with Figma: where its brush starts and how it meets itself
- [ ] Brush and hand-drawn lines are always centred in Figma; ours also allow Inside and Outside
- [ ] Animation tracks (one design has 137)
- [ ] The way back: a file saved here opens in Figma with everything intact

## 10. Last step: let others install it
- [ ] A disk image to download from GitHub Releases, with a link on the website
- [ ] How to allow the app in System Settings (Privacy & Security, Open Anyway): in the installation window that opens with the download, since macOS blocks the app before it opens (not on the website)
- [ ] A short welcome in the app the first time it opens
- [ ] Decide about a paid Apple certificate, which takes the warning away

- "Sticky" layers (stay in view until their own frame has scrolled past): Figma has them, Fugma scrolls them like the rest.
