# Fugma: where everything stands

**Updated 28 December 2026.** Start here. This is the one file that is kept current; `PROGRESS.md`, `BACKLOG.md`, `HANDTEST.md` and `GOALS.md` are older notes. Rules, build and tests are in [CLAUDE.md](CLAUDE.md), the details of each area in [handover/](handover/).

**Goal:** a designer who has used Figma for years opens Fugma and works at once, only much faster.

**The rule for everything, old and new:** if Figma has it, ours has the same place, name, look and behavior. What only Fugma has leaves the screen and stays reachable through Actions (⌘K) and the menu bar. The name, the logo and the icon drawings are our own.

| Mark | Meaning |
|---|---|
| ✅ | Tried by hand and works |
| 🧪 | Built, passes the automatic tests, not tried by hand |
| 🔨 | Half done |
| ⬜ | Not started |

## Build on your own Mac, then push

Always in this order. Don't count on GitHub to find a mistake first: it often has no free Mac.

1. `tools/check.sh` finds compile errors.
2. `./build-app.sh` builds the app. Open `build/Fugma.app` and try the change by hand.
3. `TERN_FONTS=<folder> tools/test.sh` must end with `ALL 25 PASSED`. The fonts are named in `CLAUDE.md`.
4. Update this file, commit, push `main`.

After a push GitHub builds it once more. A red X that says "The job was not acquired by Runner" means no Mac was free, not that the code is wrong: open Actions and press Re-run jobs. On 24 December this happened to the handover version twice, so it has **not been built on GitHub yet**. It was built on a Mac and passed all 21 tests.

New versions for users are still built and signed by GitHub, because only GitHub has the signing key. Wait for a green build before releasing one.

## Start here: the next jobs, in this order

1. ⬜ **Look at the branch `figma-ui` beside Figma**, part by part, in light and dark, in a small window. The questions to settle in Figma are numbered at the top of `handover/PLACES.md`.
2. 🧪 **Take our own extras off the screen.** The list is the first table of `handover/DIFFERENCES.md`.
3. 🧪 **Nothing selected:** page color, variables, styles, export. On `figma-ui`.
4. 🧪 **Left side:** rail with File, Assets, Variables; pages; layers with "collapse all".
5. 🧪 **Color picker:** order of tabs and buttons.
6. 🔨 **Menus, shortcuts and the Variables window:** `handover/MENUS.md`. The menus and shortcuts follow Figma, the Variables window does on `figma-ui`.
7. 🧪 **One small settings window beside the right panel.** Figma opens type settings, effects and stroke settings there; ours unfold in the panel. Four of the five parts below need it.
8. ⬜ **The finished parts, compared with Figma:** text, effects and images, export and inspect, prototype and Play, pen tools. Line by line in `handover/PARTS.md`.
9. 🧪 **Start screen** like Figma's.
10. ⬜ **The designer uses it for 10 minutes without help.** Every pause is a difference that was missed.

After each: build, all tests, by hand, update this file.

## Branch `figma-ui`: the whole interface in Figma's look

On this branch, **not merged**. First only the look and the places changed; since 25 December it also gets features Figma has and Fugma lacked, listed under **New on this branch**. No feature was taken out. The new look was pictured with the test driver, most parts in light and dark, and once in a window of 980 points. All 21 tests passed. Edits, undo, save and reopen checked with the driver. The words of all buttons, menus and tooltips were compared with `main`: every action still has a place. Hover, pressed and focus of the new parts pictured too. The label of a flow has a hover, but no pressed state, and the keyboard can't reach it. ⬜ A round by hand with a real design. ⬜ Typing with a real keyboard in Actions, the settings windows and the dialogs: tried only with the driver. ⬜ VoiceOver.

| Part | State |
|---|---|
| Typeface Inter, Figma's grays and blue, our own icons drawn on the same grid | 🧪 |
| Bar at the far left with the main menu, File, Assets and Variables; pages and layers beside it | 🧪 |
| Tabs, home tab, file name with its menu, Minimize UI | 🧪 |
| Right panel: head, Position, Layout, Appearance, Typography, Fill, Stroke, Effects, Export in Figma's measures | 🧪 |
| Nothing selected: Page, Variables, Styles, Export. With the frame tool: the ready sizes | 🧪 |
| Settings of strokes, effects, type, guides, exports, styles and interactions in one window beside the panel | 🧪 |
| Color window: Custom and Libraries, the kinds of paint as icons, a gradient's color in a window of its own | 🧪 |
| Variables window: collections, groups, table with lines, search, filter, Edit variable with Details and Scope | 🧪 |
| Prototype tab, Interaction window, flow labels on the canvas | 🧪 |
| Inspect in the order of Dev Mode: code or list, boxes for layout and style | 🧪 |
| Vector editing: a bar of its own over the tools; position, mirroring and corner radius in the panel | 🧪 |
| Files: a list at the left, cards, search, drafts | 🧪 |
| Player: icons at the top, options in a menu | 🧪 |
| Dialogs in the app's own look instead of the Mac's | 🧪 |

**Moved off the screen, still there:**

| Was | Now |
|---|---|
| Search and settings buttons at the top | ⌘F, ⌘, and the main menu |
| Find a layer, filter by kind, count | Actions › Find a Layer… |
| Find a page | Actions › Find a Page… |
| Tabs Components and Styles over the layers | Assets in the bar at the far left; Actions › Styles Panel |
| Button Variables | The bar at the far left, and Page › Variables |
| Add a screen | Frame tool, or Actions › Add Frame |
| Keep with the layer, in Export | The plus in Export keeps the settings. File › Export doesn't |
| JSON files of variables | ⋯ of a collection, the empty Variables window, and Actions › Open Variables from JSON… |
| How often a variable is used | Tooltip of the variable |
| Dev status | The icon `</>` in the head of a frame or section |
| Annotations of a layer without any | The tool beside the comments, or ⇧T |
| Join, Open Here and Done for points | The bar over the tools, and right click |
| Play from here | Select the frame, then Play, or press the label of the flow |
| List of links on this screen | Actions › Interactions on This Screen… |

