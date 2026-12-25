import AppKit
import FigCodec

/// Test commands for shapes. Places are in page coordinates and go straight to the point editor, since a hidden window gets no mouse events.
extension Driver {
  func points(_ w: [String]) -> Bool {
    var v = w.dropFirst().compactMap(Double.init), f = flags(Array(w.dropFirst())); func at(_ i: Int) -> CGPoint { CGPoint(x: v[i], y: v[i + 1]) }
    // An undo step ends with the event it came from, and a hidden window gets none. This one does nothing else.
    defer { if let e = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) { NSApp.postEvent(e, atStart: false) } }
    switch w[0] {
    case "shapetool": editor.tool(shape: w.count > 1 ? w[1] : nil)
    case "editpoints": if let n = editor.canvas.selected { editor.editPoints(n) }
    case "pkey": let c = Self.codes[w[1]] ?? (0xFFFF, w[1]); if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: f, timestamp: 0, windowNumber: editor.window.windowNumber, context: nil, characters: c.1, charactersIgnoringModifiers: c.1, isARepeat: false, keyCode: c.0) { editor.canvas.keyDown(with: e) }
    case "press": guard let p = editor.points else { return false }; p.down(at(0), f, w.contains("twice") ? 2 : 1); p.up(at(0), f)
    case "pull", "pullpoint": guard let p = editor.points else { log += "no points open\n"; return true }     // pull x y x y [steps]: press, move and let go; pullpoint i dx dy [steps]
      if w[0] == "pullpoint" { let q = p.page(p.shape.net.points[Int(v[0])].at); v.replaceSubrange(0..<3, with: [q.x, q.y, q.x + v[1], q.y + v[2]]) }
      let a = at(0), b = at(2), n = v.count > 4 ? Int(v[4]) : 12; held = true; p.down(a, f); var i = 0
      Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { [self] t in i += 1; let k = CGFloat(i) / CGFloat(n); if !w.contains("hold") || i < n { p.dragged(CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k), f) }
        if i >= n { t.invalidate(); if !w.contains("hold") { let t0 = CACurrentMediaTime(); p.up(b, f); log += String(format: "   drag: %d steps, slowest %.2f ms, outline beside it %.1f ms, letting go %.1f ms\n", PointEditor.steps, PointEditor.slowest, PointEditor.aside, (CACurrentMediaTime() - t0) * 1000) }; held = false } }
    case "aim": editor.points?.hover(at(0), f)
    case "scribble": guard let p = editor.points else { return true }; let a = at(0); p.down(a, []); for i in 1...120 { let t = CGFloat(i) / 60 * .pi; p.dragged(CGPoint(x: a.x + CGFloat(i) * 2, y: a.y + sin(t) * 40), []) }; p.up(CGPoint(x: a.x + 240, y: a.y), [])
    case "drawshape": editor.draw(["star": "STAR", "polygon": "REGULAR_POLYGON"][w[1]] ?? w[1].uppercased(), CGRect(x: v[0], y: v[1], width: v[2], height: v[3]), editor.canvas.page!)
    case "bulk":     // bulk n [filled]: a closed wave with that many curved points, to measure with
      let n = Int(v[0]), fills = w.contains("filled"); var q = Shape(), w = Network(around: CGSize(width: 900, height: 900), count: n / 2, inner: 0.9); w.bend(Array(w.points.indices), true); q.net = w; let m = Settled(q), page = editor.canvas.page!
      editor.act { g in var n: Node!; let s = try g.scene.recorded { n = try g.scene.create(m, in: page, filled: fills) }; return (s, [n]) }
      let i = n / 4; log += String(format: "   point %d at %.1f %.1f\n", i, w.points[i].at.x - Float(m.origin.x), w.points[i].at.y - Float(m.origin.y))
    case "pickall": let l = editor.kids(editor.canvas.page).filter { w.count < 2 || w.dropFirst().contains($0.p.name ?? "") || $0.p.name == w.dropFirst().joined(separator: " ") }; editor.pick(l)
    case "shape" where w.count > 1: let t = CACurrentMediaTime(); switch w[1] { case "union": editor.combineUnion(); case "subtract": editor.combineSubtract(); case "intersect": editor.combineIntersect(); case "exclude": editor.combineExclude(); case "flatten": editor.flattenShapes(); case "outline": editor.outlineBorders(); case "mask": editor.useAsMask(); default: log += "?? shape\n" }; log += String(format: "   took %.1f ms\n", (CACurrentMediaTime() - t) * 1000)
    case "arc": if let n = editor.canvas.selected { editor.apply(n, .shape(.arc(v.map { CGFloat($0) }))) }
    case "knobdrag":     // knobdrag i x y: takes hold of a handle on the canvas and lets go of it there
      if let k = editor.work.knobs, k.dots().indices.contains(Int(v[0])) { let a = k.dots()[Int(v[0])].at, b = at(1); for i in 1...12 { let t = CGFloat(i) / 12; k.drag(Int(v[0]), CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t), f, i == 12) } }
    case "panelend": if let s = editor.extra.enclosingScrollView, let d = s.documentView { d.layoutSubtreeIfNeeded(); d.scroll(NSPoint(x: 0, y: d.isFlipped ? d.bounds.maxY : 0)) }
    case "stretch": if let f = editor.canvas.selectionFrame { editor.fitPicked(from: f, to: CGRect(x: f.minX, y: f.minY, width: v[0], height: v[1])) }
    case "pview": editor.canvas.setZoom(CGFloat(v[2]), at: .zero); editor.canvas.origin = at(0); editor.canvas.arrange()
    case "back": editor.undoEdit()
    case "again": editor.redoEdit()
    case "points": let s = editor.points?.shape ?? { guard let n = editor.canvas.selected, let g = editor.engine else { return nil }; return g.sync { try? g.scene.points(of: n) } }()
      log += "   points: " + (s.map { "\($0.net.points.count) points, \($0.net.pieces.count) lines (\($0.net.pieces.filter { !$0.isStraight }.count) curved), \($0.net.areas.count) areas; first \($0.net.points.prefix(6).map { String(format: "%.1f,%.1f", $0.at.x, $0.at.y) }.joined(separator: " "))" } ?? "none") + ", open \(editor.points != nil), chosen \(editor.points?.chosen.count ?? 0), undo \(editor.undo.canUndo)\n"
    default: return false }
    return true }
}
