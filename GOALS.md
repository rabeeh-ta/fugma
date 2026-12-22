# Tern goals

Tern is a native macOS editor that opens, edits and exports .fig files. It has its own name, icons, layout and visual design. It does not reproduce Figma's screens, icons or artwork. No AI features, comments, sharing or prototyping.

Work in rounds: build, measure, look at a capture, fix the weakest point.

## 1. UI and UX
- Every control has hover, pressed, focused and disabled states, a tooltip and an accessibility label.
- One spacing grid, one icon weight, no clipped text. Light and dark themes.
- Captures are checked by eye after every UI change.

## 2. Speed (M1, 8 GB, release build)
| Measure | Target | Last measured |
|---|---|---|
| 42 MB file, fully drawn, first open | under 0.7 s | 1.2 s |
| 255 MB file, fully drawn, first open | under 1.5 s | 4.9 s |
| Reopen, last view visible | under 0.05 s | 0.01 s |
| Pan and zoom | 60 fps, no stall over 16 ms on the main thread | not measured |
| Memory, 255 MB file | under 500 MB | 593 MB |

## 3. Feels like home
Familiar shortcuts and behaviour: V H F R O L P T, Space to pan, command scroll to zoom, shift 1 and shift 2, command G, command D, command [ and ], option drag to copy, shift to constrain, double-click to go deeper, Enter and shift Enter for child and parent, multi-select, marquee, snapping with guides, inline text editing, copy and paste.

## Always true
- The original file is never overwritten.
- Layers that were not edited are exported byte for byte.
- Every editing tool has an export and reopen test in figtool.
- Not yet verified: importing an exported file into Figma.
