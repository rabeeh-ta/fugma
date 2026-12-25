import AppKit

/// Every shortcut on one sheet.
final class ShortcutSheet: NSView {
  static let groups: [(String, [(String, String)])] = [
    ("Look around", [("Move the view", "Space drag  Arrows"), ("Also move the view", "Hold scroll wheel"), ("Zoom", "Pinch  ⌘ scroll"), ("In, out, actual size", "+  −  ⇧0"), ("Zoom to a part", "Z drag"), ("Earlier view, later", "⌃⌘←  ⌃⌘→"), ("Outlines only", "⇧⌘O"), ("Pixel grid, snap to it", "⇧'  ⇧⌘'"), ("Whole page", "⇧1"), ("Selected layer", "⇧2"), ("Next, previous screen", "N  ⇧N"), ("Next, previous page", "Pg↓  Pg↑")]),
    ("Find and show", [("Find an action", "⌘K  ⌘/"), ("Find in the file", "⌘F"), ("Find and replace", "⌥⌘F"), ("Go to page or screen", "⌘P"), ("Pixel preview", "⌃P"), ("Show/Hide UI, minimize", "⌘\\  ⇧⌘\\"), ("Play the prototype", "⇧Space"), ("Show full screen", "⌥⌘↩"), ("Change variable mode", "M"), ("Design or inspect", "⇧D  ⌥⌘I"), ("Prototype", "⇧E"), ("Guides, rulers, annotations", "⇧G  ⇧R  ⌃N"), ("Next control, next area", "⌥⇥  F6"), ("This sheet", "⌃⇧?")]),
    ("Files", [("New design", "⌘N"), ("Open", "⌘O"), ("Save", "⌘S"), ("Next, previous tab", "⌃⇥  ⌃⇧⇥"), ("Tab 1 to 8, last tab", "⌘1 – ⌘8  ⌘9"), ("Close tab", "⌘W"), ("Reopen closed tab", "⇧⌘T"), ("Export selected", "⇧⌘E"), ("Minimize", "⌘M"), ("Settings", "⌘,")]),
    ("Select", [("Any layer", "⌘ click"), ("Add or remove", "⇧ click"), ("One level deeper", "Double-click"), ("Everything beside it", "⌘A"), ("Everything else", "⇧⌘A"), ("Matching layers", "⌥⌘A"), ("Several pages", "⌘ click  ⇧ click"), ("Into, out of", "↩  \\"), ("Next, previous layer", "⇥  ⇧⇥"), ("Distances", "Hold ⌥"), ("With the keyboard", "⌥Space"), ("Nothing", "Esc")]),
    ("Edit", [("Undo, redo", "⌘Z  ⇧⌘Z"), ("Cut, copy, paste", "⌘X  ⌘C  ⌘V"), ("Duplicate", "⌘D"), ("Paste over, to replace", "⇧⌘V  ⇧⌘R"), ("Copy while dragging", "⌥ drag"), ("Copy as PNG", "⇧⌘C"), ("Copy, paste properties", "⌥⌘C  ⌥⌘V"), ("Edit text, several texts", "↩"), ("Hide, lock", "⇧⌘H  ⇧⌘L"), ("Opacity", "1 – 9  0"), ("Swap fill and stroke", "⇧X"), ("Remove stroke, fill", "⇧/  ⌥/"), ("Copy link", "⌘L"), ("Create component", "⌥⌘K"), ("Go to main component", "⌃⌥⌘K"), ("Pick color", "I  ⌃C"), ("Detach instance", "⌥⌘B"), ("Delete", "⌫")]),
    ("Tools", [("Move, hand", "V  H"), ("Frame, section, slice", "F  A  ⇧S  ⌃⇧S"), ("Annotation", "⇧T"), ("Rectangle, ellipse", "R  O"), ("Line, arrow", "L  ⇧L"), ("Text", "T"), ("Bold, italic, underline", "⌘B  ⌘I  ⌘U"), ("Strikethrough, link", "⇧⌘X  ⇧⌘U"), ("Numbered, bulleted list", "⇧⌘7  ⇧⌘8"), ("Emoji by name", ":heart:"), ("Align text", "⌥⌘L  ⌥⌘T  ⌥⌘R  ⌥⌘J"), ("Pen, pencil", "P  ⇧P"), ("Edit object", "↩"), ("Points: lasso, bend", "Q  Hold ⌘"), ("Points: distances", "Hold ⌥"), ("Straight pencil line", "⇧ drag"), ("Scale", "K"), ("Place image", "⇧⌘K")]),
    ("Arrange", [("Move by 1, more", "Arrows  ⇧ arrows"), ("Resize by 1, more", "⌘ arrows  ⇧⌘ arrows"), ("Resize from the middle", "⌥ drag a corner"), ("Round one corner", "⌥ drag its handle"), ("Resize, layers stay", "⌘ drag a side"), ("Turn in steps", "⇧ drag outside a corner"), ("Move the turning point", "⌥R"), ("Bring forward, send backward", "⌘]  ⌘["), ("Bring to front, send to back", "]  ["), ("Group, ungroup", "⌘G  ⇧⌘G"), ("Frame selection", "⌥⌘G"), ("Auto layout", "⇧A"), ("Flip across, down", "⇧H  ⇧V"), ("Turn by 1°, more", "⌥⌘↑  ⌥⌘↓  ⇧"), ("Resize to fit", "⌥⇧⌘R"), ("Union", "⌥⇧U"), ("Flatten", "⌘E"), ("Outline stroke", "⌥⌘O"), ("Use as mask", "⌃⌘M")]),
    ("Align", [("Left, center, right", "⌥A  ⌥H  ⌥D"), ("Top, middle, bottom", "⌥W  ⌥V  ⌥S"), ("Distribute horizontal, vertical", "⌃⌥H  ⌃⌥V"), ("Tidy up", "⌃⌥T"), ("Collapse layers", "⌥L"), ("Rename layers", "⌘R")])]
  private static let cols = [[0, 1], [2, 3], [4, 5], [6, 7]], wide: CGFloat = 236
  private static func tall(_ c: [Int]) -> CGFloat { c.reduce(0) { $0 + 30 + CGFloat(groups[$1].1.count) * 24 + 14 } }
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  init() { super.init(frame: NSRect(x: 0, y: 0, width: Self.wide * CGFloat(Self.cols.count) + 20, height: (Self.cols.map(Self.tall).max() ?? 0) + 10)); setAccessibilityElement(true); setAccessibilityRole(.staticText); setAccessibilityLabel("Shortcuts"); setAccessibilityValue(Self.groups.flatMap { g in g.1.map { "\($0.0): \($0.1)" } }.joined(separator: ". ")) }
  required init?(coder: NSCoder) { nil }
  override func draw(_ r: NSRect) {
    for (k, c) in Self.cols.enumerated() {
      let x = 20 + CGFloat(k) * Self.wide; var y: CGFloat = 12
      for g in c {
        NSAttributedString(string: Self.groups[g].0, attributes: [.font: UI.font(11, .semibold), .foregroundColor: UI.ink]).draw(at: NSPoint(x: x, y: y)); y += 24
        for (t, s) in Self.groups[g].1 {
          NSAttributedString(string: t, attributes: [.font: UI.font(11), .foregroundColor: UI.dim]).draw(at: NSPoint(x: x, y: y + 3))
          var right = x + Self.wide - 24
          for part in s.components(separatedBy: "  ").reversed() {
            let a = NSAttributedString(string: part, attributes: [.font: UI.font(11, .medium), .foregroundColor: UI.ink]), w = ceil(a.size().width), q = NSRect(x: right - w - 8, y: y + 2, width: w + 8, height: 18)
            UI.raised.setFill(); NSBezierPath(roundedRect: q, xRadius: 4, yRadius: 4).fill(); a.draw(at: NSPoint(x: q.minX + 4, y: q.minY + 2)); right = q.minX - 4 }
          y += 24 }
        y += 20 }
    }
  }
  override func keyDown(with e: NSEvent) { if [44, 53].contains(e.keyCode) { Popup.current?.close() } }
}