**Still different from Figma:** gray text is a little darker, so it stays legible. No video fills, no device or background for prototypes, no "animate matching layers", no shape builder, no plugins or comments. The Styles section shows only when the file has styles, because a new style is made from a layer. The windows to open and save files are the Mac's own.

**New on this branch, as Figma has it.** All 🧪: tests and the driver, not tried by hand. The rules come from Figma's help pages; where those say nothing, the guess is in the list to compare at the end.

| Area | What |
|---|---|
| Dragging | A layer goes into the frame under the pointer, unless the frame is smaller. Space keeps it where it was, ⌃ puts it into auto layout without being arranged, ⌘ takes any frame. Groups follow what is in them |
| View | Arrows move the view 50 points, ⇧ 200, with nothing selected. The right button and the wheel can be set to pan and zoom. Pixel grid from 400% (⇧'). Outlines (⇧⌘O) with hidden layers and object bounds |
| Guides | Drag, copy with ⌥, ⌃ for free places, arrow keys, right-click menus on rulers and guides, distances with ⌥ |
| Frames | A click makes a frame of the last size. Double-click on a name on the canvas renames it. Resize to fit (⌥⇧⌘R) |
| Fields | Sums with `^`, `x` and brackets, `Mixed+100`, dragging with ⌥ at four speeds |
| Copies | ⌘D goes on in the same steps, turning too. ⌥⌘↑ and ↓ turn by 1°, with ⇧ by 15° |
| Moving and resizing | The layers themselves go with the pointer, not only a frame around them. Moving shows a picture of them, so it stays quick with large screens; it lies over everything until they are let go. Scaling (K) shows the layers growing too |
| Resizing groups, turned layers and lines | A group takes everything in it along. The box of a turned or flipped layer stands as the layer does, and its squares pull along the layer's own sides. Lines and texts take part when several layers are resized. A turned layer doesn't snap while it is resized |
| Smart selection | Layers with equal gaps have a ring each. A click marks one, ⇧ more, a double click all. Marked layers are moved, copied (⌘D), deleted and resized alone, and the others make room. In a grid a layer goes into a row or column, with ⌘ it changes places |
| Find and replace | ⌘F and ⌥⌘F open it in the left sidebar: this page or all pages, kinds of layers, Match case, Whole words, results to step through, Replace and Replace all. Replacing colors and fonts has its own window in the Edit menu |
| Keyboard | ⌥Space shows a cursor on the canvas: arrows move it, ⌘ arrows draw a box, Return selects, ⇧Return adds. Tools picked with the keyboard place a shape with Return. F6 goes from the canvas to the panels and the toolbar |
| Screen readers | Accessibility settings: layers in view can be read out and selected. Not tried with VoiceOver yet |
| Edges | The whole edge of a selection can be dragged. Two clicks on it hug the contents, with ⌥ fill the container |
| Auto layout | W, A, S, D and B in the alignment box. Remove all auto layout |
| Preferences | Nudge amount, snapping to pixels, points and layers, highlight on hover, additional labels, haptic tap |
| Components | Names inside instances, related components in Swap instance, Restore component, Wrap in new slot, Convert to slot (⇧⌘S). Another variant keeps a change only where both variants agreed; a set takes the variant with the same values |
| Names | Rename layers with Match, Rename to, Current name, numbers and regular expressions |
| Selecting | Select all with same properties, Select matching layers in other frames. Copy link to page |
| Single fills, strokes, effects, guides | A press left of a row highlights it, ⇧ and ⌘ take several. ⌘C, ⌘X, ⌘V on any layers, ⌘D, Delete, Esc. The handle at the left edge moves fills, strokes and effects. ⬜ Moving a noise or texture above or below a layer blur changes the list, not yet the picture. As many effects of a kind as Figma allows, the rest gray in the list |
| Auto gap | Between, Evenly, Around, in the menu beside the alignment box; also in code |
| Strokes | Dash cap, Reverse triangle, miter angle. Dashes start and end with half a dash on every side and are stretched to fit, compared with real files by their pixels |
| Shadows | Show behind transparent areas |
| Text | Lists that begin at the typed number, arrows and signs from typed letters, smart quotes, a box for links (⇧⌘U), an address pasted over words links them, a press on another text goes on there, a picture pasted while typing, font filters. New text and pencil lines are white on dark |
| Type settings | A sample at the top shows what the row or button under the pointer does. Small caps, superscript and subscript (made from smaller letters where the font has none), hanging quotes and hanging lists. ⌘B and ⌘I over a text style keep the style. Strokes on text: side, joins, dashes. They also open for several texts at once and show Mixed where these differ |
| SVG files | Come in through Place image, drop and paste, also together with pictures, as a tree of layers: groups, clip paths, masks, repeated parts, style rules, pictures inside, shadows and blurs. A message names what was left out. Placing 2,000 shapes makes the app wait up to a second (test build) |
| Noise and texture | Their size has an X and a Y |
| Blend mode of an effect | Shadows and noise have one each, also in styles |
| Variables on effects | X, Y, blur and spread of shadows, and the blur of layers and backgrounds, as Figma lists them. Links a file has on other numbers are kept; those that are percentages are not followed yet |
| Trying from menus | Blend mode, stroke position and style, ends, joins, brush, width profile, mask and effect show on the canvas while the pointer or the arrow keys are on them |
| Cropping while resizing | ⌘ while dragging a corner or side of a picture crops it instead of stretching it |
| Ends of lines | Each open end of a vector has its own look, in the Stroke section or for one chosen point. Arrowheads no longer sit where lines meet |
| Line under letters | Solid, dotted or wavy; thickness and distance in pixels or percent; its own color; gaps where letters cross it. The gaps match files made by Figma to a few hundredths of a pixel. What dots and waves look like in Figma was not compared |
| Where lines end | Wrap style Auto, Balance or Pretty, also in text styles, for the whole text. A paragraph with its own wrap style needs a sample file |
| Right to left | A button appears for texts with Arabic, Hebrew and the like, and two entries in the Text menu. It turns one paragraph or all |
| Keyboard shortcuts | A panel along the bottom with a tab for each kind. It stays open while working, and shortcuts used already light up (those with the mouse don't yet) |
| Keyboard layout | The 15 layouts of Figma, or Auto, which follows the Mac. Signs go by the table of Figma's help page, letters by letter, numbers by place. The tables there stand under the wrong headings, one place off; each was matched with the keyboard that has its signs. Pointing at a layout shows its keys |
| Several texts | Return or "Multi-edit text" in the head of the panel: all selected texts take the words typed, each in its own look. One undo |
| Links in text | The address shows at the pointer, a click opens it (a question first), a small card while typing. Links to a layer go there and zoom in on it |
| Missing fonts | One window for the whole file: every missing font with how many layers use it, a replacement for each, text styles changed too |
| Limits | Red lines where a minimum or maximum width or height holds a layer back. The frames around a text grow while typing |
| Shape handles | Corner radius on the shape itself, ⌥ for one corner; count, ratio and radius of stars and polygons; arcs with their values beside the pointer |
| Pages | Move to page in the right-click menu. ⌘ and ⇧ take several pages, to move, rename (⌘R) and delete. A page whose components are used elsewhere can be deleted; the copies stay |
| Duplicating a page | “Copy of …”. Main components on it become new components, and their copies on the new page belong to those, also in slots |
| Memory usage | View > Memory usage: a bar at the bottom of the left sidebar, a window with the pages by size, and a size beside every layer when switched on. 100% is the memory of this Mac |
| Tabs | Pin, drag into order, a card with a picture when resting on a tab, a list of open and recently closed ones with a search |
| Tab groups | Add to Tab Group in the menu of a tab, a name and one of seven colors, a click folds, drag tabs in and out or the whole group; Rename, Change color, Ungroup, Delete. Kept after a restart |
| Interface Scale | View ▸ Interface Scale, ⌥⇧⌘ with =, − and 0: the whole app from 50% to 200%, as far as the screen has room |
| Several windows | Drag a tab out of the window for a window of its own, or onto the tabs of another one; New Window and Move Tab to New Window in the Window menu; the list of tabs shows the files of all windows. Undo, saving and kept work belong to the file, wherever it is shown. All windows come back after a restart. Split view is not built yet |
| Two tabs side by side | Drag a tab to the left or right side of the design, or right-click a tab › Open in Split Tab for the same file twice: what changes in one half changes in the other. Drag the handle between them, right-click › Separate tabs. Each half has its own panels; the same file has one undo list. A narrow half starts with Minimize UI |
| Check designs | Select layers, then right-click › Check designs (also in Actions and in the status of a section). Four tabs name values written by hand that the file has a variable or a text style for, texts that are hard to read, and copies that lost their component. Point at a row or at its value, choose another value, Apply, ⌘Z. A layer in dark mode is compared with the dark values. What lies inside copies isn’t looked at |
| Frame, section, group | Click the word "Frame" at the head of the right panel: Frame, Section and Group, and for frames the sizes below. A frame with round corners, a fill and auto layout becomes a group: what is in it stays where it is, the group is as large as its contents, and the fill, the corners and auto layout are gone. Back to a frame, then to a section. A frame inside a frame: Section is gray and says why. Several at once. ⌘Z after each. Save, open again. |
| Variables across files | Layers pasted into another file follow the variables and library styles that file has too. Where it doesn’t have the variables, a message offers to copy them along, with their collections and modes; until then the layers keep the look they had |
| Drawing in frames | A shape that is larger than the frame it was started in goes beside it, not into it, and Space keeps it out of frames (as in Figma) |
| Frame sizes | A selected frame has a list of ready sizes at the word “Frame” at the top of the right panel. Still only four sizes: the full list has to be read off in Figma |
| Adjust ruler guides | In Actions: the guides of the page as a list in the right panel, to add, place and remove them from the keyboard |
| Contrast | Enhanced contrast in Preferences, on by itself with the Mac's Increase contrast |
| Beside a frame | A plus at the left and right of a top frame when the pointer is there: a copy with the gap of its row, frames in the way move on. ⌥ gives an empty frame |
| Pixel preview | ⌃P, the zoom menu and View: the canvas as an image of 1x or 2x shows it, with sharp pixels when zoomed in |
| Trying fonts | Resting on a font, weight or size in its list shows it on the canvas; leaving puts everything back |
| Spell check | Red lines while typing, up to 5 suggestions with a right-click, ⇥ takes the first. Language in Text > Spell check. The dictionary is the Mac's own |
| Emoji | `:hea` opens a list at the caret, `:heart:` goes in at once. Names from gemoji (MIT) |
| Editing points | Lasso (Q), Bend (hold ⌘), distances between points with ⌥, straight pencil lines with ⇧, another vector with a ⌘-click. Dragging the middle of a line no longer crashes |
| Several vectors at once | ↩ with several vectors selected opens all of them. ⇧-click adds or takes away a shape, ⌘-click goes to one. Points of different shapes are moved, resized, cut and deleted together, as one step |
| Paint and Eraser | While editing points: Paint (⇧B) gives a region of a shape its own fill by click or drag, with stripes that show what will happen; Eraser (⇧E) with a weight and a round or square brush. The color window for it also has shared styles, variables, pictures and patterns, and a region follows them |
| Small rules of layout | A layer can be 0 wide or high; mirrored layers follow their constraints; a text that fills a row with a smallest width is as wide as its words; older auto layout counts the outer strokes of rectangles where strokes are included; letters are as wide as the font file says, also in SF Pro |
| Gradient before drawing | Pencil and brush take a gradient and a blend mode before the line is drawn. The blend mode shows once the line lands |
| Text on a path | Shown as it is stored and exported unchanged; changes to its words, font, size or points are refused with a message. Shared text styles don’t reach it yet. Making and editing one needs a sample file |
| Styles from a library | Found by their key for texts, fills, strokes, shadows and blurs. Another size or font takes a text style off |
| Locks | Read and written as newer files do (`lockMode`), and as older ones |
| Instances, as files have them | What an instance has of its own (absolute position, mask, clip content, proportions, limits, line ends, annotations, a size tied to a variable) stands on it and in its changes; limits follow the variant; the contents of a layer that was switched off fit when it is shown. Clip content works on instances |
| Links to variables | Stand in both lists of a layer, and an instance that doesn’t follow what its component follows says so |
| Pen pressure | The pencil follows the pressure of a tablet’s pen, stored as width points. Not tried with a real pen yet |
| Several points | A box to resize, turn and move them, Space moves them on the way, and `Mixed+10` in X and Y. Cut (X): a click breaks a line, a drag cuts the shape in two. Shapes of about 4,000 points are still slow on the first drag |
| Simplify, Offset, Split vector | In the Vector menu and Actions, with a small bar and a preview on the canvas. Works for several layers at once. The entry in the toolbar's More menu is missing |
| Brush tool | Beside Pen and Pencil: draws like the pencil with the last brush, color and weight, chosen from pictures; ⌘-click takes the look of another line. Both tools show the real stroke while drawing. Letting go of a very long stroke with Spray or Bristle is slow. Not opened in Figma yet |
| Shape builder | Parts of shapes that lie over each other light up; a drag makes one layer of them, a click takes one out, ⌥-click takes it away. One step to undo each. Not in Multi-edit variants |
| Outline stroke and Flatten | Outline stroke turns a text into a vector for each letter, in a group with its name. Flatten keeps the fill of each layer |
| Variable width | Points along a line that make it wider or narrower, on both sides or with ⌥ on one; typed, stepped through and removed; Custom in the list of width profiles. Written as in a real file. Not seen in one yet: closed lines, several lines in one vector, a point where two segments meet |
| Pen and pencil | The stroke is chosen before drawing and remembered. ⌘-click with the pencil takes the look of another line. Own brushes from closed shapes (stretch and scatter); they can't be renamed or deleted in the list yet |
| Interactions | Actions are moved with a grip or ⌥↑ and ⌥↓, and folded. Several keys pressed together. Remove all interactions of a page. Change to reaches the component around a copy. An overlay takes over the modes of the frame that opens it |
| Playing | Flows with their descriptions beside the prototype. Options hide the bar (⌘\), the hints and the shortcuts |
| Styles | Made from the panel with nothing selected, layout guide styles, several at once, folders and dragging |
| Variables in and out | One mode as JSON, in and out, the way Figma writes it; files dropped on the variables window; the scope for the opacity of a color |
| Inspect | A status with a note, a list of assets to download, units and unit scale, variable details and suggested variables. Links for developers are kept in Fugma's own data, so Figma doesn't show them yet. How Figma writes a status and a link has to be compared with a sample file |
| Scale tool | A menu of factors, width and height, and the point that stays. It takes main components, sections and grid frames too; copies on the way grow once, copies elsewhere grow with their component |
| Slices | ⌃⇧S or Region tools: a region to export. A dashed line on the canvas that no file shows; only its edge takes a click. Ignore overlapping layers limits the file to the frame or group the slice is in |
| Turning point | ⌥R shows the point a layer turns about, to drag anywhere; corners, sides and the middle attract it. The rotation field, the keys and the menu turn about it too. Kept in the file as Figma keeps it, with undo. Several layers together, and layers in instances, have one only while they are selected or until the file is closed |
| Groups and constraints | A group and a combined shape have no constraint of their own: the layers in them follow the frame, and they are the box around that. A constraint set on a group goes to its layers |
| Snapping while resizing | To the proportions of the picture inside, to the height of the words, and to where the layers inside are centered. ⌃ switches it off |
| Pictures | A file dropped on a fill or on the picture in the picker takes its place and keeps the crop. Rasterize selection. Pictures opened as files |
| GIFs | Labeled in the fill row, the color window, the layer list and beside the size; no adjustments; they play in the prototype player. Not yet: placing one with its motion, and choosing the frame that shows (needs a sample file) |
| Color profiles | Files in sRGB and Display P3 are read, drawn, assigned, converted and exported: File color profile in the menu of the file name, Color profile in Preferences, a setting for each export. Not yet: design tokens in P3 files, pictures redone when placed, mesh gradients. Not checked with a P3 file from Figma |
| Export | Image resampling, Ignore overlapping layers, Include bounding box, sizes as `512w` and `512h` |
| Variables | Several at once with ⇧ and ⌘, groups, duplicate, copy and paste, Tab, scopes for several, `=` in number fields, text variables for visibility |
| Values behind variables in instances | Figma often writes only the link and leaves the number out. It is taken from the variable when an instance is changed, pasted or detached; icons sized by a variable have the right size, and what is in them grows with them in other modes |
| Preferred instances | A property for swapping, and a slot, can name components that are offered first: Edit property beside it, Preferred instances. Only components from a library can be named, because a file doesn’t hold the key of its own ones |
| Variant properties that follow a variable | A button at the end of the row chooses a text, number or yes/no variable; the variant whose value matches shows, in every mode, also in instances in instances. Changes in the instance come along. Picking a variant by hand lets go of the variable. Read and written as Figma does |
| Styles | Duplicate, groups |
| Dev Mode | Copy as code, annotations by category |
| Ready for dev | A row above the pages in Dev Mode with a counter; a view of all screens with a status, as cards with pictures, to filter and sort |
| Categories of annotations | A window for name, color, adding and deleting. A new one can only be written where the file has one already: how Figma writes the first one needs a sample file |
| Code | UIKit and Android XML beside CSS, SwiftUI and Compose |
| Focus view | One design with a status alone, with its layers and Inspect; other sizes and modes to try without changing it; from the list, the button beside the status, and the status menu |
| Compare changes | Two selected designs, or a copy and its main component: what was edited, added or removed, side by side or over each other, with old and new values and code |
| Component playground | From Inspect: a component's properties, variants, copies inside and variable modes to try in a window, without changing the design |
| Copying styles | ⌘C, ⌘X and ⌘V with styles chosen in the list, also into another file, with the variables that file has |
| Variables on layout guides | Shown, followed, exchanged and taken off, on frames and in guide styles. A new link needs a sample file |
| Timing and easing variables | Shown with icons of their own, read-only; kept when copied |
| Crop mode | Double-click on a picture, the Image section or the fill mode: a box with handles, the picture moved, resized and turned under it, a slider, shapes. No smart guides while cropping |
| Eyedropper | Our own, with a loupe, the color model and the style or variable below. Outside the window it is still the Mac's |
| CSS colors | Color fields take `color()`, `oklab()` and `oklch()`. The typed form isn't kept |
| Prototype, connections | Dragged to another frame or off it, chosen together, copied, cut and pasted, all that match selected. Sections can be where they lead |
| Prototype, state | Screens keep component states and scroll positions and share them with matching layers; State management with resets, Update and Update all for older interactions; Sticky; the color around the screens in the Prototype tab. Animate matching layers plays but can’t be set yet (needs a sample file). Videos don’t remember their place |
| Prototype, preview | A small window over the canvas (⇧Space) that follows the design while it is worked on, with Follow prototype, Responsive and the device; Present (⌘⌥↩) is the full player. Forward and back in the order of the canvas |
| Prototype, player | →, Space and N go on, ← goes back, with and without a flow; the arrows and Restart stand below the prototype. Hints on a click are one blue box, as in Figma; other kinds are in Actions. While hovering and While pressing also go back from another screen, an overlay and a scroll; Swap overlay keeps the place and the background; movements up to ten seconds |
| Prototype, still missing | Video actions and gamepad buttons (both need a sample file; a real gamepad to test with) |
| Prototype, devices | Responsive lays the screen out for the window. A page can have an iPhone 16, 16 Plus, 15 Pro or Presentation around it, drawn by us, with its own scaling. Not yet: other devices, Custom size, turning it, the switcher (needs a sample file) |
| Prototype, screen readers | Tab goes through what can be used, with a ring; Options › Accessibility settings adapts the content. Not yet: links and lists inside a text. VoiceOver itself not tried |
| Prototype, variables | Set variable, Set variable mode and Conditional with expressions play: everything on the screen follows at once, and Restart puts it back. The window shows these actions but can’t make or change them yet (needs a sample file) |
| Prototype, flows | The first connection starts one. Its name is typed, carried and played on the canvas |
| Player, scaling | Actual size, Fit width, Fit width and height, Fill screen, as in Figma. It starts at actual size now. Open: Responsive, options for devices |
| Triggers of videos | Shown and kept, but they can't be added and don't fire. Needs a sample file |
| Brushes | 25 of our own instead of 5, stretched and scattered, with a picture of each in the list |
| Pasting | A pasted layer keeps its distance from the left and from the top, each for itself, and is centered where that doesn't fit. A selected frame far out of view isn't used: the layer goes on the page in the middle of the view. The view follows a layer pasted just outside it |
| Pasting from Figma | Layers copied in Figma are pasted as layers, with components, variants, styles and variables. Lines, outlines and what instances show are worked out here, because Figma leaves them out. Components that were pasted before are used again as long as they are the same. Pictures aren’t on the clipboard, only their names: a message says how many are missing. |
| Copy as PNG, Copy as SVG | ⇧⌘C copies everything that is selected as one picture, twice the size, or as large as the largest export setting or Pixel preview says, and says so |
| Export window | ⇧⌘E and File › Export… list everything on the page that has export settings, with a tick, a picture, scale, format and size. Export selected… stays in the File menu |
| Small things, first round | A checker went through Figma's help and release notes for what is there but different. Fixed so far: ⇧− zooms out; ⇧⌘P is Pixel preview; ⌘1 goes home and ⌘2 to ⌘8 to the open files; ⇧⌘V and ⇧⌘R take a picture from the clipboard; ⌘] and ⌘[ change the level in lists; ⇧⌘J joins smoothly; a new file is #F5F5F5, or #1E1E1E in dark mode; new text is 12; a new shadow is 4 down, blur 4, 25%; a click on the empty part of a top-level frame takes it only with ⌘ or while another one is selected; the first frame on an empty page lands at 0, 0; pencil and brush lines ignore auto layout; the frame around the selected layer has a dotted line; Find knows page names, Assets and styles their descriptions; Unlock all objects; Select all with same variant; Wrap in new section and Check designs are in the right-click menu; a double click on a gradient stop spreads the stops; a middle click opens a link; -> and <- become arrows in names of frames and sections |
| Several instances at once | The panel shows the variants, words, switches and swaps they share, with Mixed where they differ. One change goes to all of them, also for instances of different components that share a property |
| Dev Mode, safe to look around in | No key, menu, paste, drop, drag or rename changes the design there. ← and → go to the frame before and after; ⇧T is a tool; interactions, the last edit, border and padding, a preview of the text and the size of the layer under the pointer are shown. Still open: real full screen, a category of one's own |
| Component panel | A press on the component's name opens the Instance menu: related or preferred ones first, search, groups, a list or pictures. A new property gets its name and value in a window; the rows are renamed with a double click, dragged, and removed; a purple tag shows which property a layer follows |
| Components, second round | A plus under a selected set and a button in its head add a variant; the description stands under the name, with Show more; nested instances are shown on the main component through a window; pointing at a property lights up its layers; Delete contents for slots; deleting the only variant property deletes the set |
| Auto layout, second round | One field for all padding after a press with ⌘; alignment buttons for layers in a grid; pink handles on instances; Text section with the words; Fixed, Hug and Fill show on the canvas what they would do; a min or max counts at once for a set size. To compare with Figma: "10, 20" in the horizontal padding field |
| Selection colors | Each fill once, with its percentage; gradients as one row; variables, styles, then the others. The color window changes the kind, color, opacity and blend mode of all layers that have it, live up to 300 layers |
| Strokes and corners | The stroke settings work for several layers, with Mixed; a menu for the sides; corners in a window of their own with a slider for smoothing and a mark for iOS. Not tried: layers of different kinds together |
| Layers list | Scrolls sideways for long names and layers deep in others |
| Assets and variables | Pages by name, with sections, frames and names with a slash as folders in them; ⌥-drag from Assets swaps an instance, ⌥⌘-drag one deep inside; the variables window at full size; a tag with the mode in the layers list. Not seen by anyone yet: the tooltips of the mode tag and of "Detach alias" |
| Placing pictures | ⇧⌘K puts picture and number at the pointer; a click makes a layer or fills a shape, Place all, Delete discards the rest. Not tried: the file window itself, SVG files in it |
| Fills, repeats, type settings | An image fill starts as checkers with "Upload from computer"; the source of a pattern is clicked on the canvas; Apply transforms to selection. Monospaced, proportional, lining and old-style figures and fractions switched on here were never saved before 26 December, 22:10: now they are |
| Tabs and modes | Each tab keeps its own Design, Prototype or Dev Mode; a new file begins in Design and leaves the tab before it as it was |
| Text in instances | Breaks its lines again when the instance or what is around it gets another width; text styles and pasted properties put the row around it in order; line height, letter spacing, font and weight that only a variable gives no longer stop an edit. A drag step with 100 long texts, 900 points of them in view, takes 8 ms (optimized, without drawing); 200 take 16. Instances inside instances follow the variant they show, also when a variable chooses it, and get its width. Texts that come into view in the middle of a drag have their new lines |
| Prototype, third round | On drag let go before half leaves nothing behind; set, state and overlay in one press hold the window for 12 ms at most on 2,921 layers; another goal on an instance is written as the goal alone, as in real files |
| SVG export | Angular and diamond gradients and background blur stay real (Figma, February 2025); "Outline text" and "Simplify stroke" in the export settings, both on at first; Fugma reads all of it back. Programs without web support, such as Illustrator, may leave these gradients and blurs out. Looked at in Chrome only. How Figma stores "Simplify stroke" is a reading of the name: a file with it switched off should be checked |
| Every item tried again | On 27 December each of the 154 small items from the lists was tried in the app: 136 right, 3 only for a hand or for Figma, 15 with faults. Fixed since: an instance added to a slot without auto layout lies in the slot; an instance shows the connections it has from its component; single corners take variables; Open link counts at once, also without an address; the name of a flow made with a right-click can be typed at once; "Don't ask again" before a website; Combine as variants in the panel and the right-click menu; any new layer lands right above the selected one; a double-click on the file name renames it; more of Figma's names in Actions; styles by description; a padlock in Select layer; Cut in an instance copies and hides. Open: "Image/video" (needs videos), the transform menu in the panel (belongs to Draw) |
| Copying out of instances | A layer in an instance can be copied and cut: it comes out as a layer of its own that looks the same, an instance in it stays an instance, and the instance it came from keeps every byte. Not possible yet for a scaled instance with a filled slot |
| Smart selection, typing | Smart selection stays after deleting a layer in a grid or a move that leaves uneven rows; the handles and the panel follow a gap or padding while it is dragged; Shift held keeps the proportions of several layers. Backspace before a list item takes the mark and keeps the indentation (saved as a plain line with its level: to be opened once in Figma); "3) " begins at 3; Control ] indents |
| Other exports | Words in a PDF can be selected and copied. To compare with Figma: a size that doesn't come out whole leaves a partly see-through last row; export settings of the page aren't in the ⇧⌘E window |
| Resizing and resetting | ⌃ lets go of a locked ratio for one resize, also on turned layers; the lock stays on with the new sides. "Reset all changes" works on several instances at once, and its button goes when nothing is left to reset. To try by hand: ⌥ let go a moment before the mouse button still makes the copy |
| Mask outlines | View > Mask outlines, green, only on the screen. Width and cut-off by frames are our choice, the help doesn't say |
| Copying letters | ⌘C, ⌘X and ⌘V inside a text keep look, links, shared styles and lists, also in another file; ⌥⌘V puts a copied look on the selected letters. Not tried: pasting into other apps |
| Prototype tab, second round | An overlay's settings leave the selection and the window; Manual is dragged on the canvas; a sign beside overlay frames; matches light up under the pointer; Add action and Scroll to have their lists; Restart goes to the start of the flow; a deleted layer takes its arrow along; a web address asks first |
| Several layers at once | A sum or a percentage typed into a field that says Mixed goes for each layer, letter and corner on its own. Several auto layout frames share the panel, with Mixed where they differ |
| Small things, third round | On drag follows the pointer in prototypes, and texts in Smart animate match by style and place; line height, letter spacing and the opacity of a fill follow the arrow keys and dragging; a drawn text box keeps its size; new texts are aligned like the last one; letter spacing between two letters at the caret; <= and >= become signs; undo works while the first text of a file is typed |
| Small things, second round | Rename and Duplicate for files, at the file name and on the start page; Swap instance in the panel and in the right-click menu; the menus on component properties; variables on gap, padding, limits and single corners; Delete hides a layer in an instance; variants are called by their values; a slot in an instance has a row with a plus and never offers a component in place of what is in it; a new text looks like the last one that was changed; a new layer comes right above the selected one; Collapse layers leaves the selection open; ⌘R works with the panels away; ⌃ lets go of a locked ratio; ⌘D puts a copy of an instance on top of it; every tool and more words in Actions; Theme under Preferences, Property labels in the zoom menu; icons in Select layer; a double tap on the mouse zooms to a layer and back |
| Copying to Figma | Layers copied with ⌘C can also be pasted in Figma, as layers with their components; a copied text is pasted as words in other apps. The form for Figma is made only when another app asks for it. Pictures don’t come along. To try with Figma itself |
| Sketch files | Version 43 and later open as new designs: File › New from Sketch file, Open, or drop. What can’t be carried over is counted in a message. Not yet: smart layout, prototype links, shared styles, color variables. To try by hand: the Dock icon, a drop on the start page, a file with a password |
| Moving and grouping | Layers held by a frame land on whole points, also in turned groups. Grouping, framing, auto layout, masks and combined shapes work on layers from several frames, one for each. A section takes in what it is moved over, and can be ungrouped. Locked layers aren't moved or scaled with the keys |
| Order of effects | Layer blur, noise and texture work one after the other as they stand in the list, over the border and the contents. Noise on a frame without a fill lies only on what is in it |
| Auto layout: grids | Automatic positioning, Auto rows, a size picker, columns and rows sized, moved, added and deleted on the canvas. A layer that fills can span more cells from its right and lower edge, not yet from the left or the top |
| Auto layout: wrap and fill | Wrapping for frames that run down too, Fill by dragging a layer to the full space, layout guides that stretch take their layers along |
| 3D transform | A layer with a 3D transform, perspective or children kept in one space says so under Effects, to read only. It is shown flat, and its settings are kept. Needs a sample file |
| Sizes in copies | Layers in a copy can be Hug, Fill, Fixed or a number. No canvas handles and no variables for these sizes yet |
| Layout version | New frames use the newer rules. The Object menu updates older ones and first says which frames would look different. Built without a sample file |
| Suggest auto layout | ⌃⇧A. Our own rules, without AI. What auto layout can't keep in place is refused and stays as it is |
| Slots | Limits with a warning, layers that fill, a line on empty slots. Point at a slot in an instance: a pink plus, a click on it lists the components (the preferred ones first), and the picked one goes into the slot. The pink lines also show while an instance or a component is selected. The limits and switches can't be changed yet |
| Multi-edit variants | Q, or the button at the top of the panel: what is selected in one variant is selected in all of them, and every change, new layer or typed word reaches all. Q or a double click outside the set ends it |
| Quick insert | ⇧I opens Actions on its Assets: search, arrow keys, pictures or a list; ⌥ swaps the selected copy. Swap instance lists related components |
| Variant sets | A component dragged into a set becomes a variant, one dragged out a component of its own |
| Shapes inside copies | Lines, vectors, stars, polygons and combined shapes in an instance take a stroke, its position, dashes, joins, ends, corners, width profile and brush of their own. The number of points and the arc belong to the component |
| Scaled copies | Everything in them can be changed: words, fonts, sizes, gaps, padding, effects, properties. Numbers are shown and typed as large as they are drawn; the file keeps them in the measure of the component, as real files from Figma do. Refused until there is a sample file: what is in a filled slot, and sizes where a copy was scaled inside another one |
| Assets | A click opens a window with a large preview, the description, and variants, properties and modes to try before Insert instance |
| From Figma's beginner course | Its lessons were followed step by step (`lessontest`). ⌘D on "Shape 1" gives "Shape 2"; ⇧A around layers in rows keeps the rows, with Wrap on; a frame isn't taken into a union; an Option-drag of a main component lands as an instance in the variant or component under the pointer; Flatten takes the turn into the points, so the box fits (a shape filled with a picture keeps its turn); one picture pasted on selected shapes replaces their fills; the section of one variant is called Current variant, and a press on a property's name there renames it; ⌘R works with Assets open; components in Assets stand on the color of their section, and the numbers of instances left the list; the plus on a slot opens the list with pictures, groups and a search. A slot keeps the height of what is in it when the variant changes, and has its row in the panel in sets as well; Glass turns a solid fill to 20%; the right-click menu moves until all of it is seen; ⇧A around a text, alone or among other layers, leaves the Big nudge of Settings as padding; a frame's new fill is white; the text's section is called Content; a new text has its row in the layers list from the first letter; the plus of an instance swap property offers its preferred instances while it is made (only components with a key of a library, as before; how Figma stores one of the same file isn't known, and its lesson uses one). Inter's styles are written "Semi Bold" and "Extra Bold", as Figma does. ⬜ Try by hand. Not known: whether Flatten should also turn a shadow, and which ready-made frame sizes Figma lists today |
| Names on the canvas | Only sections, frames, components and sets have one, as in Figma: its support says on the forum that instances are treated like regular layers. Groups and instances had one too. In the layers list the names of top-level frames and components are bold |
| A component from a frame that holds one | ⌥⌘K moves the main component beside the frame and leaves an instance in its place, as users describe it on Figma's forum. With a component set inside it is still refused: not known. Where exactly Figma puts it isn't known either |
| Every menu command on 22 kinds of layers | Run once by script: undo brought the content back each time, and what can't be done says so |

