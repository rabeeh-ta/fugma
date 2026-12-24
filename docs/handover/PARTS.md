# Figma and Fugma, part by part

A list to work from. Nothing on it has been built yet: the branch `r3-parts` holds only this file on top of `r3-layout`.

**The rule.** If Figma has it, Fugma has it in the same place, with the same name, look and behavior, even where ours seems better. What only Fugma has leaves the normal view and stays in Actions (Cmd+K) and the menu bar. No feature is deleted. Name, logo and self-drawn icons stay ours.

**How it was made.** Figma's side comes from its public help pages and from screenshots of Figma; our side from reading the code. Nothing was tried by hand in either program for this list.

- "?" = neither the help pages nor the screenshots say it. The words beside it are a guess: look in Figma before building.
- (web) = only other websites say it.
- Work: **S** = words, order or one control. **M** = a new window or a new way of handling something that the file code already knows. **L** = new drawing, layout or file code as well, with tests.
- "Same" = nothing to do.

## Order

1. Text settings window: used all day, and it needs the shared window below.
2. Effects, strokes, images.
3. Export, inspect, annotations, guides.
4. Prototype and Play.
5. Vector editing.

One commit per part. In each part first words, order and windows, then what is missing.

**First step, shared by parts 1 to 4 (M).** Figma opens settings in a small window beside the right panel; ours unfold inside the panel. The color picker already has such a window (`PaintWindow.swift`): it stays open while the panel is made anew, can be moved, and closes with Esc or when something else is selected. A general one is needed, `Popup.swift` is not enough because it closes on any click outside. It has to
- take new content each time the panel is filled again, and keep place, scroll and keyboard focus;
- stay open while points on the canvas are dragged (a progressive blur, a crop);
- let menus and the color picker open from inside it;
- close when its layer, the design or the page is left.

## 1 Text
Code: `TextPanel`, `TextTools`, `TextRoom`, `TextEditing`; in FigCodec `TextModel`, `TextWrite`, `TextLayout`, `Letterings`.

| What | Figma | Fugma now | Work |
|---|---|---|---|
| Typography section | styles; font; weight and size; line height and letter spacing; alignment; button for type settings | the same rows | same |
| Type settings | window with a sample on top and tabs Basics, Details, Variable (only for variable fonts) | unfolds as "Type settings" and "Paragraph" | M |
| Alignment | left, center, right, justify | three, and a switch "Justify text" | S |
| Decoration | strikethrough, underline | the same | S |
| Underline details | style (solid, dotted, wavy), thickness, offset, skip ink, color | missing | L |
| Case | uppercase, lowercase, capitalize, small caps | no small caps to choose, though files with them are read | S |
| Vertical trim, list style, paragraph spacing, truncate text, max lines | in Basics, in this order | there, in another order | S |
| List spacing | in type settings, starts at 0 | shown when there is a list | same |
| Wrap style | Auto, Balance, Pretty | missing | L |
| Paragraph indent | Details, under "Indentation" | beside paragraph spacing | S |
| Hanging quotes, hanging lists | Details | missing | L |
| Case-sensitive forms, capital spacing, figures, superscript and subscript, fractions, slashed zero | own rows in Details | one menu "OpenType features" | S |
| Other font features | Details, by name | the same menu | S |
| Axes of a variable font | tab Variable, bar and number each | "Variable font" in the panel | S |
| Link | small window at the selected letters ?, Cmd+Shift+U ? | field in the settings | S to M |
| Level of a list item | Tab, Shift+Tab ? | the same keys and two buttons | S, buttons are ours only |
| Editing on the canvas | click: auto width; drag: fixed width | the same | same |

? What size does a new text have in a new file (ours: 16)? Where does "none" stand in the rows for decoration, case and list? What does the sample on top show?

## 2 Effects, strokes, images
Code: `Paintwork`, `EffectKnobs`, `CornerPanel`, `SizePanel`, `ShapePanel`, `RoughPanel`, `ImagePanel`, `PaintWindow`; in FigCodec `Paintwork`, `EffectSettings`, `Rough`, `LineSide`, `Lines`.

