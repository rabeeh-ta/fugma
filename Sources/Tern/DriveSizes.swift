import AppKit
import FigCodec

private weak var pressed: NSView?, floating: NSWindow?
extension Driver {
  /// The system gives no events to a window that is never shown, so a hidden one gets them straight from here, in the same order.
  func send(_ e: NSEvent) {
    guard Self.hidden else { NSApp.postEvent(e, atStart: false); return }
    DispatchQueue.main.async { [self] in
      // A small window that lies over the place gets the press.
      if [.leftMouseDown, .leftMouseUp, .leftMouseDragged, .mouseMoved].contains(e.type) {
        let at = editor.window.convertPoint(toScreen: e.locationInWindow), over = e.type == .leftMouseDown || e.type == .mouseMoved ? Self.floats.first { $0.frame.contains(at) } : floating
        if e.type == .leftMouseDown { floating = over }
        if let w = over, let k = NSEvent.mouseEvent(with: e.type, location: w.convertPoint(fromScreen: at), modifierFlags: e.modifierFlags, timestamp: e.timestamp, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: e.type == .mouseMoved ? 0 : e.clickCount, pressure: 1) { hand(k, w); return } }
      hand(e, editor.window) } }
  /// Copy, Cut, Paste and Select all go to whatever has the keyboard. Menus only find that in a window that is shown.
  private func loose(_ e: NSEvent, _ w: NSWindow) -> Bool {
    let f = e.modifierFlags.intersection([.command, .shift, .option, .control]); func find(_ m: NSMenu) -> NSMenuItem? { for i in m.items { if i.target == nil, i.submenu == nil, i.action != nil, i.keyEquivalent == e.charactersIgnoringModifiers, i.keyEquivalentModifierMask == f { return i }; if let s = i.submenu, let r = find(s) { return r } }; return nil }
    guard let i = NSApp.mainMenu.flatMap(find), let a = i.action else { return false }; if !(w.firstResponder is NSTextView), !allows(i, a, w) { log += "   not possible now: \(i.title)\n"; return true }
    return w.firstResponder?.tryToPerform(a, with: i) == true || w.tryToPerform(a, with: i) || editor.responds(to: a) && editor.perform(a, with: i) != nil }
  /// Asks the first one that would do it, as a menu does.
  private func allows(_ i: NSMenuItem, _ a: Selector, _ w: NSWindow) -> Bool {
    var r = w.firstResponder; while let q = r { if q.responds(to: a) { return (q as? NSMenuItemValidation)?.validateMenuItem(i) ?? true }; r = q.nextResponder }; return editor.validateMenuItem(i) }
  static var floats: [NSWindow] { ([Popup.current, PaintWindow.current?.side, PaintWindow.current, SideWindow.current, Playground.current, PairWindow.current] as [NSWindow?]).compactMap { $0 } }
  private func hand(_ e: NSEvent, _ w: NSWindow) {
      // The event comes later than the line that sent it, so its keys are held once more.
      if [.leftMouseDown, .leftMouseUp, .leftMouseDragged, .mouseMoved].contains(e.type), !e.modifierFlags.intersection([.command, .shift, .option, .control]).isEmpty { Self.held = e.modifierFlags }; defer { Self.held = nil }
      switch e.type {
      case .leftMouseDown: let v = w.contentView?.hitTest(e.locationInWindow); pressed = v
        // Buttons wait for the next event of their window, and none would come.
        if let c = v as? Control, !(c is DragControl), !(c is Field), !(c is StyleBoard), !(c is PropertyRow), !(c is FileName) { pressed = nil; if let s = c as? Segmented { s.press(at: s.convert(e.locationInWindow, from: nil)) } else { _ = c.accessibilityPerformPress() } } else { v?.mouseDown(with: e) }
      case .rightMouseDown: w.contentView?.hitTest(e.locationInWindow)?.rightMouseDown(with: e)
      case .leftMouseDragged: pressed?.mouseDragged(with: e)
      case .leftMouseUp: pressed?.mouseUp(with: e); pressed = nil
      case .mouseMoved: w.contentView?.hitTest(e.locationInWindow)?.mouseMoved(with: e)
      case .keyDown: let to: NSWindow = Popup.current ?? editor.window; guard let e = to === editor.window ? editor.heard(e) : e else { break }; if !e.modifierFlags.contains(.command) || !to.performKeyEquivalent(with: e) && !loose(e, to) && NSApp.mainMenu?.performKeyEquivalent(with: e) != true { if e.keyCode == 53, to !== editor.window, !(to.firstResponder is NSTextView) { Popup.current?.close() } else { to.firstResponder?.keyDown(with: e) } }
      case .keyUp: editor.window.firstResponder?.keyUp(with: e)
      default: break }
      // Each event ends its own undo step, as it does in a window that is shown.
      if let x = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) { NSApp.postEvent(x, atStart: false) } }
}
extension Segmented { func press(at p: NSPoint) { let i = min(max(Int(p.x / bounds.width * CGFloat(items.count)), 0), items.count - 1); if i != index { index = i; pick(i) } } }