**Speed:** selecting a layer in the release build, on a small file, took 8 to 17 ms for most clicks and up to 28 ms for some. The goal is 16 ms. In two builds without optimization, selecting a frame went from 9–14 ms on `main` to 17–25 ms here. ⬜ Measure on a large design, and bring it down.

**Also fixed on this branch:**
- **Two things with one id.** What isn't a layer has an id too: properties of components, tracks of grids, guides, links, modes of variables. New ids were counted on from the layers alone, so in a file that was saved and opened again a new property could get the id of an old one: renaming or deleting one did it to both, and a text property could be refused. Unsaved work that comes back had the same fault. Every id in the file is counted now (`UsedIDs.swift`, `idstest`), beside the window after opening. `main` and 0.3 have the old line. Files that already hold two such properties are not repaired: delete both and make them again.
- Files that today's Figma saves have links to variables in one list instead of two. Changing such a link, or detaching an instance, left some of them out or made the lists disagree. Copies of the app from before 26 December, evening, have this fault.
- Detaching an instance lost the variables that were set on an instance inside it, in files that today's Figma saves.
- A file can hold two versions of one library color. Fugma took the last one for all, so about one in thirty instances in one design had another stroke than its record.
- Instances are written as in real files from Figma: the variables and modes in force stand on the instance and among its changes, and a value of its own lets go of the variable. Compared with the instances in the public sample files.
- Hiding or growing a layer in an auto layout that shrinks left its old picture behind.
- A gradient, a pattern, grain or glass in something 0 wide ran over everything around it.
- An instance pasted into another file couldn't be pasted again once the first paste was undone.
- GitHub builds with an older Swift than 6.3, and it refused five lines of the version of 27 December that 6.3 takes. They are written in simpler steps now. GitHub stopped before the app's own code, so only a passed build there shows that nothing else is left.
- Six tests (`sizestest`, `shapetest`, `extrastest`, `helperstest`, `newtest`, `makingtest`) ended as passed even when a check in them failed. They fail now.
- Lines kept their old picture on the canvas after a change of their dash cap, until something else changed.
- A text layer renamed by hand kept taking the name of its words.
- Dashed borders of boxes were one run of dashes around all sides, and dashed borders on single sides were drawn solid.

