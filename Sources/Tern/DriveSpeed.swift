import AppKit
import FigCodec

/// Test commands that time one action at a time, for the main thread only.
///   speed <times> <action> [number]   does it that many times and says how long each part took: the action itself, laying out
///                                     and drawing what it changed, and the longest piece of work that followed by itself
/// The first time is shown apart, since it often loads something the later ones use again.
extension Driver {
  /// Lays out and draws what is waiting, as the system does before each frame. A hidden window is never drawn by itself.
  private func paintNow() {
    guard let v = editor.window.contentView else { return }; v.layoutSubtreeIfNeeded()
    func go(_ l: CALayer) { if l.isHidden { return }; l.displayIfNeeded(); l.sublayers?.forEach(go) }; if let l = v.layer { go(l) }
  }
  /// Layers of the page that are read already, spread evenly.
  private func some(_ most: Int) -> [Node] {
    var out: [Node] = []; func go(_ n: Node) { guard out.count < 40000, n.p.visible != false else { return }; if n !== editor.canvas.page, n.p.size != nil { out.append(n) }; (n.ready ?? []).forEach(go) }
    editor.canvas.page.map(go); let k = max(out.count / max(most, 1), 1); return stride(from: 0, to: out.count, by: k).map { out[$0] } }
  /// The work of one action, or nil if there is no such action.
  private func deed(_ w: [String], _ i: Int, _ l: [Node]) -> (() -> Void)? {
    let e = editor, c = e.canvas, b = e.browser, v = c.bounds, amount = w.count > 3 ? Double(w[3]) ?? 0 : 0
    switch w[2] {
    case "pick": return { guard !l.isEmpty else { return }; c.selected = l[i % l.count]; c.onSelect(c.selected) }
    case "none": return { c.selected = nil; c.onSelect(nil) }
    case "all": return { if i % 2 == 0 { c.selected = nil; e.selectAll(nil) } else { c.selected = nil; c.onSelect(nil) } }
    case "several": return { let k = Int(amount), at = i * 7 % max(l.count - k, 1); c.select(Array(l[at..<min(at + k, l.count)])); c.onSelect(c.selected) }
    case "fold": // opens and closes the longest list on the page
      guard let n = l.max(by: { ($0.ready?.count ?? 0) < ($1.ready?.count ?? 0) }) else { return {} }
      return { if e.layers.isItemExpanded(n) { e.layers.collapseItem(n) } else { e.reveal(n); e.layers.expandItem(n) } }
    case "rows": return { let k = e.layers.numberOfRows; if k > 0 { e.layers.scrollRowToVisible(i * 37 % k) } }
    case "goto": return { b.goPage((e.pageIndex + 1) % max(e.pages.items.count, 1)) }
    case "tab": return { b.nextTab() }
    case "newpage": return { e.newPage() }
    case "mode": return { b.mode.index = i % 3; b.mode.pick(i % 3) }
    case "search": return { if i % 2 == 0 { b.searchFile() } else { Popup.current?.close() } }
    case "find": return { e.find(["a", "ab", "e", ""][i % 4]) }
    case "nudge": return { c.onNudge(i % 2 == 0 ? 1 : -1, 0) }
    case "undo": return { if i % 2 == 0 { e.undoEdit() } else { e.redoEdit() } }
    case "scroll": return { c.origin.y += amount / c.zoom; c.origin.x += amount * 0.3 / c.zoom; c.arrange() }
    case "zoom": return { c.setZoom(c.zoom * (i % 60 < 30 ? 1.04 : 1 / 1.04), at: CGPoint(x: v.midX, y: v.midY)) }
    case "hover": let p = CGPoint(x: c.origin.x + v.width * CGFloat(i * 37 % 100) / 100 / c.zoom, y: c.origin.y + v.height * CGFloat(i * 61 % 100) / 100 / c.zoom)
      return { let n = c.hit(p, deep: i % 2 == 0); if n !== c.hovered { c.hover(n) } }
    case "panels": return { b.togglePanels() }
    case "home": return { if i % 2 == 0 { b.goHome() } else { b.activate(0) } }
    case "settle": return { c.arrange() }
    default: return nil }
  }
  /// Seconds to wait afterwards, or nil when it is not this command.
  func speed(_ w: [String], _ line: String) -> Double? {
    guard w[0] == "speed", w.count > 2, let n = Int(w[1]) else { return viewing(w, line) }
    guard deed(w, 0, []) != nil else { return nil }
    let quick = ["scroll", "zoom", "hover"].contains(w[2]), l = some(quick ? 1 : 200); var act: [Double] = [], show: [Double] = [], after: [Double] = []; held = true
    func ms(_ f: () -> Void) -> Double { let t = CACurrentMediaTime(); f(); return (CACurrentMediaTime() - t) * 1000 }
    func text(_ a: [Double]) -> String { let s = a.dropFirst().sorted(); return String(format: "first %.2f, middle %.2f, 99%% %.2f, worst %.2f", a.first ?? 0, s.isEmpty ? 0 : s[s.count / 2], s.isEmpty ? 0 : s[min(s.count - 1, Int(Double(s.count) * 0.99))], s.last ?? 0) }
    func step(_ i: Int) {
      guard i < n, let f = deed(w, i, l) else { log += "   \(line): act \(text(act)) | show \(text(show)) | after \(text(after))\n"; held = false; return }
      act.append(ms(f)); show.append(ms(paintNow)); worst = 0; last = Date()
      func rest(_ k: Int) {
        if !quick, k < 400, k < 6 || Later.waiting || !(editor.complete || editor.browser.session == nil) || !editor.canvas.idle { DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { rest(k + 1) }; return }
        after.append(worst * 1000); paintNow(); DispatchQueue.main.async { step(i + 1) } }
      DispatchQueue.main.asyncAfter(deadline: .now() + (quick ? 0.008 : 0.02)) { rest(0) } }
    step(0); return 0.02
  }
}
