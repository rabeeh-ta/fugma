import AppKit
import FigCodec

/// Test commands for the rows of properties, their windows and the Instance menu. They press where the thing is, as a mouse would.
extension Driver {
  private func all<T: NSView>(_ v: NSView) -> [T] { (v as? T).map { [$0] } ?? [] + v.subviews.flatMap { all($0) as [T] } }
  private var roots: [NSView] { [Popup.current?.contentView, SideWindow.current?.contentView, editor.root].compactMap { $0 } }
  private func spot(_ v: NSView, _ x: CGFloat = 60) -> NSPoint { v.scrollToVisible(v.bounds); let p = v.convert(NSPoint(x: min(x, v.bounds.width - 4), y: v.bounds.midY), to: nil); return editor.window.convertPoint(fromScreen: v.window!.convertPoint(toScreen: p)) }
  /// Returns false for a line it does not know.
  func properties(_ w: [String], _ line: String) -> Bool {
    switch w[0] {
    case "prop":     // prop list | prop click|double|right|over|gear Name | prop drag Name = 2 (rows down) | prop key delete
      let rows: [PropertyRow] = roots.flatMap { all($0) as [PropertyRow] }, rest = w.dropFirst(2).joined(separator: " "), parts = rest.components(separatedBy: " = ")
      if w[1] == "list" { log += "   rows: " + rows.map { "\($0.name)\($0.detail.isEmpty ? "" : " (\($0.detail))")\($0.focused ? "*" : "")" }.joined(separator: " | ") + "\n"; let l: [PropertyPill] = roots.flatMap { all($0) as [PropertyPill] }; if !l.isEmpty { log += "   pills: " + l.compactMap { $0.toolTip }.joined(separator: " | ") + "\n" }; return true }
      if w[1] == "key" { if let r = rows.first(where: \.focused), let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: r.window!.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: Self.codes[w[2]]?.0 ?? 0) { r.keyDown(with: e) } else { log += "NOT FOUND a chosen row\n" }; return true }
      if w[1] == "type" { if let t = (SideWindow.current?.firstResponder ?? editor.window.firstResponder) as? NSTextView { t.insertText(rest, replacementRange: t.selectedRange()) } else { log += "NOT FOUND a field\n" }; return true }
      if w[1] == "note" { let l: [NoteField] = roots.flatMap { all($0) as [NoteField] }; if let f = l.first { f.commit(rest) } else { log += "NOT FOUND a note\n" }; return true }
      if w[1] == "glow" { let l: [PointedRow] = roots.flatMap { all($0) as [PointedRow] }; if let i = Int(w[2]), l.indices.contains(i), let e = NSEvent.enterExitEvent(with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil) { l[i].mouseEntered(with: e); log += "   lights up \(editor.propertyGlow?.count ?? 0)\n" } else { log += "NOT FOUND a row, \(l.count) there\n" }; return true }
      if w[1] == "enter" { if let t = [SideWindow.current?.firstResponder, editor.window.firstResponder].lazy.compactMap({ $0 as? NSTextView }).first { t.doCommand(by: #selector(NSResponder.insertNewline(_:))) }; return true }
      guard let r = rows.first(where: { $0.name == parts[0] }) else { log += "NOT FOUND property \(parts[0])\n"; return true }; let p = spot(r)
      switch w[1] { case "click": mouse(.leftMouseDown, p, []); mouse(.leftMouseUp, p, []); case "double": for n in 1...2 { mouse(.leftMouseDown, p, [], n); mouse(.leftMouseUp, p, [], n) }; case "right": mouse(.rightMouseDown, p, []); case "over": r.hovering = true
      case "gear": let q = spot(r, 10_000); r.hovering = true; mouse(.leftMouseDown, NSPoint(x: q.x - 8, y: q.y), []); mouse(.leftMouseUp, NSPoint(x: q.x - 8, y: q.y), [])
      case "slide": let q = spot(r, 6), d = (Double(parts.last ?? "") ?? 0) * 32, y = d + (d > 0 ? 4 : -4); mouse(.leftMouseDown, q, []); for i in 1...8 { mouse(.leftMouseDragged, NSPoint(x: q.x, y: q.y - y * Double(i) / 8), []) }; mouse(.leftMouseUp, NSPoint(x: q.x, y: q.y - y), [])
      case "drag": let d = (Double(parts.last ?? "") ?? 0) * 32, y = d + (d > 0 ? 4 : -4); mouse(.leftMouseDown, p, []); for i in 1...8 { mouse(.leftMouseDragged, NSPoint(x: p.x, y: p.y - y * Double(i) / 8), []) }; if !w.contains("hold") { mouse(.leftMouseUp, NSPoint(x: p.x, y: p.y - y), []) }
      default: return false }
    case "pill": let l: [PropertyPill] = roots.flatMap { all($0) as [PropertyPill] }; if let v = l.first { let p = spot(v, 40); mouse(.leftMouseDown, p, []); mouse(.leftMouseUp, p, []) } else { log += "NOT FOUND pill\n" }
    case "parts":     // parts list | parts search Words | parts press Name | parts grid | parts name : opens it by the component's name
      if w[1] == "name" { let l: [PartName] = roots.flatMap { all($0) as [PartName] }; if let v = l.first { let p = spot(v, 30); mouse(.leftMouseDown, p, []); mouse(.leftMouseUp, p, []) } else { log += "NOT FOUND component name\n" }; return true }
      let l: [PartPane] = roots.flatMap { all($0) as [PartPane] }; guard let v = l.first else { log += "NOT FOUND instance menu\n"; return true }; let rest = w.dropFirst(2).joined(separator: " ")
      switch w[1] { case "list": log += "   " + v.told.prefix(40).joined(separator: " | ") + "\n"; case "search": v.search(rest); case "press": if let p = v.place(of: rest) { let q = editor.window.convertPoint(fromScreen: v.window!.convertPoint(toScreen: p)); mouse(.mouseMoved, q, []); mouse(.leftMouseDown, q, []); mouse(.leftMouseUp, q, []) } else { log += "NOT FOUND \(rest)\n" }; case "grid": v.turnLook(); default: return false }
    default: return false }
    return true }
}