## Which version has what

| Version | State |
|---|---|
| 0.3 | Public on GitHub: scroll wheel hand mode, updates inside the app, one signature for all versions |
| 0.4 | Everything below. Public on GitHub since 28 December. The code needed simpler steps in long expressions to compile with Swift 6.1, which GitHub has too. By hand on 28 December: new design, frame, shape, text, moving, undo, redo, zoom menu, Save. Save, quit and reopen with the driver: the same layers |
| 0.4.1 | A link to a layer (`fugma://`, or in a text) shows all of it, as large as fits up to 100%. Tried with the driver on a real design: file closed, file open and zoomed out, a small layer deep inside. Out once GitHub has published the tag `v0.4.1` |

**Fixed with 0.4:** 0.2 and 0.3 write a wrong checksum into the small `meta.json` inside saved files. Fugma opens them and repairs them at the next save. Whether Figma refuses them was never tested.

## Done since 0.3

### Layout after Figma
| Part | State |
|---|---|
| Tools bar at the bottom of the canvas, in Figma's groups | ✅ |
| Design and Prototype tabs, zoom, Play and Save at the top right | ✅ |
| Position, Layout, Auto layout, Appearance, Fill, Stroke, Effects in Figma's order | ✅ for a rectangle, a frame, auto layout and a text |
| Constraints behind the button beside X and Y, dotted lines on the canvas | ✅ opens and shows; 🧪 clicking the sides, Shift |
| Lock aspect ratio beside W and H, Clip content, blend mode of a layer | 🧪 |
| Styles through a button in each section, no group of their own | 🧪 |
| Figma's words everywhere | 🧪 unsure ones are marked in `handover/WORDS.md` |
| Menu bar, right-click menus and shortcuts in Figma's order and words | ✅ right click on a shape, its submenu, a few shortcuts; 🧪 the rest. The exact order was not compared with Figma yet |
| Neutral grays, Figma's blue | ✅ dark and light in Fugma; ⬜ light beside Figma |
| Save, close, reopen with the new layout | ✅ |