/// Test commands for sizes, pictures and the scale tool.
extension Driver {
  private func look<T: NSView>(_ v: NSView, _ f: (T) -> Bool) -> T? { if let t = v as? T, f(t) { return t }; for k in v.subviews { if let r: T = look(k, f) { return r } }; return nil }
  private func pull(_ a: NSPoint, _ dx: Double, _ dy: Double, _ f: NSEvent.ModifierFlags, hold: Bool = false) {
    mouse(.leftMouseDown, a, f); for i in 1...12 { let k = Double(i) / 12; mouse(.leftMouseDragged, NSPoint(x: a.x + dx * k, y: a.y - dy * k), f) }; if !hold { mouse(.leftMouseUp, NSPoint(x: a.x + dx, y: a.y - dy), f) } }
  /// Returns false for a line it does not know.
  func sizing(_ w: [String], _ line: String) -> Bool {
    let c = editor.canvas, e = editor, rest = w.dropFirst().joined(separator: " "), parts = rest.components(separatedBy: " = ")
    switch w[0] {
    case "corner", "keepcorner":       // corner i dx dy [shift] : drags one of the eight squares around the selection, in reading order. keepcorner doesn't let go
      guard let f = c.selectionFrame else { log += "NOT FOUND selection\n"; break }; let r = c.screen(f), g = Canvas.grips[Int(w[1])!]
      if let s = c.slant { pull(c.convert(c.screen(CGRect(origin: s.at(g), size: .zero)).origin, to: nil), Double(w[2])!, Double(w[3])!, flags(w), hold: w[0] == "keepcorner"); break }
      pull(c.convert(NSPoint(x: r.minX + r.width * g.x, y: r.minY + r.height * g.y), to: nil), Double(w[2])!, Double(w[3])!, flags(w), hold: w[0] == "keepcorner")
    case "stands":       // how the layers stand on the page, and the box around them
      for n in e.picked { let t = n.toPage, z = n.p.size ?? .zero; log += "   \(n.p.name ?? "") \(Int((atan2(t.b, t.a) * 180 / .pi).rounded()))°\(t.a * t.d - t.b * t.c < 0 ? " flipped" : "") \(Field.text(z.width))×\(Field.text(z.height)) in \(n.pageFrame.integral)\n" }
      log += "   box \(c.slant.map { "slanted " + $0.corners.map { "\(Int($0.x.rounded())),\(Int($0.y.rounded()))" }.joined(separator: " ") } ?? "straight \(c.ghost ?? c.selectionFrame ?? .null)")\n"
    case "crop":         // crop i dx dy : drags one of the dots of an open picture
      guard let k = e.work.knobs, k.dots().indices.contains(Int(w[1])!) else { log += "NOT FOUND dot\n"; break }; let p = k.dots()[Int(w[1])!].at; pull(c.convert(c.screen(CGRect(origin: p, size: .zero)).origin, to: nil), Double(w[2])!, Double(w[3])!, flags(w))
    case "control":      // control Help text : presses the control with that help
      if let v = Self.floats.lazy.compactMap({ $0.contentView.flatMap { self.look($0) { (c: Control) in c.toolTip == rest } } }).first { _ = v.accessibilityPerformPress(); break }
      guard let v: Control = look(e.root!, { $0.toolTip == rest && !$0.isHiddenOrHasHiddenAncestor }) else { log += "NOT FOUND control\n"; break }
      v.scrollToVisible(v.bounds); let p = v.convert(NSPoint(x: v is Toggle ? 14 : v.bounds.midX, y: v.bounds.midY), to: nil); mouse(.mouseMoved, p, []); mouse(.leftMouseDown, p, []); mouse(.leftMouseUp, p, [])
    case "put":          // put Help text = value
      guard let v: Field = SideWindow.current?.contentView.flatMap({ look($0, { $0.toolTip == parts[0] }) }) ?? look(e.root!, { $0.toolTip == parts[0] }) else { log += "NOT FOUND field\n"; break }; v.value = parts[1]; v.commit(parts[1])
    case "scrub":        // scrub Help text = value : as if the label had been dragged there
      guard let v: Field = SideWindow.current?.contentView.flatMap({ look($0, { $0.toolTip == parts[0] }) }) ?? look(e.root!, { $0.toolTip == parts[0] }) else { log += "NOT FOUND field\n"; break }; let x = Double(parts[1])!; for i in 1...10 { v.scrubbing?(x * Double(i) / 10) }; v.scrubbed(x)
    case "pickin":       // pickin Help text = title
      if let s = SideWindow.current?.contentView, let v: Segmented = look(s, { $0.toolTip == parts[0] }), let i = v.items.firstIndex(where: { $0.title == parts[1] || $0.help == parts[1] }) { v.index = i; v.pick(i); break }
      guard let v: Dropdown = SideWindow.current?.contentView.flatMap({ look($0, { $0.toolTip == parts[0] }) }) ?? look(e.root!, { $0.toolTip == parts[0] }), let i = v.items.firstIndex(of: parts[1]) else { log += "NOT FOUND choice\n"; break }; v.pick(i)
    case "sidetab": SideWindow.current?.page.turn(rest)     // sidetab Details : the words at the top of the window beside the panel
    case "sidepoint":    // sidepoint Hanging quotes [= On] : the pointer over a row of that window, or over one of its choices
      guard let r: Setting = SideWindow.current?.contentView.flatMap({ look($0, { $0.words.stringValue == parts[0] }) }) else { log += "NOT FOUND row\n"; break }
      if parts.count > 1, let v = r.arrangedSubviews.compactMap({ $0 as? Segmented }).first { v.hot = v.items.firstIndex { $0.help == parts[1] || $0.title == parts[1] } } else { r.pointed?(true) }
    case "openpaint":    // openpaint : opens or closes the first fill
      if let n = c.selected, !(n.p.fills ?? []).isEmpty { e.work.open = e.work.open == nil ? (.fills, n.p.fills!.count - 1) : nil; e.rebuild() }
    case "adjust":       // adjust Exposure 0.5 : drags that line
      guard let v: AdjustRow = look(e.extra, { $0.name == w[1] }) else { log += "NOT FOUND line\n"; break }; v.scrollToVisible(v.bounds); let t = v.bounds.width - 78 - 40, from = v.convert(NSPoint(x: 78 + t / 2, y: v.bounds.midY), to: nil); pull(from, Double(t) / 2 * Double(w[2])!, 0, [])
    case "dropfiles":    // dropfiles x y [alt] file|file : as if let go there
      let p = c.convert(at(w[1], w[2]), from: nil), l = String(line[line.firstIndex(of: "/")!...]).components(separatedBy: "|").map { Outside.file(URL(fileURLWithPath: $0)) }
      let t = CACurrentMediaTime(), ok = c.take(l, at: CGPoint(x: c.origin.x + p.x / c.zoom, y: c.origin.y + p.y / c.zoom), apart: w[3] == "alt"); log += String(format: "taken %@ in %.1f ms\n", "\(ok)", (CACurrentMediaTime() - t) * 1000)
    case "copyfile":     // copyfile file : puts a picture on the clipboard, as another app would
      if let d = FileManager.default.contents(atPath: rest) { Share.board.clearContents(); Share.board.setData(d, forType: rest.hasSuffix("png") ? .png : .tiff) }
    case "shape":        // shape : what the selected layer has of all this
      guard let n = c.selected else { break }
      let f = n.p.fills?.last, t = f?.transform ?? .identity; log += "shape: hold \(n.hold(0)),\(n.hold(1)) proportions \(n.proportions.map { "\($0.width):\($0.height)" } ?? "free") smoothing \(n.p.smoothing ?? 0) dash \(n.p.dash ?? []) side \(n.p.strokeAlign ?? 1) stroke \(n.p.strokeWeight ?? 0) radii \(n.p.radii ?? []) text \(n.p.fontSize ?? 0)"
      log += " fill \(f?.type ?? -1) mode \(f?.scaleMode ?? -1) \(f?.image?.prefix(6) ?? "") crop \([t.a, t.b, t.c, t.d, t.tx, t.ty].map { Field.text(Double($0)) }) adjust \(f?.adjust?.map { Field.text(Double($0)) } ?? []) pictures added \(e.engine?.archive.added.count ?? 0)\n"
    case "copyhere":     // copyhere n : the n-th component copy of the page with layers inside that isn't arranged by its frame
      var l: [Node] = []; func go(_ n: Node) { for k in n.children where k.p.visible != false { if k.p.type == "INSTANCE" { if k.children.count > 1, c.canResize(k), e.engine?.scene.seated(k) == false { l.append(k) } } else { go(k) } } }
      e.engine?.sync { c.page.map(go) }; if let i = Int(w[1]), l.indices.contains(i) { c.selected = l[i]; e.reveal(l[i]); e.fill(l[i]); c.fit(l[i].pageFrame.insetBy(dx: -80, dy: -80)) }; log += "\(l.count) such copies\n"
    case "redo": e.redoEdit()
    case "undo": e.undoEdit()
    case "pastehere": e.paste(nil)
    case "kids": log += "kids: " + (c.selected?.children.map { k in let f = k.pageFrame; return [f.minX, f.minY, f.width, f.height].map { Field.text(Double($0)) }.joined(separator: ",") }.joined(separator: " | ") ?? "") + "\n"
    default: return false }
    return true
  }
}
