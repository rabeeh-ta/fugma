# To look up in Figma, in one go
1. Header with a text selected, tooltips of the four icons. Zoomed in there are: one solid and three dashed squares (probably "Select matching layers", not "Create component"), a link, a hexagon with a dot in it, three dots. Where is "Create component", and what are the first and the third?
2. Constraints: what does a click on the middle of the picture do? Ours sets Center on both axes. The button in the picture shows the held sides in blue even with nothing open: does it do that for every layer?
3. Where is "Ignore auto layout": in the header of Position (ours), beside X and Y, or elsewhere?
4. Flow: the help says Vertical, Horizontal, Grid, with Wrap. Is there a first button for "Freeform", and where is Wrap: in the row or at its end?
5. Stroke: which icons stand after Position and Weight, and in which order (individual strokes, advanced settings)? Is it "Round" or "Rounded" for the join?
6. Corner radius: icon and tooltip of the button at the end, and where corner smoothing is.
7. Type settings: does a window open beside the panel (tabs Basics, Details, Variable) or does the panel unfold? Ours unfolds.
8. Auto layout settings: exact words for strokes, canvas stacking and text baseline.
9. Order below Layout guide: Variable modes, Dev status, Annotations. Where are they in the panel?
10. "Clip content": in Layout, last?
11. Light theme: the grey of a field and the blue of a selected row.
12. Right click on a used style or variable, and hover: only detach, or more?


# Places: where Figma has a control, where Fugma has it

Seen in: P1 = a picture of Figma with nothing selected, P2 = one with a text selected (not in the repo), H = Figma's help pages, C = said by the designer who tests, or by the owner, ? = not seen, my choice, please look.
Done = written in the code. Written and compiled does not mean seen: almost all of it still needs a look beside Figma.

## 1 Tools
| Control | Figma | Fugma 0.3 | Now |
|---|---|---|---|
| Tools | bar at the bottom middle of the canvas, 48 high (P1) | row at the top | done |
| Move, Hand, Scale | first group with an arrow (P1) | three buttons | done |
| Frame, Section | second group (P1) | two buttons | done, no Slice: we have none |
| Rectangle, Line, Arrow, Ellipse, Polygon, Star, Image | third group (P1) | buttons and a menu | done |
| Pen, Pencil | fourth group (P1) | buttons | done |
| Text | alone (P1) | button | done |
| Annotation | after Text (P1) | note button in the panel | done |
| Actions | after that (P1) | command panel | done |
| Agents | - | - | left out as asked |
| Design / inspect switch | right end of the bar (P1) | tab Inspect | done, Shift+D |

## 2 Right side, top
| Play with arrow, main button | first row, right (P1) | top bar | done |
| Design, Prototype | row of tabs (P1) | Edit, Inspect, Prototype | done |
| Zoom and view options | right end of the tab row (P1) | top bar | done |

## 3 Right side with a layer
| Control | Figma | Fugma 0.3 | Now |
|---|---|---|---|
| Kind of layer | head, 13 pt bold (P2) | small label over a name field | done |
| Name | in the layer list only (P2) | field in the panel | field gone, rename in the list or Cmd+R |
| Create component, mask, booleans, edit object, more | icons in the head (P2) | menus, group Combine | done, order after "create component" ? |
| Go to main component, reset, detach | head of an instance (C) | groups Component and Changed here | done, Detach instance is under More |
| Component name and properties | right under the head (C) | group Properties | done |
| Follow a component property | at the setting itself (C) | group Follows a property | done: at the eye, and in the head for text and swap |
| Alignment | Position, first row (P2) | Position | done |
| Tidy up, distribute | end of the alignment row (H) | buttons under it | done |
| X, Y | Position (P2) | Position | done |
| Constraints | button after Y, unfolds below (P2, H) | group Resizing | done |
| Rotation, turn by 90, flips | Position, third row (P2) | Position and menu | done |
| Ignore auto layout | head of Position ? | field row | head of Position |
| Flow | Layout, first row ? | group Auto layout | done, order Freeform, Vertical, Horizontal, Grid, Wrap at the end ? |
| Resizing of text | Layout, before Dimensions (P2) | Text | done |
| W, H, lock aspect ratio | Layout, Dimensions (P2) | Position, group Resizing | done |
| Min and max | under W and H ? | group Limits | done |
| Alignment, gap, padding, settings | Layout ? | Auto layout | done |
| Clip content | last in Layout ? | nowhere (was missing in the panel) | done, new |
| Eye, blend mode | head of Appearance (P2) | eye beside the name, no blend mode for layers | done, blend mode is new |
| Opacity, corner radius | Appearance (P2) | Position, Corners | done |
| Single corners, smoothing | button after the radius ? | Corners | done |
| Font, weight, size, line height, letter spacing, alignment | Typography (P2) | Text | done |
| Lists, case, decoration, paragraph, truncation, OpenType, variable font | button at the end of Alignment (P2) | own groups | done |
| Justified | in the type settings ? | alignment row | in the type settings |
| Styles | button in the heads (P2) | group Styles | done: Typography, Fill, Stroke, Effects, Layout guide |
| Used style | one row: sample, name, detach on hover, minus (C) | row with three dots | done; rename, edit, update, delete on right click |
| Used variable | one row: swatch, name, detach on hover (C) | same with opacity on hover | done, opacity is in the picker |
| Stroke position, weight | Stroke, one row (P2 ?) | Size and Stroke | done |
| A weight for each side, dashes, joins, end points | icons in that row ? | always in view | done |
| Contrast | in the picker (C) | row under Fill | row gone |
| Selection colors | after Effects ? | same | done |
| Layout guide | after Selection colors (P2) | same | done |
| Variable modes | ? | after the paints | under Layout and shape settings |
| Annotations, Dev status, Variables | ? | several places | after Layout guide |
| Export | last (P1, P2) | last | done |

## 4 Nothing selected: page color, styles list, export - open
## 5 Left side: rail, file name, pages, layers - file head done, the rail, collapse all and the Styles tab open
## 6 Color picker - open
## 7 Menus - words done, order open