| What | Figma | Fugma now | Work |
|---|---|---|---|
| Effect row | icon opens the settings, the name is a menu of types, eye, minus (icon known, rest ?) | the row unfolds | M |
| New effect | plus adds a drop shadow | plus asks for the type | S |
| Values of a new shadow | ? 0, 4, blur 4, spread 0, black 25% | 0, 4, blur 12, spread 0, black 20% | S |
| Order of the types in the menu | ? | drop shadow, inner shadow, layer blur, background blur, texture, noise, glass | S |
| Shadow | X, Y, Blur, Spread, color; drop shadow also "Show behind transparent areas" | fields with single letters; no such switch, though the setting is read and drawn | S |
| Blurs | Uniform or Progressive | switch "Gradual"; the direction menu is ours only | S |
| Noise | Mono, Duo, Multi; noise size (X and Y), density, color or opacity | One, Two, Many; one size | S |
| Texture | size (X and Y), radius, "Clip to shape" | "Stay inside the shape"; one size | S |
| Glass | light angle, light intensity, refraction, depth, dispersion, frost, splay | all but splay | S, splay L |
| How many on a layer | 8 drop shadows, 8 inner shadows, 2 noises, 1 of each other type | no limit | S |
| Order of effects | drag the rows | not possible | M |
| Stroke section | position, weight, individual strokes, advanced settings | the same, advanced settings unfold | S |
| Advanced stroke settings | window: basic, dynamic, brush | menu "Look of the line" and every row under it | M |
| Basic | dashed (dash, gap, dash cap) or custom (a list of lengths, dash cap); join Miter, Bevel, Round; miter angle | dash, gap or list, join; no dash cap, no miter angle | M |
| Dynamic | Frequency, Wiggle, Smoothen | letters F, W, S | S |
| Brush | brush, direction; for scattered ones gap, wiggle, size jitter, angular jitter, rotation ? | the same with single letters | S |
| End points | in the Stroke section: None, Round, Square, Line arrow, Triangle arrow, Reversed triangle, Circle arrow, Diamond arrow | no reversed triangle; other words; under the advanced settings | S, reversed triangle M |
| Width profile | a menu of its own in the Stroke section | a choice under "Look of the line", with names of ours | S |
| Visible part of a line | ? not seen in the panel | From and To | ours only, if Figma has none |
| Image fill | in the color picker: Fill, Fit, Crop, Tile, rotate; Exposure, Contrast, Saturation, Temperature, Tint, Highlights, Shadows | the same | same |
| Start of cropping | double click on the image, "Crop image" in the panel, or the fill mode | the fill mode; double click on an image that is already cropped | S |
| End of cropping | Enter or a click beside it | Close the picker | S |
| Cropping | handles cut an edge or corner, Option does both sides, Control changes the proportions; the faded part moves, outside a corner turns, the edge resizes | corners make the picture larger or smaller, the dot in the middle moves it | M |

Dynamic and brush strokes are always centered, and a width profile does not go with a dashed, dynamic or branching line. The drawing already follows this.

? Titles of the windows, order of the icons in the Stroke section, "Round" or "Rounded" for the join, names of the width profiles.

## 3 Export, inspect, annotations, guides
Code: `ShareOut`, `Handover`, `HandoffPanel`, `Extras`, `ExtrasPanel`, `ExtrasView`; in FigCodec `Export`, `ExportSave`, `Specs`, `SpecsCode`, `Extras`, `Handoff`.

