import AppKit
import FigCodec

/// Test commands for notes, layout grids and guides. They say numbers and kinds, no words of the design:
///   extra notes|grids|rulers on|off    as the menu does
///   extrastate                         what is read and drawn, and how long both took
///   noteadd words, noteset n words, noteremove n, notepin n KIND, notefile n k     on the selected layer
///   noteopen n                         presses the nth marker in view
///   notewrite                          the plus of the panel, with the keyboard in the new note
///   notelist, gonote n
///   gridadd columns|rows|squares, gridset n count|offset|size|gutter|fit|color value…, gridremove n, gridopen n
///   guide x y x y [free]               presses, drags and lets go, in window points from the top left
///   guidehold x y x y                  the same without letting go, for pictures
///   guidekey delete|escape
///   slide x y x y                      a drag of layers with everything a real one meets, and what it lined up with
///   glide n dx dy, zoomin n amount     scrolls or zooms without a display, and times each step with its drawing
///   extrakey letter code shift|control a key as the canvas gets it
///   guidelist, notes?                     where the guides are, and what the list shows
extension Driver {
  func extraThings(_ w: [String], _ line: String) -> Double? {
    if Self.hidden { Popup.silent = true }     // a popup is a window of its own, and would show
    // Without real events, steps would run together into one.
    let u = editor.undo, edits = ["noteadd", "noteset", "notepin", "notefile", "noteremove", "gridadd", "gridset", "gridremove", "guide", "guidekey", "slide"].contains(w[0])
    if edits { while u.groupingLevel > 0 { u.endUndoGrouping() }; u.groupsByEvent = false; u.beginUndoGrouping() }; defer { if edits { u.endUndoGrouping(); u.groupsByEvent = true } }
    let x = editor.extras, c = editor.canvas, n = c.selected
    func rest(_ k: Int) -> String { w.dropFirst(k).joined(separator: " ").replacingOccurrences(of: "\\n", with: "\n") }
    func say(_ s: String) { log += "   " + s + "\n" }
    func inView(_ a: String, _ b: String) -> NSPoint { let p = at(a, b); return x.view.map { $0.convert(p, from: nil) } ?? .zero }
    func timed(_ s: String, _ f: () -> Void) { let t = CACurrentMediaTime(); f(); say(String(format: "%@ in %.2f ms", s, (CACurrentMediaTime() - t) * 1000)) }
    switch w[0] {
    case "extra": let k: Extras.Kind = w[1] == "notes" ? .notes : w[1] == "grids" ? .grids : .rulers; let was = editor.unsaved; timed("\(w[1]) \(w[2])") { x.set(k, w[2] == "on") }; if was != editor.unsaved { say("WRONG, looking marked the design as changed") }
    case "extrastate": let d = x.drawTimes.sorted(), v = x.view?.shown
      say("\(x.notes ? "notes " : "")\(x.grids ? "grids " : "")\(x.rulers ? "rulers " : "")| on this page: \(x.found.marks.count) noted, \(x.found.grids.count) with grids, \(x.found.lines.count) guides | markers in view \(v?.marks.count ?? 0), drawn \(v?.pictures ?? 0) | unsaved \(editor.unsaved)")
      if !d.isEmpty { say(String(format: "read in %.1f ms | %d drawings: median %.3f, 99%% %.3f, worst %.3f ms", x.readTime, d.count, d[d.count / 2], d[min(d.count - 1, d.count * 99 / 100)], d.last!) + String(format: ", of that %.3f ms working", x.worst.busy)) }; x.drawTimes = []; x.worst = (0, 0)
    case "noteadd": if let n { timed("added") { x.change(n, .add(LayerNote(text: rest(1)))) }; say("notes on the layer \(editor.engine!.sync { editor.engine!.scene.notes(n.index).count })") }
    case "noteset", "notepin", "notefile": if let n, let g = editor.engine { let i = Int(w[1])!; var v = g.sync { g.scene.notes(n.index) }; guard v.indices.contains(i) else { say("no such note"); break }
      if w[0] == "noteset" { v[i].text = rest(2) } else if w[0] == "notepin" { v[i].pins.append(w[2]) }
      if w[0] == "notefile" { let k = g.sync { g.scene.noteCategories() }[Int(w[2])!]; v[i].category = k.id; x.change(n, .set(i, v[i]), file: k.id == nil ? k.preset : nil) } else { x.change(n, .set(i, v[i])) }
      let now = g.sync { g.scene.notes(n.index)[i] }; say("now \(now.text.count) letters, \(now.pins.count) values, category \(now.category != nil)") }
    case "noteremove": if let n { x.change(n, .remove(Int(w[1])!)) }
    case "noteopen": if let v = x.view, let k = v.mark(Int(w[1])!) { timed("opened \(Popup.current != nil)") { v.show(note: Int(w[1])!) }; if let n = x.layer(k), let b = editor.engine { timed("field to show") { _ = NoteField("Some words") }; timed("field to write in") { let f = NoteField("Some words"); f.edit() }; timed("again") { let f = NoteField("Some words"); f.edit() }; timed("panel part") { x.panel(n) }; timed("whole panel") { editor.fill(n); Later.now("panel", of: editor) }; timed("card") { _ = b.sync { NoteCard(x, n, b.scene.notes(n.index), b.scene.noteCategories(), b.scene) } } }; say("popup \(Popup.current != nil), layer #\(c.selected?.index ?? -1)") }
    case "notewrite": if let n { x.write(n, new: true); say("keyboard in the note: \(editor.window.firstResponder is NSTextView)") }
    case "notetype": if let t = editor.window.firstResponder as? NSTextView { timed("first letter") { t.insertText(String(rest(1).prefix(1)), replacementRange: t.selectedRange()) }; timed("the rest") { t.insertText(String(rest(1).dropFirst()), replacementRange: t.selectedRange()) }; timed("done") { editor.window.makeFirstResponder(c) } } else { say("nowhere to type") }
    case "notelist": timed("list") { x.toggleList() }; return 0.8
    case "notes?": say("list: \(x.list?.report ?? "closed")")
    case "gonote": let was = editor.pageIndex; x.list?.item(Int(w[1])!); say("from page \(was)"); return 0.05
    case "gridadd": if let n { timed("added") { x.open = editor.engine!.sync { editor.engine!.scene.grids(n).list.count }; x.change(n, .add(LayoutGrid(w[1] == "rows" ? .rows : w[1] == "squares" ? .squares : .columns))) } }
    case "gridopen": x.open = Int(w[1]); editor.rebuild()
    case "gridremove": if let n { x.change(n, .remove(Int(w[1])!)) }
    case "gridset": if let n, let g = editor.engine { let i = Int(w[1])!, l = g.sync { g.scene.grids(n).list }; guard l.indices.contains(i) else { say("no such grid"); break }; var v = l[i]; let k = w[3...].compactMap(Double.init).map { CGFloat($0) }
      switch w[2] { case "count": v.count = Int(k[0]); case "offset": v.offset = k[0]; case "size": v.size = k[0]; case "gutter": v.gutter = k[0]; case "fit": v.fit = LayoutGrid.Fit(rawValue: Int(k[0]))!; case "shown": v.shown = k[0] > 0; default: v.color = k }
      timed("changed") { x.change(n, .set(i, v)) }; say(g.sync { g.scene.grids(n).list.map(Extras.words).joined(separator: " | ") }) }
    case "guide", "guidehold": guard let v = x.view else { say("no rulers"); break }; let a = inView(w[1], w[2]), b = inView(w[3], w[4]); say("hit \(editor.window.contentView!.hitTest(at(w[1], w[2])).map { String(describing: type(of: $0)) } ?? "nothing")"); v.press(a); var worst = 0.0
      for i in 1...20 { let k = CGFloat(i) / 20, t = CACurrentMediaTime(); v.drag(NSPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k), free: w.last == "free"); worst = max(worst, (CACurrentMediaTime() - t) * 1000) }
      if w[0] == "guide" { let t = CACurrentMediaTime(); v.release(b); say(String(format: "longest step %.2f ms, let go in %.2f ms", worst, (CACurrentMediaTime() - t) * 1000)) }
      return 0.5
    case "guidelist": say("guides: " + x.found.lines.map { "\($0.guide.upright ? "x" : "y") \(Field.text(Double($0.guide.at)))\($0.frame == nil ? "" : " in #\($0.owner)")" }.joined(separator: ", ") + (x.view?.picked == nil ? "" : " | one picked"))
    case "guidekey": say(w[1] == "delete" ? "deleted \(x.view?.deletePicked() ?? false)" : "stopped \(x.view?.stop() ?? false)")
    case "slide": let from = at(w[1], w[2]), to = at(w[3], w[4]); func e(_ t: NSEvent.EventType, _ p: NSPoint) -> NSEvent { NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: editor.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)! }
      say("hit \(editor.window.contentView!.hitTest(from).map { String(describing: type(of: $0)) } ?? "nothing")"); c.mouseDown(with: e(.leftMouseDown, from)); var worst = 0.0
      for i in 1...20 { let k = CGFloat(i) / 20, t = CACurrentMediaTime(); c.mouseDragged(with: e(.leftMouseDragged, NSPoint(x: from.x + (to.x - from.x) * k, y: from.y + (to.y - from.y) * k))); worst = max(worst, (CACurrentMediaTime() - t) * 1000) }
      let g = c.ghost, lines = c.arranger.shown.count; if w.count < 6 { c.mouseUp(with: e(.leftMouseUp, to)) }; say(String(format: "moved to %@, %d lines shown, longest step %.2f ms", g.map { "\(Field.text(Double($0.minX))),\(Field.text(Double($0.minY)))" } ?? "nowhere", lines, worst))
    case "glide", "zoomin": let n = Int(w[1])!, p = at("700", "500"); var all: [Double] = [], work: [Double] = [], left = n; held = true
      func step() {
        guard left > 0 else { let a = all.sorted(), b = work.sorted(); say(String(format: "%d steps, all of the main thread's part: median %.2f, 99%% %.2f, worst %.2f ms | working: median %.2f, worst %.2f ms | memory %d MB", n, a[n / 2], a[n * 99 / 100], a[n - 1], b[n / 2], b[n - 1], Self.memory)); held = false; return }
        left -= 1; let t = CACurrentMediaTime(), k = Extras.busy
        if w[0] == "zoomin" { let e = Pinch(); e.amount = Double(w[2])!; e.place = p; c.magnify(with: e) } else if let g = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: Int32(w[3])!, wheel2: Int32(w[2])!, wheel3: 0), let e = NSEvent(cgEvent: g) { (editor.window.contentView!.hitTest(p) ?? c).scrollWheel(with: e) }
        x.view?.displayIfNeeded(); CATransaction.flush(); all.append((CACurrentMediaTime() - t) * 1000); work.append(Extras.busy - k); DispatchQueue.main.asyncAfter(deadline: .now() + 0.012) { step() } }
      step(); return 0.02
    case "extrakey":
      var f: NSEvent.ModifierFlags = []; if w.contains("shift") { f.insert(.shift) }; if w.contains("control") { f.insert(.control) }
      if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: f, timestamp: 0, windowNumber: editor.window.windowNumber, context: nil, characters: w[1], charactersIgnoringModifiers: f.contains(.shift) ? w[1].uppercased() : w[1], isARepeat: false, keyCode: UInt16(w[2])!) { c.keyDown(with: e) }
      say("notes \(x.notes) grids \(x.grids) rulers \(x.rulers) tool \(c.shape ?? "move")")
    default: return nil }
    return 0.3
  }
}