### Working in a design
| Part | State |
|---|---|
| Drawing into an auto layout frame, at the place under the pointer | ✅ |
| Drawing into main components and slots | 🧪 |
| A dialog grows with what is in its slot, up to its largest height | 🧪 fits 460 of 509 real cases; one case open, see `handover/components.md` |
| Copies with their own words keep their width | 🧪 |
| Typing in nested copies, padding on a copy, slots: add, delete, reset | ✅ |
| Whole pixels when drawing, moving, resizing | ✅ |
| Brush and hand-drawn lines always centered | 🧪 |
| Glass, noise, texture, progressive blur | ✅ in Fugma; ⬜ beside Figma |

### Colors and variables
| Part | State |
|---|---|
| A linked color shows only the variable's name, detach first | ✅ |
| Contrast check in the picker with one press to a color that passes | ✅ |
| Variables window, compare sets, exchange a set (47,691 layers) with exact undo | ✅ |
| Message when a mode changes nothing or only a few layers | 🧪 |

### Everything else
| Part | State |
|---|---|
| Right-click a recent design to remove it, with undo | ✅ |
| Search goes close enough to see the layer | ✅ |
| Work comes back after a crash or forced quit | ✅ |
| Agents (Claude, Codex) join an open file on the same Mac | ✅ off by default |