| What | Figma | Fugma now | Work |
|---|---|---|---|
| Export section | empty until plus is pressed; settings belong to the layer | always shows a row, and a switch "Keep with the layer" | S |
| Row | scale, suffix, format ?, more settings, minus | scale, format, suffix, minus | S |
| First setting | ? 1x PNG | 2x PNG | S |
| Scale | a list, or typed with x, w or h | a list up to 4x; w and h are read but can't be typed | S |
| SVG and PDF | always 1x | any size | S |
| More settings | ignore overlapping layers, include bounding box, include "id" attribute, outline text, simplify stroke, color profile, image quality, image resampling | none shown; the export code knows the first two and quality | S for these three, the others L |
| Preview | unfolds under the button, for one layer | missing | M |
| Page without a selection | can be exported | not possible | S |
| Export window | Cmd+Shift+E: every layer of the page that has settings, with tick, picture, scale and format | Cmd+Shift+S exports the selection; Cmd+Shift+E saves the .fig file | M |
| Inspect | Shift+D | the same | same |
| Order in it | layer; compare; links; component; playground; code; variables and styles; assets; export | size, spacing, layout, text, fill and so on; code at the end | M |
| Code | box model or type sample first; menu of languages | spacing picture apart from the code; buttons | M |
| Languages | CSS; SwiftUI, UIKit; Compose, XML; unit to choose | CSS, SwiftUI, Compose | S for the words, more languages L |
| Assets | icons and images of the layer to export | missing | M |
| Playground for component properties | in Inspect | missing | M |
| Distances | point at another layer in Inspect; hold Option in Design | the same | same |
| Annotation | Shift+T; words and "+ Property" | tool in the bar; "Add a Value" | S |
| Categories | Development, Interaction, Accessibility, Content; "Edit categories…" with name and color | the four; not editable | M |
| Filter by category | right click on an annotation, "Filter by" | missing | S |
| Measurement | Shift+M, drag from layer to layer, move it off, double click for words, saved in the file | missing | L |
| Layout guide | plus adds a uniform grid of 10, red at 10% | the same, settings unfold | S with the window |
| Kinds | uniform grid, columns, rows | Squares, Columns, Rows | S |
| Fields | count, color, type, width or height, offset or margin, gutter | the same, "Gap" for gutter | S |
| Guide styles | make and use | use and detach | S |
| Show guides | Shift+G | Control+G | S |
| Rulers | View menu, "Rulers"; Shift+R ? | menu "Rulers and Guides", Shift+R | S |
| Ruler guides | drag from a ruler, Option copies, Delete or dragging back removes, right click "Remove guide" | dragging and Delete are there, the others not checked | S |

? The words on the export button, whether a second setting gets the suffix "@2x" by itself, the shortcut for the tool that marks something as ready.

## 4 Prototype and Play
Code: `LinkMode`, `LinkArrows`, `Player`, `Moving`, `Present`; in FigCodec `Links`, `LinkEdit`, `Motion`, `Pace`, `Stage`.

| What | Figma | Fugma now | Work |
|---|---|---|---|
| Prototype tab | Shift+E | the same | same |
| Nothing selected | device, background, preview; list "Flows" with select, copy link and preview on hover | "Starting points" and advice | S, device and background M |
| Sections for a frame | Flow starting point, Interactions, Scroll behavior (order ?) | Links, When, Then, How, Starting point, Scrolling, When opened over a screen | S |
| Interactions | one row each; a click opens a window | everything unfolds in the panel | M |
| Window | trigger; action, destination; state; animation with direction, "Animate matching layers", easing, duration, moving sample; add action | the same things apart, a drawn curve | M |
| Several triggers | one of each kind, any number of keys and drags; On click not with While hovering | no such limits | S |
| Triggers | On click, On drag, While hovering, While pressing, Key/Gamepad, Mouse enter, Mouse leave, Mouse down, Mouse up, After delay | Click, Hover, Press and so on | S |
| Triggers of a video | when it hits a time, when it ends | missing; videos don't play | L |
| Actions | Navigate to, Back, Scroll to, Open link, Open overlay, Swap overlay, Close overlay, Change to | Go to, Go back, Open over and so on | S |
| Set variable, Set variable mode, Conditional | there | kept in the file, not played, not editable | L |
| Animations | Instant, Dissolve, Smart animate, Move in, Move out, Push, Slide in, Slide out | Fade for Dissolve, Smart | S |
| Easing | Linear, Ease in, Ease out, Ease in and out, Ease in back, Ease out back, Ease in and out back, Custom bezier; Gentle, Quick, Bouncy, Slow, Custom spring | all there, with words of ours | S |
| Handle | a plus on the edge of the layer under the pointer | beside the selected layer only | M |
| Several layers | one drag links all of them | one layer | S |
| Connection on the canvas | click opens the window; drag to another frame; Shift-click several; copy and paste | click selects, Delete removes | M |
| Starting point on the canvas | blue sign with the name: click plays, drag moves it, dragging off removes it, double click renames | only in the panel | M |
| First connection | makes "Flow 1" by itself | it does not | S |
| Description and link of a flow | there | missing | M |
| Overlay | in the interaction window: seven places or manual, "Close when clicking outside", "Add background behind overlay" | in the panel of the frame that opens | M |
| Scroll behavior | Overflow: No scrolling, Horizontal, Vertical, Both directions. Position: Scroll with parent, Fixed, Sticky | the first in words of ours, a switch for Fixed | S, sticky L |
| Play | Cmd+Option+Return; Shift+Space for a small preview window | plays over the window | S, small window M |
| Around the prototype | on top: flows, options, full screen; below: back, next, restart | one bar with back, restart, start, links, size, close | M |
| Keys | right, Space or N next; left back; R restart; Z size; F full screen | left back; Space and arrows down scroll; R; F size; L shows links | S |
| Sizes | Actual size (100%), Responsive, Fit width, Fit width and height, Fill screen | fit or actual size | M |
| Click beside a hotspot | hotspots light up, can be turned off | they light up | S |

