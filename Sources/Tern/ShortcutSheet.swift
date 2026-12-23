import AppKit

/// Every shortcut on one sheet.
final class ShortcutSheet: NSView {
  static let groups: [(String, [(String, String)])] = [
    ("Look around", [("Move the view", "Space drag"), ("Zoom", "⌘ scroll"), ("Zoom in, out", "⌘+  ⌘−"), ("Actual size", "⌘0"), ("Whole page", "⇧1"), ("Selected layer", "⇧2"), ("Next, previous screen", "N  ⇧N"), ("Next, previous page", "Pg↓  Pg↑")]),
    ("Find and show", [("Search the whole file", "⌘F"), ("Go to page or screen", "⌘P"), ("Hide or show panels", "⌘\\"), ("Show full screen", "⌥⌘↩"), ("Inspect or edit", "⌥⌘I"), ("Next control in the window", "⌥⇥"), ("This sheet", "?")]),
    ("Files", [("Open", "⌘O"), ("Next, previous tab", "⌃⇥  ⌃⇧⇥"), ("Tab 1 to 9", "⌘1 – ⌘9"), ("Close tab", "⌘W"), ("Reopen closed tab", "⇧⌘T"), ("Export .fig", "⇧⌘E")]),
    ("Select", [("Layer inside a frame", "Double-click"), ("Any layer", "⌘ click"), ("Into, out of", "↩  ⇧↩"), ("Next, previous layer", "⇥  ⇧⇥"), ("Distances", "Hold ⌥"), ("Nothing", "Esc")]),
    ("Edit", [("Undo, redo", "⌘Z  ⇧⌘Z"), ("Duplicate", "⌘D"), ("Copy while dragging", "⌥ drag"), ("Move by 1, by 10", "Arrows  ⇧"), ("Forward, back", "⌘]  ⌘["), ("To front, to back", "⌥⌘]  ⌥⌘["), ("Copy as PNG", "⇧⌘C"), ("Delete", "⌫")]),
    ("Tools", [("Move", "V"), ("Hand", "H"), ("Frame", "F"), ("Rectangle", "R"), ("Ellipse", "O"), ("Line, arrow", "L  ⇧L"), ("Text", "T")])]
  private static let cols = [[0, 1], [2, 3], [4, 5]], wide: CGFloat = 250
  private static func tall(_ c: [Int]) -> CGFloat { c.reduce(0) { $0 + 30 + CGFloat(groups[$1].1.count) * 24 + 14 } }
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  init() { super.init(frame: NSRect(x: 0, y: 0, width: Self.wide * 3 + 20, height: (Self.cols.map(Self.tall).max() ?? 0) + 10)); setAccessibilityElement(true); setAccessibilityRole(.staticText); setAccessibilityLabel("Shortcuts"); setAccessibilityValue(Self.groups.flatMap { g in g.1.map { "\($0.0): \($0.1)" } }.joined(separator: ". ")) }
  required init?(coder: NSCoder) { nil }
  override func draw(_ r: NSRect) {
    for (k, c) in Self.cols.enumerated() {
      let x = 20 + CGFloat(k) * Self.wide; var y: CGFloat = 12
      for g in c {
        NSAttributedString(string: Self.groups[g].0, attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: UI.ink]).draw(at: NSPoint(x: x, y: y)); y += 24
        for (t, s) in Self.groups[g].1 {
          NSAttributedString(string: t, attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: UI.dim]).draw(at: NSPoint(x: x, y: y + 3))
          var right = x + Self.wide - 24
          for part in s.components(separatedBy: "  ").reversed() {
            let a = NSAttributedString(string: part, attributes: [.font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: UI.ink]), w = ceil(a.size().width), q = NSRect(x: right - w - 10, y: y + 2, width: w + 10, height: 18)
            UI.raised.setFill(); NSBezierPath(roundedRect: q, xRadius: 4, yRadius: 4).fill(); a.draw(at: NSPoint(x: q.minX + 5, y: q.minY + 2)); right = q.minX - 5 }
          y += 24 }
        y += 20 }
    }
  }
  override func keyDown(with e: NSEvent) { if [44, 53].contains(e.keyCode) { Popup.current?.close() } }
}
