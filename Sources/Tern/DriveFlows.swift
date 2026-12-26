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
    return "\(n.p.name ?? "?"): " + ["free", "across", "down", "grid"][min(n.p.stack ?? 0, 3)] + (a?.wrap == true ? " wrapped" : "") + " gap \(n.spreads ? "Auto" : n.isGrid ? "\(t(n.gridGaps.column)) \(t(n.gridGaps.row))" : t(n.p.gap ?? 0))" + (a?.wrap == true ? " lines \(a?.spread == 1 ? "Auto" : t(n.rowGap))" : "")
      + " pads \(n.pads.map(t).joined(separator: " ")) at \(a?.alignMain ?? 0),\(a?.alignCross ?? 0) size \(t(z.width))×\(t(z.height)) \(w[n.sizing(0)]!) \(w[n.sizing(1)]!) limits \(l[0]) \(l[1]) line \(a?.borders == true) order \(a?.reversed == true) place \(t(n.framed.tx)),\(t(n.framed.ty)) alone \(n.p.absolute == true)" }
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
    case "clickon": let (s, f) = named(rest); if let c = control(s) { press(c, NSPoint(x: c.bounds.midX, y: c.bounds.midY), f) } else { log += "NOT FOUND \(s)\n" }
    case "arrowon": if let c = control(rest) { c.hovering = true; press(c, NSPoint(x: c.bounds.maxX - 11, y: c.bounds.midY), []) } else { log += "NOT FOUND \(rest)\n" }
    case "hoveron": if let c = control(rest) { let q = c.convert(NSPoint(x: c.bounds.midX, y: c.bounds.midY), to: nil); mouse(.mouseMoved, q, []); c.hovering = true } else { log += "NOT FOUND \(rest)\n" }
    case "clickpart":   // clickpart Vertical : that part of a row of choices
      if let (v, i) = panel.lazy.compactMap({ v -> (Segmented, Int)? in guard let s = v as? Segmented, let i = s.items.firstIndex(where: { $0.help == rest }) else { return nil }; return (s, i) }).first { press(v, NSPoint(x: v.bounds.width * (CGFloat(i) + 0.5) / CGFloat(v.items.count), y: v.bounds.midY), []) } else { log += "NOT FOUND \(rest)\n" }
    case "padcell":     // padcell 2 0 : the place at the right in the first row
      // A hidden window gives the pad no presses of its own, so its cell is pressed.
      if let p = panel.first(where: { $0 is AlignPad }), w.count > 2, let l = p.accessibilityChildren(), let c = l[Int(w[2])! * 3 + Int(w[1])!] as? Part { _ = c.accessibilityPerformPress() } else { log += "NO PAD\n" }
    case "openlist": log += "   list: " + (Popup.current?.contentView.map { v in all(v).compactMap { $0 as? MenuRows }.flatMap(\.entries).map { $0.kind == .separator ? "|" : ($0.checked ? "✓" : "") + $0.title + ($0.enabled ? "" : " (off)") }.joined(separator: ", ") } ?? "none") + "\n"
    case "flowmake":    // flowmake Row 1 12 8,8,8,8 0 0 [auto|wrap|instance] : a frame of three boxes at a place, 0 free, 1 across, 2 down, 3 grid, with a gap and padding (left, top, right, bottom)
      guard w.count > 6, let page = editor.canvas.page, let way = Int(w[2]), let x = Double(w[5]), let y = Double(w[6]) else { log += "NOT FOUND\n"; break }; let pads = w[4].split(separator: ",").map { CGFloat(Double($0) ?? 0) }
      editor.act { g in let s = g.scene; return (try s.recorded { let f = try s.create("FRAME", name: w[1], in: page, frame: CGRect(x: x, y: y, width: 200, height: 100))
        for i in 0..<3 { _ = try s.create("ROUNDED_RECTANGLE", name: "Box \(i + 1)", in: f, frame: CGRect(x: way == 2 ? 10 : 10 + 50 * Double(i), y: way == 2 ? 10 + 30 * Double(i) : 10, width: 40, height: 20)) }
        if way > 0 { _ = try s.change([(f, [.flow(.start)])]); if way == 3 { _ = try s.change([(f, [.flow(.grid)])]) } else { _ = try s.change([(f, [.flow(.direction(way)), .flow(.gap(CGFloat(Double(w[3]) ?? 0)))])]) }; _ = try s.change([(f, [.flow(.pads(pads))])]) }
        if w.contains("auto") { _ = try s.change([(f, [.flow(.size(way - 1, .fixed)), .flow(.between(true))])]) }; if w.contains("wrap") { _ = try s.change([(f, [.flow(.wrap(true))])]) }
        if w.contains("instance") { let m = try s.makeComponent([f]).1; _ = try s.placeCopy(of: m.index, in: page, at: CGPoint(x: x, y: y + 200)) } }, nil) }
    case "pickwhere": editor.pick(editor.kids(editor.canvas.page).filter { $0.p.type == rest })     // pickwhere INSTANCE
    case "pickkids": if let n = editor.canvas.selected { editor.pick(n.children) }
    case "padpress", "paddrag":     // padpress 1 alt : a click on the room at that side (left, top, right, bottom), away from its bar. paddrag 1 60 40 alt : a drag from there. With "bar" on the bar itself
      guard let n = editor.canvas.selected, w.count > 1, let i = Int(w[1]) else { log += "NOT FOUND\n"; break }; let c = editor.canvas, r = c.screen(n.pageFrame), q = n.pads[i] * c.zoom, along = w.contains("bar") ? 0.5 : 0.2
      let p = c.convert([NSPoint(x: r.minX + q / 2, y: r.minY + r.height * along), NSPoint(x: r.minX + r.width * along, y: r.minY + q / 2), NSPoint(x: r.maxX - q / 2, y: r.minY + r.height * along), NSPoint(x: r.minX + r.width * along, y: r.maxY - q / 2)][i], to: nil), f = flags(w)
      mouse(.mouseMoved, p, f); mouse(.leftMouseDown, p, f)
      if w[0] == "paddrag", w.count > 3, let x = Double(w[2]), let y = Double(w[3]) { let e = NSPoint(x: p.x + x, y: p.y - y); for k in 1...8 { mouse(.leftMouseDragged, NSPoint(x: p.x + (e.x - p.x) * CGFloat(k) / 8, y: p.y + (e.y - p.y) * CGFloat(k) / 8), f) }; mouse(.leftMouseUp, e, f) } else { mouse(.leftMouseUp, p, f) }
    case "barsee": let h = editor.hands.handles; log += "   bars: \(h.isHidden ? "none" : "there"), typing \(h.subviews.compactMap { $0 as? Field }.first?.value ?? "no")\n"
    default: return false }
    return true }
}