? Title of the interaction window, values of the first connection, what dropping beside a frame does. Help pages name Linear as the first easing; earlier files suggest Ease out.
? "Present" (one screen after another, without links) is ours only: move it to Actions and the menu bar.

## 5 Vector editing
Code: `PointEditing`, `ShapePanel`, `ToolDock`, `Hands`; in FigCodec `Network`, `Points`, `Outline`, `Shapes`.

| What | Figma | Fugma now | Work |
|---|---|---|---|
| Edit object | Return or double click | double click and Return | same |
| Second bar at the bottom | Move, Pen, variable width, shape builder, Cut, Bend, Eraser, Lasso, Paint, end | none; Done stands in the panel | M |
| Move V, Pen P | | the same | same |
| Bend | tool, or hold Cmd (web) | Cmd on a point | S |
| Lasso Q | draws around points | missing | M |
| Cut X | click a point or line, or drag across | "Open" in the panel for one point | M |
| Paint Shift+B | fills closed regions of a network one by one | missing | L |
| Shape builder, eraser Shift+E, variable width tool | there | missing | L each |
| Mirroring | No mirroring, Mirror angle, Mirror angle and length | Corner, Free, Angle, Equal | S |
| Panel | position, mirroring, corner radius | the same and Join, Open, Done | S, the three buttons are ours only |
| Delete and heal | Shift+Delete (web) | "Delete and Close Gap", the same key | S |
| Join, smooth join | Cmd+J, Cmd+Shift+J (web) | only Cmd+J | S |
| Several layers at once | can be edited together | one at a time | L |
| Space while dragging points | moves them | not checked | S |
| Pencil | Shift+P; 3 wide, black, round; stays on until Esc; Shift makes a straight line | starts 1 wide | S |
| Union, Subtract, Intersect, Exclude | Option+Shift+U, S, I, E | the same | same |
| Flatten, Outline stroke | ? Cmd+E, Cmd+Shift+O; other keys are named too | Cmd+E, Cmd+Shift+O | S |

? What a click beside the shape does, and whether the second bar replaces the tools or stands above them.

## Open drawing questions

1. **A brush on a closed shape.** How does Figma join the end of the brush to its start: does it overlap, meet or leave a gap, and at which point of the shape? Ours was matched to files for open lines. Needed: a rectangle and an ellipse with a stretched brush, drawn in Figma and saved, and a picture of both.
2. **The light line on glass.** How bright and wide the line at the edge is, and how it changes with light angle and intensity, is matched by eye. Needed: a picture from Figma of one glass layer over a pattern, at 100%, with nothing selected, for two angles.
3. **Splay of glass.** Not known which field of the file holds it. Needed: one file with the same layer at two values of splay.

## Before calling a part done
- Layers that were not touched are written back byte for byte, unknown fields stay, every change can be undone.
- Opening, moving over the page and selecting are not slower than before. Compare builds in turn, several rounds, on a quiet machine.
- Tried by hand with the mouse, saved, and opened again.
- Then change the line in this file.
