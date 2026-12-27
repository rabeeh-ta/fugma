import AppKit
import FigCodec

/// Test scripts for the auto layout panel: real clicks on its controls by their name, and what frames and fields say afterwards.
extension Driver {
  private func all(_ v: NSView) -> [NSView] { v.isHidden || v.alphaValue == 0 ? [] : [v] + v.subviews.flatMap(all) }
  private var panel: [NSView] { (editor.inspector.fixed + [editor.extra]).flatMap(all) }
  private func name(_ v: NSView) -> String { ((v as? Control)?.toolTip ?? v.accessibilityLabel() ?? "").components(separatedBy: "\n")[0] }
  /// The first control of that name. Its middle, in the window.
  private func control(_ s: String) -> Control? { let l = panel.compactMap { $0 as? Control }; return l.first { name($0) == s } ?? l.first { ($0 as? Button)?.title == s } }
  private func press(_ v: NSView, _ p: NSPoint, _ f: NSEvent.ModifierFlags) { v.scrollToVisible(v.bounds); let q = v.convert(p, to: nil); mouse(.mouseMoved, q, f); mouse(.leftMouseDown, q, f); mouse(.leftMouseUp, q, f) }
  static func told(_ n: Node) -> String {
    let a = n.p.flow, w = [Sizing.fixed: "fixed", .hug: "hug", .fill: "fill"], z = n.p.size ?? .zero
    func t(_ v: CGFloat) -> String { Field.text(Double(v)) }
    let l = (0...1).map { d in let l = n.limits(d); return "\(l.least.map(t) ?? "-")…\(l.most.map(t) ?? "-")" }
    let way = ["free", "across", "down", "grid"][min(n.p.stack ?? 0, 3)], wraps = a?.wrap == true
    let gap = n.spreads ? "Auto" : n.isGrid ? "\(t(n.gridGaps.column)) \(t(n.gridGaps.row))" : t(n.p.gap ?? 0), lines = a?.spread == 1 ? "Auto" : t(n.rowGap)
    var s = "\(n.p.name ?? "?"): \(way)"; if wraps { s += " wrapped" }; s += " gap \(gap)"; if wraps { s += " lines \(lines)" }
    s += " pads \(n.pads.map(t).joined(separator: " ")) at \(a?.alignMain ?? 0),\(a?.alignCross ?? 0)"
    s += " size \(t(z.width))×\(t(z.height)) \(w[n.sizing(0)]!) \(w[n.sizing(1)]!) limits \(l[0]) \(l[1])"
    s += " line \(a?.borders == true) order \(a?.reversed == true) place \(t(n.framed.tx)),\(t(n.framed.ty)) alone \(n.p.absolute == true)"; return s }
  /// True when the line was one of these.
  func flowsLine(_ w: [String], _ line: String) -> Bool {
    // clickon cmd shift : Horizontal padding     the keys and the colon may be left out
    func named(_ s: String) -> (String, NSEvent.ModifierFlags) { let q = s.components(separatedBy: " : "); return q.count == 2 ? (q[1], flags(q[0].split(separator: " ").map(String.init))) : (s, []) }
    let rest = line.split(separator: " ", maxSplits: 1).dropFirst().first.map(String.init) ?? ""
    switch w[0] {
    case "frames":      // frames : every layer on the page and in frames of the page, one line each
      for n in editor.kids(editor.canvas.page) { log += "   \(Self.told(n))\n"; if w.count > 1 { for k in n.children { log += "     \(Self.told(k))\n" } } }
    case "panelsays":   // what every field and choice of the panel shows
      log += "   \(editor.kind.stringValue) | " + panel.compactMap { v -> String? in
        if let f = v as? Field { return "\(name(f)) = \(f.isMixed ? "Mixed" : f.value)\(f.variable?.name.map { " follows \($0)" } ?? "")\(f.isEnabled ? "" : " (off)")" }
        if let s = v as? Segmented { return "\(name(s)) = \(s.index.map { s.items[$0].help } ?? "Mixed")" }; if let p = v as? AlignPad { return "Pad = \(p.accessibilityValue() as? String ?? "?")" }
        if let b = v as? Button, !name(b).isEmpty { return "[\(name(b))\(b.chosen ? " on" : "")\(b.isEnabled ? "" : " off")]" }; return nil }.joined(separator: ", ") + "\n"
    case "clickon": let (s, f) = named(rest); if let c = control(s) { press(c, NSPoint(x: c is Field ? c.bounds.width * 0.65 : c.bounds.midX, y: c.bounds.midY), f) } else { log += "NOT FOUND \(s)\n" }
    case "arrowon": if let c = control(rest) { c.hovering = true; press(c, NSPoint(x: c.bounds.maxX - 11, y: c.bounds.midY), []) } else { log += "NOT FOUND \(rest)\n" }
    case "hoveron": if let c = control(rest) { let q = c.convert(NSPoint(x: c.bounds.midX, y: c.bounds.midY), to: nil); mouse(.mouseMoved, q, []); c.hovering = true } else { log += "NOT FOUND \(rest)\n" }
    case "clickpart":   // clickpart Vertical : that part of a row of choices
      if let (v, i) = panel.lazy.compactMap({ v -> (Segmented, Int)? in guard let s = v as? Segmented, let i = s.items.firstIndex(where: { $0.help == rest }) else { return nil }; return (s, i) }).first { press(v, NSPoint(x: v.bounds.width * (CGFloat(i) + 0.5) / CGFloat(v.items.count), y: v.bounds.midY), []) } else { log += "NOT FOUND \(rest)\n" }
    case "padcell":     // padcell 2 0 : the place at the right in the first row
      // A hidden window gives the pad no presses of its own, so its cell is pressed.
      if let p = panel.first(where: { $0 is AlignPad }), w.count > 2, let l = p.accessibilityChildren(), let c = l[Int(w[2])! * 3 + Int(w[1])!] as? Part { _ = c.accessibilityPerformPress() } else { log += "NO PAD\n" }
    case "openlist": 
      func said(_ m: MenuEntry) -> String { if m.kind == .separator { return "|" }; let tick = m.checked ? "✓" : "", off = m.enabled ? "" : " (off)"; return tick + m.title + off }
      var words = "none"; if let v = Popup.current?.contentView { let rows: [MenuRows] = all(v).compactMap { $0 as? MenuRows }; words = rows.flatMap(\.entries).map(said).joined(separator: ", ") }
      log += "   list: \(words)\n"
    case "flowmake":    // flowmake Row 1 12 8,8,8,8 0 0 [auto|wrap|instance] : a frame of three boxes at a place, 0 free, 1 across, 2 down, 3 grid, with a gap and padding (left, top, right, bottom)
      guard w.count > 6, let page = editor.canvas.page, let way = Int(w[2]), let x = Double(w[5]), let y = Double(w[6]) else { log += "NOT FOUND\n"; break }; let pads = w[4].split(separator: ",").map { CGFloat(Double($0) ?? 0) }
      editor.act { g in let s = g.scene; return (try s.recorded { let f = try s.create("FRAME", name: w[1], in: page, frame: CGRect(x: x, y: y, width: 200, height: 100))
        for i in 0..<3 { _ = try s.create("ROUNDED_RECTANGLE", name: "Box \(i + 1)", in: f, frame: CGRect(x: way == 2 ? 10 : 10 + 50 * Double(i), y: way == 2 ? 10 + 30 * Double(i) : 10, width: 40, height: 20)) }
        if way > 0 { _ = try s.change([(f, [.flow(.start)])]); if way == 3 { _ = try s.change([(f, [.flow(.grid)])]) } else { _ = try s.change([(f, [.flow(.direction(way)), .flow(.gap(CGFloat(Double(w[3]) ?? 0)))])]) }; _ = try s.change([(f, [.flow(.pads(pads))])]) }
        if w.contains("auto") { _ = try s.change([(f, [.flow(.size(way - 1, .fixed)), .flow(.between(true))])]) }; if w.contains("wrap") { _ = try s.change([(f, [.flow(.wrap(true))])]) }
        if w.contains("nested") { let m = try s.makeComponent([f]).1, out = try s.create("FRAME", name: "Outer", in: page, frame: CGRect(x: x, y: y + 200, width: 280, height: 180)), h = try s.create("FRAME", name: "Holder", in: out, frame: CGRect(x: 10, y: 10, width: 240, height: 150)); _ = try s.placeCopy(of: m.index, in: h, at: CGPoint(x: x + 130, y: y + 280)) }
        if w.contains("instance") { let m = try s.makeComponent([f]).1; _ = try s.placeCopy(of: m.index, in: page, at: CGPoint(x: x, y: y + 200)) } }, nil) }
    case "pickwhere": editor.pick(editor.kids(editor.canvas.page).filter { $0.p.type == rest })     // pickwhere INSTANCE
    case "pickkids": if let n = editor.canvas.selected { editor.pick(n.children) }
    case "padpress", "paddrag":     // padpress 1 alt : a click on the room at that side (left, top, right, bottom), away from its bar. paddrag 1 60 40 alt : a drag from there. With "bar" on the bar itself
      guard let n = editor.canvas.selected, w.count > 1, let i = Int(w[1]) else { log += "NOT FOUND\n"; break }; let c = editor.canvas, r = c.screen(n.pageFrame), q = n.pads[i] * c.zoom, along = w.contains("bar") ? 0.5 : 0.2
      let p = c.convert([NSPoint(x: r.minX + q / 2, y: r.minY + r.height * along), NSPoint(x: r.minX + r.width * along, y: r.minY + q / 2), NSPoint(x: r.maxX - q / 2, y: r.minY + r.height * along), NSPoint(x: r.minX + r.width * along, y: r.maxY - q / 2)][i], to: nil), f = flags(w)
      mouse(.mouseMoved, p, f); mouse(.leftMouseDown, p, f)
      if w[0] == "paddrag", w.count > 3, let x = Double(w[2]), let y = Double(w[3]) { let e = NSPoint(x: p.x + x, y: p.y - y); for k in 1...8 { mouse(.leftMouseDragged, NSPoint(x: p.x + (e.x - p.x) * CGFloat(k) / 8, y: p.y + (e.y - p.y) * CGFloat(k) / 8), f) }; mouse(.leftMouseUp, e, f) } else { mouse(.leftMouseUp, p, f) }
    case "barsee": let h = editor.hands.handles; log += "   bars: \(h.isHidden ? "none" : "there"), typing \(h.subviews.compactMap { $0 as? Field }.first?.value ?? "no")\n"
    case "assetmake":   // components in sections, frames and with a / in their name, on two pages
      editor.act { g in let s = g.scene; return (try s.recorded { guard let p = s.shown else { return }
        func part(_ n: String, _ q: Node, _ x: CGFloat) throws { let f = try s.create("FRAME", name: n, in: q, frame: CGRect(x: x, y: 10, width: 40, height: 40)); _ = try s.change([(f, [.fill([0.2, 0.5, 0.9])])]); _ = try s.makeComponent([f]) }
        let z = try s.create("SECTION", name: "Zebra", in: p, frame: CGRect(x: -300, y: -200, width: 300, height: 200)), b = try s.create("FRAME", name: "Buttons", in: z, frame: CGRect(x: 10, y: 10, width: 200, height: 100)); try part("Button/Primary", b, 10); try part("Button/Second", b, 60)
        let a = try s.create("SECTION", name: "Alpha", in: p, frame: CGRect(x: 50, y: -200, width: 200, height: 200)); try part("Home", a, 10); try part("Loose", p, 400) }, nil) }
    case "listsays", "listpress":     // listsays Assets : the rows of that list. listpress Assets = Buttons [cmd] : a click on a row. Lists of small windows count too
      let q = rest.components(separatedBy: " = "), all = ([Popup.current, PaintWindow.current, editor.window] as [NSWindow?]).compactMap { $0?.contentView }.flatMap(all).compactMap { $0 as? QuickList }
      guard let l = all.first(where: { $0.name == q[0] }), let v = l.window else { log += "NO LIST \(q[0]) in \(all.map(\.name))\n"; break }; let rows = l.kinds.indices.map(l.make)
      if w[0] == "listsays" { log += "   \(q[0]): " + rows.map { ($0.icon == "chevron.down" ? "v " : $0.icon == "chevron.right" ? "> " : "") + $0.title + ($0.detail.isEmpty ? "" : " (\($0.detail))") + ($0.swatch == nil ? "" : $0.round ? " round" : " square") }.joined(separator: " | ") + "\n"; break }
      guard q.count > 1, let i = rows.firstIndex(where: { $0.title.trimmingCharacters(in: .whitespaces) == q[1] }) else { log += "NO ROW \(rest)\n"; break }; l.scrollToVisible(l.rect(i)); let r = l.rect(i), at = l.convert(NSPoint(x: r.midX, y: r.midY), to: nil)
      for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] { if let e = NSEvent.mouseEvent(with: t, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: v.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { if t == .leftMouseDown { NSApp.postEvent(NSEvent.mouseEvent(with: .leftMouseUp, location: at, modifierFlags: [], timestamp: e.timestamp, windowNumber: v.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!, atStart: false); l.mouseDown(with: e) } else { l.mouseUp(with: e) } } }
    case "tagsay": let l = editor.layers; log += "   rows: " + (0..<l.numberOfRows).compactMap { r in (l.item(atRow: r) as? Node).map { n in let t = l.view(atColumn: 0, row: r, makeIfNecessary: true)?.subviews.compactMap { $0 as? ModeTag }.first; return "\(n.p.name ?? "")" + (t?.isHidden == false ? " [\(t!.told.replacingOccurrences(of: "\n", with: "; "))] \(Int(t!.frame.width)) wide" : "") } }.joined(separator: " | ") + "\n"
    case "varbox":      // where the variables window stands. varbox drag 300 20 60 40 : a drag from that place in it
      guard let v = editor.modes.list else { log += "   variables: closed\n"; break }; let n = w.dropFirst(2).compactMap(Double.init)
      if w.count > 5, n.count == 4 { let a = v.convert(NSPoint(x: n[0] < 0 ? v.bounds.width + n[0] : n[0], y: n[1] < 0 ? v.bounds.height + n[1] : n[1]), to: nil), at = editor.window.windowNumber, up = NSPoint(x: a.x + n[2], y: a.y - n[3])
        func e(_ t: NSEvent.EventType, _ p: NSPoint) -> NSEvent { NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: at, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)! }
        for k in 1...4 { NSApp.postEvent(e(.leftMouseDragged, NSPoint(x: a.x + (up.x - a.x) * CGFloat(k) / 4, y: a.y + (up.y - a.y) * CGFloat(k) / 4)), atStart: false) }; NSApp.postEvent(e(.leftMouseUp, up), atStart: false); editor.window.contentView?.hitTest(a)?.mouseDown(with: e(.leftMouseDown, a)) }
      log += "   variables: \(v.isWide ? "whole window" : "window") at \(Int(v.frame.minX)),\(Int(v.frame.minY)) \(Int(v.frame.width))×\(Int(v.frame.height)) of \(Int(v.superview?.bounds.width ?? 0))×\(Int(v.superview?.bounds.height ?? 0))\n"
    case "pref": if w.count > 2 { Share.store.set(w[2] == "1", forKey: w[1]) }     // pref libraryTiles 1
    case "tagover":     // the pointer comes to the first tag in the layers list
      if let t = (0..<editor.layers.numberOfRows).lazy.compactMap({ self.editor.layers.view(atColumn: 0, row: $0, makeIfNecessary: false)?.subviews.compactMap { $0 as? ModeTag }.first }).first(where: { !$0.isHidden }), let e = NSEvent.enterExitEvent(with: .mouseEntered, location: t.convert(.zero, to: nil), modifierFlags: [], timestamp: 0, windowNumber: editor.window.windowNumber, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil) {
        log += "   areas \(t.trackingAreas.count) on \(Int(t.frame.width))×\(Int(t.frame.height))\n"; t.mouseEntered(with: e) } else { log += "NO TAG\n" }
    case "orderdrag":     // orderdrag 0 1 : drags a row of the small window with collections behind another one
      guard let c = Popup.current?.contentView, let l = all(c).compactMap({ $0 as? QuickList }).first, let v = l.window, w.count > 2, let a = Int(w[1]), let b = Int(w[2]) else { log += "NO LIST\n"; break }
      func e(_ t: NSEvent.EventType, _ y: CGFloat) -> NSEvent { NSEvent.mouseEvent(with: t, location: l.convert(NSPoint(x: 60, y: y), to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: v.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)! }
      let y = l.rect(a).midY, to = l.rect(b).maxY - 4; for k in 1...5 { NSApp.postEvent(e(.leftMouseDragged, y + (to - y) * CGFloat(k) / 5), atStart: false) }; NSApp.postEvent(e(.leftMouseUp, to), atStart: false); l.mouseDown(with: e(.leftMouseDown, y))
    case "setmenu": if let v = editor.modes.list, let i = Int(rest) { v.setList.toolRun(i) }     // the menu of a collection by its row
    case "varcell":     // varcell 1 0 : what a value says. varcell 1 0 cut : a click on the picture at its end. varcell 1 0 menu : its menu
      guard let v = editor.modes.list, w.count > 2, let i = Int(w[1]), let k = Int(w[2]) else { log += "NOT FOUND\n"; break }; let t = v.table; log += "   \(t.rows[i].title): \(t.cell(t.rows[i], k).text)\(t.cell(t.rows[i], k).link ? ", an alias" : "") can detach \(t.canDetach(i, k))\n"
      if w.last == "menu" { log += "   menu: " + v.menu(i, k).map { $0.kind == .separator ? "|" : $0.title }.joined(separator: ", ") + "\n" }
      if w.last == "right" { let r = t.column(k), p = t.convert(NSPoint(x: r.midX, y: CGFloat(i) * VariableTable.tall + 20), to: nil); mouse(.rightMouseDown, p, []) }
      if w.last == "cut" || w.last == "point" { let r = t.cutter(i, k), p = t.convert(NSPoint(x: r.midX, y: r.midY), to: nil); mouse(.mouseMoved, p, []); if w.last == "cut" { mouse(.leftMouseDown, p, []); mouse(.leftMouseUp, p, []) } }
    default: return false }
    return true }
}
