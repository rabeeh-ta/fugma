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
    case "pup": editor.points?.up(at(0), f)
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
    case "pparts":     // every open shape with its chosen points, and what the panel says
      guard let p = editor.points else { log += "   no points open\n"; return true }; p.each { let k = p.node; log += "   \(p.active == p.latest ? "*" : " ")\(k?.p.name ?? "new") \(k?.p.type ?? "") \(p.shape.net.points.count) points, chosen \(p.chosen.sorted()), corner \(k.map { let f = $0.pageFrame; return "\(Field.text(Double(f.minX))),\(Field.text(Double(f.minY))) \(Field.text(Double(f.width)))x\(Field.text(Double(f.height)))" } ?? "")\n" }; log += "   panel \(editor.kind.stringValue), X \(p.spotText.x.map(Field.text) ?? "mixed"), Y \(p.spotText.y.map(Field.text) ?? "mixed")\n"
    case "pinfo":
      guard let p = editor.points else { log += "   no points open\n"; return true }; let n = p.shape.net, k = p.node
      log += "   tool \(p.tool)\(p.bends ? " bending" : ""), \(n.points.count) points, \(n.pieces.count) lines, \(n.pieces.filter { !$0.isStraight }.count) curved, \(n.areas.count) areas, chosen \(p.chosen.sorted()), handles \(p.picks.count), mirroring \(p.kindOfChosen.map { "\($0)" } ?? "none"), distances \(p.gauge.numbers.map { Field.text($0) }), over \(editor.canvas.hovered?.p.name ?? "nothing"), layer \(k?.p.name ?? "none"), corner \(k.map { let f = $0.pageFrame; return "\(Field.text(Double(f.minX))),\(Field.text(Double(f.minY))) \(Field.text(Double(f.width)))x\(Field.text(Double(f.height)))" } ?? ""), undo \(editor.undo.canUndo)\n"
      log += "   at \(n.points.prefix(8).map { let q = p.page($0.at); return "\(Field.text(Double(q.x))),\(Field.text(Double(q.y)))" }.joined(separator: " "))\n"
    default: return false }
    return true }
}