## Known faults and gaps

- Changing a font on the fullest page takes several seconds; replacing words in the whole 255 MB design about 25.
- Undo inside a filled slot after another page was open is not tested.
- The app keeps no unpacked copy of a design when less than 4 GB of disk is free; opening it again is slower then.
- In a scaled copy, what is in a filled slot can't be changed, and neither can sizes where a copy was scaled inside another one.
- Missing beside Figma: saved measurements; prototype actions with variables or conditions, sticky layers; shape builder and variable width for the pen.
- A brush on a closed shape and the light line on glass were never compared with Figma.

## Speed and memory (M1, 8 GB)

| What | Number |
|---|---|
| First page of the 255 MB design fully drawn | 721 ms |
| 42 MB design, two big pages, at rest | 238 MB, it was 326 |
| After changing 47,691 layers and undoing | 230 MB, it was 299 |

- ⬜ Measure selecting a layer: the new right panel was never timed against 0.3. It must not be slower.
- ⬜ The 15 steps in `handover/memory-and-speed.md`, above all a long session with the biggest design.
- ⬜ The same files timed in Figma. Until then no "so many times faster".

## Files going back to Figma

- ✅ Earlier files made in Fugma opened in Figma.
- ⬜ Files saved by the current code opened in Figma, side by side: brush lines, glass, slots, variables.

## Later

- ⬜ Agents over SSH: Claude or Codex on a server, Fugma on the Mac.
- Not planned, because it needs Figma's own service or isn't part of a `.fig` file: live multiplayer, comments, team sharing, plugins.

## Not in git

- **Design files.** The two large private designs used for testing come from the owner. The tests in `tools/test.sh` don't need them.
- **The signing key.** GitHub has it for releases; nobody needs it on their own Mac.
