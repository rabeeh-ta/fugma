import AppKit
import FigCodec

/// Test commands for the tools of the point editor. Places are on the page.
extension Driver {
  func vector(_ w: [String]) -> Bool {
    let v = w.dropFirst().compactMap(Double.init), f = flags(Array(w.dropFirst())); func at(_ i: Int) -> CGPoint { CGPoint(x: v[i], y: v[i + 1]) }
    // Each command ends its own undo step, as an event of a person would.
    defer { if let e = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) { NSApp.postEvent(e, atStart: false) } }
    switch w[0] {
    case "pmods": editor.points?.held(f)
    case "pdown": editor.points?.down(at(0), f, w.contains("twice") ? 2 : 1)
    case "pmove": editor.points?.dragged(at(0), f)
    case "pup": let t = CACurrentMediaTime(); editor.points?.up(at(0), f); if w.contains("time") { log += String(format: "   letting go %.1f ms\n", (CACurrentMediaTime() - t) * 1000) }
    case "pspace":     // pspace down | up: the space bar, held or let go
      if let e = NSEvent.keyEvent(with: w.last == "up" ? .keyUp : .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: editor.window.windowNumber, context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49) { send(e) }
    case "pbox":
      guard let p = editor.points else { return true }; let q = at(0); log += "   box \(p.squares.path.map { $0.isEmpty ? "none" : "\(p.boxLine.path!.boundingBoxOfPath.integral)" } ?? "none"), here \(p.boxSpot(at: q).map { "\($0)" } ?? "nothing"), pointer \(p.over)\n"
    case "plasso":     // plasso x y x y x y [shift]: all the way round, in small steps
      guard let p = editor.points, v.count > 3 else { return true }; p.down(at(0), f); var last = at(0)
      for i in stride(from: 2, to: v.count - 1, by: 2) { let to = at(i); for k in 1...10 { let t = CGFloat(k) / 10; p.dragged(CGPoint(x: last.x + (to.x - last.x) * t, y: last.y + (to.y - last.y) * t), f) }; last = to }
      if !w.contains("hold") { p.up(last, f) }
    case "pbar":     // presses a button of the bar over the tools
      func find(_ v: NSView) -> Button? { if let b = v as? Button, b.toolTip?.hasPrefix(w[1]) == true { return b }; for k in v.subviews { if let b = find(k) { return b } }; return nil }
      if let b = find(editor.vectorBar), !editor.vectorBar.isHidden, b.isEnabled { _ = b.accessibilityPerformPress() } else { log += "   no such button\n" }
    case "tbar":     // tbar | tbar amount 20 | tbar slide 0.5 (the slider, with the mouse) | tbar press Round corners: the bar for simplifying and offsetting
      guard let b = editor.tuning else { log += "   no bar\n"; return true }; let rest = w.dropFirst(2).joined(separator: " "); func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }; let l = all(b)
      switch w.count > 1 ? w[1] : "" {
      case "amount": if let f = l.compactMap({ $0 as? Field }).first { f.value = rest; f.commit(rest) }
      case "slide": if let k = l.compactMap({ $0 as? AmountSlider }).first { let y = k.bounds.midY; for i in 0...8 { let p = k.convert(NSPoint(x: 6 + (k.bounds.width - 12) * CGFloat(v[0]) * CGFloat(i) / 8, y: y), to: nil); mouse(i == 0 ? .leftMouseDown : .leftMouseDragged, p, []) }; mouse(.leftMouseUp, k.convert(NSPoint(x: 6 + (k.bounds.width - 12) * CGFloat(v[0]), y: y), to: nil), []) }
      case "press": if let c = l.compactMap({ $0 as? Button }).first(where: { $0.toolTip?.hasPrefix(rest) == true }) { _ = c.accessibilityPerformPress() } else if let c = l.compactMap({ $0 as? Segmented }).first, let i = c.items.firstIndex(where: { $0.help == rest }) { c.index = i; c.pick(i) } else { log += "   no such button\n" }
      case "focus": if let k = l.compactMap({ $0 as? AmountSlider }).first { editor.window.makeFirstResponder(k) }
      default: break }
      log += "   bar: \(b.kind), \(b.points) points, \(l.compactMap { ($0 as? Field)?.value }.joined(separator: " ")), slider \(l.compactMap { ($0 as? AmountSlider).map { "\($0.value)" } }.joined())\n"
    case "pwell":     // pwell | pwell open | pwell color FF0000 [opacity] | pwell gradient | pwell picture file | pwell style Name | pwell pattern Layer | pwell library | pwell row Name: the fill the Paint tool has in hand
      let c = editor.vectorBar.well; if w.count > 1 { switch w[1] { case "open": _ = c.accessibilityPerformPress(); case "gradient": c.change(.kind(0, 1)); case "picture": if let p = try? Photo(contentsOf: URL(fileURLWithPath: w.dropFirst(2).joined(separator: " "))) { c.change(picture: .use(p)); PaintWindow.current?.picker.back() } else { log += "   no such picture\n" }
      case "library": PaintWindow.current?.picker.mode = .library
      case "row": let t = w.dropFirst(2).joined(separator: " "); func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }     // clicks a row of the list in that window
        if let l = PaintWindow.current?.contentView.map(all)?.compactMap({ $0 as? QuickList }).first, let r = l.accessibilityChildren()?.compactMap({ $0 as? NSAccessibilityElement }).first(where: { $0.accessibilityLabel()?.hasPrefix(t) == true }) { _ = r.accessibilityPerformPress() } else { log += "   no such row\n" }
      case "style": let t = w.dropFirst(2).joined(separator: " "); if let g = editor.engine, let st = g.sync({ g.scene.sharedStyles(.fill) }).first(where: { $0.name == t }) { c.spot.wear?(st) } else { log += "   no such style\n" }
      case "pattern": let t = w.dropFirst(2).joined(separator: " "); if let g = editor.engine, let n = editor.canvas.page?.children.first(where: { $0.p.name == t }) { c.change(.pattern(0, .source(g.sync { g.scene.guid(of: n.index) }))); PaintWindow.current?.picker.back() } else { log += "   no such layer\n" } case "color": if let n = Int(w[2], radix: 16) { c.change(.color(0, [CGFloat(n >> 16 & 255) / 255, CGFloat(n >> 8 & 255) / 255, CGFloat(n & 255) / 255])); if w.count > 3, let a = Double(w[3]) { c.change(.opacity(0, CGFloat(a))) } }; default: break } }
      log += "   paint \(c.isHidden ? "hidden" : "shown") \(c.accessibilityValue() as? String ?? "none") opacity \(c.fill.map { Field.text(Double($0.paint.opacity)) } ?? "-"), window \(PaintWindow.current != nil), over \(editor.points?.brush.over == nil ? "nothing" : editor.points!.brush.gives ? "a region that gets it" : "a region that loses it"), regions \(editor.points.map { p in p.parts.map { "\($0.shape.net.areas.map(\.style))" }.joined(separator: " ") } ?? "")\n"
    case "prubber":     // prubber [weight] [round | square]: the brush of the Eraser tool, and what is left
      if let x = v.first { RubberWork.brush.weight = CGFloat(x) }; if w.contains("round") || w.contains("square") { RubberWork.brush.square = w.contains("square") }; editor.points?.retarget()
      log += "   eraser \(Field.text(Double(RubberWork.brush.weight))) \(RubberWork.brush.square ? "square" : "round"), ring \(editor.points?.rubber.ring.path.map { "\($0.boundingBoxOfPath.integral)" } ?? "none"), left \(editor.points.map { p in p.parts.map { "\($0.node?.p.type ?? "-") \($0.shape.net.points.count) points \($0.shape.net.pieces.count) lines \($0.shape.net.areas.count) regions" }.joined(separator: ", ") } ?? "nothing open"), put in the file in \(String(format: "%.1f", RubberWork.landing)) ms\n"
    case "pmate":     // pmate [other]: the shape that is open here, or the first other layer, is moved in the other half
      guard let p = editor.points, let k = p.node, let t = editor.twins.first, let g = editor.engine else { log += "   no points open, or no other half\n"; return true }; func find(_ n: Node) -> Node? { n.index == k.index ? n : n.children.lazy.compactMap(find).first }
      let e = editor, m = g.sync { w.contains("other") ? t.canvas.page?.children.first { $0.index != k.index } : t.canvas.page.flatMap(find) }, all = { g.sync { (try? g.scene.points(of: g.scene.shown.flatMap(find) ?? k)).map { "\($0.net.points.count) points, \($0.net.pieces.count) lines" } ?? "gone" } }, was = all(); guard let m else { log += "   not there\n"; return true }
      t.pick([m]); t.shift(10, 0); log += "   moved \(m.p.name ?? "") in the other half: \(e.points == nil ? "points closed" : "points open"), \(was), then \(all()), chosen here \(e.picked.count), text keys \(e.canvas.texting)\n"
    case "pbuild":     // what the Shape builder found, and what is open
      log += "   \(editor.points?.builder.made.map { "\($0.parts.count) parts" } ?? "no parts yet"), over \(editor.points?.builder.over.map { "\($0)" } ?? "nothing"), found in \(String(format: "%.1f", BuildWork.finding)) ms, put in the file in \(String(format: "%.1f", BuildWork.landing)) ms, open \(editor.points.map { p in p.parts.map { "\($0.node?.p.name ?? "-") \($0.shape.net.points.count) points \($0.shape.net.areas.count) regions" }.joined(separator: ", ") } ?? "nothing"), layers \(editor.kids(editor.canvas.page).map { $0.p.name ?? "" }.joined(separator: ", "))\n"
    case "pforce": editor.points?.force = v.first.map { CGFloat($0) }     // pforce [0...1]: how hard the pen of a tablet is pressed from here on
    case "pwave":     // pwave x y wide high [n] [hold] [press], where press swells the pressure of a pen up and down: draws a wave with the tool in hand, in n small moves; with hold the button stays down
      guard let p = editor.points, v.count > 3 else { return true }; let n = v.count > 4 ? Int(v[4]) : 120; func at(_ i: Int) -> CGPoint { let t = CGFloat(i) / CGFloat(n); return CGPoint(x: v[0] + t * v[2], y: v[1] + sin(t * 7) * v[3]) }
      let press = w.contains("press"); func feel(_ i: Int) { if press { p.force = 0.1 + 0.85 * abs(sin(CGFloat(i) / CGFloat(n) * 6)) } }; feel(0); p.down(at(0), f); var all: [Double] = []; for i in 1...n { feel(i); let t = CACurrentMediaTime(); p.dragged(at(i), f); all.append((CACurrentMediaTime() - t) * 1000); RunLoop.current.run(until: Date().addingTimeInterval(0.004)) }; if !w.contains("hold") { p.up(at(n), f) }; all.sort(); log += String(format: "   wave of %d moves: middle %.2f, 99 of 100 under %.2f, slowest %.2f ms\n", n, all[n / 2], all[n * 99 / 100], all[n - 1])
    case "ppaint":     // ppaint open | ppaint Gradient (a button of the color window) | ppaint blend n | ppaint stops FF0000 0000FF | ppaint turn: what the next line is painted with
      func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }; let l = editor.window.stage.map(all) ?? [], w0 = PaintWindow.current?.contentView.map(all) ?? []
      switch w.count > 1 ? w[1] : "" {
      case "open": if let p = l.compactMap({ $0 as? (any Pickable) }).first(where: { $0.spot.role == "pen stroke" }) { PaintWindow.open(p) } else { log += "   no such row\n" }
      case "blend": PenStroke.paint.change(.blend(0, Int(w[2])!)); PaintWindow.current?.picker.back()
      case "stops": PenStroke.paint.change(.stops(0, w.dropFirst(2).enumerated().map { i, h in let n = Int(h, radix: 16) ?? 0; return ([CGFloat(n >> 16 & 255) / 255, CGFloat(n >> 8 & 255) / 255, CGFloat(n & 255) / 255, 1], CGFloat(i) / CGFloat(max(w.count - 3, 1))) })); PaintWindow.current?.picker.back()
      case "turn": PenStroke.paint.change(.transform(0, .identity)); PaintWindow.current?.picker.back()
      case "": break
      default: if let b = w0.compactMap({ $0 as? Button }).first(where: { $0.toolTip == w.dropFirst().joined(separator: " ") }) { _ = b.accessibilityPerformPress() } else { log += "   no such button\n" } }
      let w1 = PaintWindow.current?.contentView.map(all) ?? []; let p = PenStroke.paint.fill?.paint; log += "   paint in hand: type \(p?.type ?? -1), \(p?.stops.count ?? 0) colors, blend \(p?.blend ?? 0), window \(PaintWindow.current != nil), buttons \(w1.compactMap { ($0 as? Button)?.toolTip }.prefix(8))\n"
    case "pwet":     // what the pencil or the brush paints while it moves, and what the next line will be
      let p = editor.points, k = p?.tool.kind ?? .pencil, l = editor.engine.map { PenStroke.look(k, in: $0) }; log += "   \(editor.engine.map { g in g.sync { g.scene.allBrushes().count } } ?? 0) brushes in the file, ink \(p?.wet.shows == true ? "shows, \(p!.wet.area!.integral)" : "none"), worked out in \(String(format: "%.1f", WetInk.slowest)) ms, main thread \(String(format: "%.2f", WetInk.held)) ms, landed in \(String(format: "%.1f", WetInk.landing)) ms (\(String(format: "%.1f", WetInk.work)) of work), cut to \((p?.wet.layer.mask as? CAShapeLayer)?.path.map { "\($0.boundingBoxOfPath.integral)" } ?? "nothing"); next \(k): \(l?.brush ?? "no brush") \(l?.weight ?? 0) \(l?.shade != nil ? "gradient" : l?.color.map { "\($0)" } ?? "own color")\(l?.blend.map { " blend \($0)" } ?? "")\(l?.backward == true ? " backward" : "")\(l?.marks.map { " \($0)" } ?? "")\n"
    case "pstops":     // the width points of the open shapes, the chosen ones marked, and what is under the pointer
      log += "   widths \(editor.points.map { p in p.parts.map { q in q.shape.widths.enumerated().map { (i, s) in String(format: "%.3f:%.2f/%.2f", s.at, s.up, s.down) + (q.stops.contains(i) ? "*" : "") }.joined(separator: " ") }.joined(separator: " | ") } ?? "nothing open") over \(editor.points?.wides.hit.map { "\($0)" } ?? "nothing") field \(editor.points?.wides.field?.value ?? "none") chosen \(editor.points?.chosenWidth.value.map { Field.text($0) } ?? "-")\n"
    case "pgrid":     // pgrid x y size n: a new layer with n by n closed parts, all of whose points are shared
      guard let g = editor.engine, let page = editor.canvas.page, v.count > 3 else { return true }; let n = Int(v[3]), s = Float(v[2]) / Float(n); var q = Shape()
      for y in 0...n { for x in 0...n { q.net.points.append(.init(at: SIMD2(Float(x) * s, Float(y) * s))) } }; for y in 0...n { for x in 0...n { let i = y * (n + 1) + x; if x < n { q.net.connect(i, i + 1) }; if y < n { q.net.connect(i, i + n + 1) } } }
      q.net.areas = q.net.regions().map { .init(loops: $0.loops) }; let m = Settled(q); editor.act { _ in var k: Node!; let st = try g.scene.recorded { k = try g.scene.create(m, in: page, filled: true); try g.scene.edit(k, .transform(CGAffineTransform(translationX: v[0], y: v[1]))) }; return (st, [k]) }
      log += "   \(q.net.points.count) points, \(q.net.pieces.count) lines, \(q.net.areas.count) regions\n"
    case "pparts":     // every open shape with its chosen points, and what the panel says
      guard let p = editor.points else { log += "   no points open\n"; return true }; p.each { let k = p.node; log += "   \(p.active == p.latest ? "*" : " ")\(k?.p.name ?? "new") \(k?.p.type ?? "") \(p.shape.net.points.count) points, chosen \(p.chosen.sorted()), corner \(k.map { let f = $0.pageFrame; return "\(Field.text(Double(f.minX))),\(Field.text(Double(f.minY))) \(Field.text(Double(f.width)))x\(Field.text(Double(f.height)))" } ?? "")\n" }; log += "   panel \(editor.kind.stringValue), X \(p.spotText.x.map(Field.text) ?? "mixed"), Y \(p.spotText.y.map(Field.text) ?? "mixed")\n"
    case "pinfo":
      guard let p = editor.points else { log += "   no points open\n"; return true }; let n = p.shape.net, k = p.node
      log += "   tool \(p.tool)\(p.bends ? " bending" : ""), \(n.points.count) points, \(n.pieces.count) lines, \(n.pieces.filter { !$0.isStraight }.count) curved, \(n.areas.count) areas, chosen \(p.chosen.sorted()), handles \(p.picks.count), mirroring \(p.kindOfChosen.map { "\($0)" } ?? "none"), distances \(p.gauge.numbers.map { Field.text($0) }), over \(editor.canvas.hovered?.p.name ?? "nothing"), layer \(k?.p.name ?? "none"), corner \(k.map { let f = $0.pageFrame; return "\(Field.text(Double(f.minX))),\(Field.text(Double(f.minY))) \(Field.text(Double(f.width)))x\(Field.text(Double(f.height)))" } ?? ""), undo \(editor.undo.canUndo)\n"
      log += "   at \(n.points.prefix(8).map { let q = p.page($0.at); return "\(Field.text(Double(q.x))),\(Field.text(Double(q.y)))" }.joined(separator: " "))\n"
    default: return false }
    return true }
}
