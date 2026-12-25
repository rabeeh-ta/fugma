import AppKit
import FigCodec

/// Test commands for menus that show on the canvas what a choice would do, and for the numbers of effects.
extension Driver {
  private func menu() -> MenuRows? { func find(_ v: NSView) -> MenuRows? { v as? MenuRows ?? v.subviews.lazy.compactMap(find).first }; return Popup.current?.contentView.flatMap(find) }
  private func event(_ t: NSEvent.EventType, _ v: MenuRows, _ i: Int) -> NSEvent? { let r = v.rect(i); return NSEvent.mouseEvent(with: t, location: v.convert(NSPoint(x: r.midX, y: r.midY), to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: v.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) }
  /// Everything that would be written now, in a few letters. The same for the same changes.
  private func fingerprint() -> String { editor.engine.map { g in g.sync { g.scene.fingerprint() } } ?? "-" }
  func triesLine(_ w: [String], _ line: String) -> Double {
    let rest = w.dropFirst().joined(separator: " ")
    switch w[0] {
    case "menuover", "menupick":     // menuover Multiply : the pointer rests on that entry of the open list. menupick Multiply : clicks it
      guard let m = menu(), let i = m.entries.firstIndex(where: { $0.title == rest }) else { log += "NO ENTRY \(rest) in \(menu()?.entries.map(\.title) ?? [])\n"; return 0.02 }
      m.scrollToVisible(m.rect(i)); if let e = event(.mouseMoved, m, i) { m.mouseMoved(with: e) }; if w[0] == "menupick" { if let e = event(.leftMouseDown, m, i) { m.mouseDown(with: e) }; if let e = event(.leftMouseUp, m, i) { m.mouseUp(with: e) } }; return 0.4
    case "menuleave": if let m = menu(), let e = event(.mouseMoved, m, 0) { m.mouseExited(with: e) }; return 0.4     // the pointer leaves the open list
    case "menuall":     // the pointer rests on every entry, one after the other
      guard let m = menu() else { log += "NO MENU\n"; return 0.02 }; let l = m.entries.indices.filter { m.entries[$0].usable }, can = l.filter { m.entries[$0].tries != nil }.count; log += "menu: \(l.count) entries, \(can) show on the canvas\n"
      for (k, i) in l.enumerated() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2 * Double(k)) { [weak self] in if let e = self?.event(.mouseMoved, m, i) { m.mouseMoved(with: e) } } }; return 0.2 * Double(l.count) + 0.3
    case "filemark": log += "file \(rest): \(fingerprint()), undo \(editor.undo.canUndo ? editor.undo.undoMenuItemTitle : "none"), trying \(editor.hands.isTrying || editor.trial != nil)\n"; return 0.02
    default:     // fx : the effects of the selected layers
      for n in editor.canvas.selection { log += "   \(n.p.name ?? "") blend \(n.p.blend ?? 0) effects: " + (n.p.effects ?? []).map { e in "\(EffectChange.names[e.type] ?? "?") \(Blend.name(e.blend)) x \(e.offset.x) y \(e.offset.y) blur \(e.radius) spread \(e.spread)" + (e.extra.map { " size \($0.grain.x) x \($0.grain.y)" } ?? "") + ((e.vars ?? []).isEmpty ? "" : " follows \(e.vars!.map(\.0))") }.joined(separator: "; ") + "\n" }; return 0.02 }
  }
}
