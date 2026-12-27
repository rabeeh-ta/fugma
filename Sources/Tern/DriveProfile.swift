import AppKit
import FigCodec

extension Driver {
  /// profile : what the file and the app say. profile menu | ask p3|srgb | way 0|1 | go | assign p3|srgb | convert p3|srgb | settings | prefer p3|srgb | press words | choose list=item. profilegrid : a few strong colors to look at.
  func profileLine(_ w: [String]) -> Double {
    let e = editor; func say(_ s: String) { log += "   " + s + "\n" }; let p: ColorProfile = w.last == "p3" ? .p3 : .srgb
    if w[0] == "profilegrid" { let l: [[CGFloat]] = [[1, 0, 0], [0, 1, 0], [0, 0, 1], [1, 0.5, 0.1], [0.1, 0.8, 0.5], [0.5, 0.5, 0.5]]
      e.act { g in let s = try g.scene.recorded { for (i, c) in l.enumerated() { let n = try g.scene.create("ROUNDED_RECTANGLE", name: "Color \(i + 1)", in: e.canvas.page!, frame: CGRect(x: CGFloat(i % 3) * 100, y: CGFloat(i / 3) * 100, width: 90, height: 90)); _ = try g.scene.change([(n, [.fill(c)])]) } }; return (s, nil) }; return 0.4 }
    switch w.dropFirst().first {
    case "menu": say(e.browser.editor.profileEntries().map { ($0.checked ? "✓ " : "") + $0.title + ($0.enabled ? "" : " (off)") }.joined(separator: " | "))
    case "ask": e.profileWindow(to: p)
    case "page": e.newPage(); return 0.6
    case "way": if let s = sheet { s.ways.rows[Int(w.last!) ?? 0].picked(); say("button \(s.go.title), chosen \(s.ways.index)") }
    case "go": sheet?.start(); return 1.2
    case "assign", "convert": e.change(profile: p, keepsLook: w[1] == "convert"); return 1.2
    case "settings": e.profileSettings()
    case "press", "choose": // profile press Export settings : the button that says so. profile choose Color profile=sRGB : an item of a list
      let q = w.dropFirst(2).joined(separator: " ").split(separator: "=").map(String.init); func all(_ v: NSView) -> [Control] { ((v as? Control).map { [$0] } ?? []) + v.subviews.flatMap(all) }
      let l = ([SideWindow.current, Popup.current, e.window] as [NSWindow?]).compactMap { $0?.contentView }.flatMap(all).filter { ($0.toolTip ?? "").hasPrefix(q[0]) || $0.accessibilityLabel() == q[0] }; guard let c = l.first else { say("nothing says \(q[0])"); return 0.1 }
      if q.count > 1, let d = c as? Dropdown { say("list: " + d.items.joined(separator: " | ") + ", now \(d.items.indices.contains(d.index) ? d.items[d.index] : "none")"); if let i = d.items.firstIndex(of: q[1]) { d.index = i; d.pick(i) } } else { _ = c.accessibilityPerformPress() }
    case "prefer": Prefs.profile = p; Desk.editors.forEach { $0.lookAtProfile() }
    default:
      let g = e.engine, own: String = g?.sync { g!.scene.ownProfile?.title ?? "says nothing" } ?? "none"
      let fills: [String] = e.canvas.page?.children.prefix(8).compactMap { $0.p.fills?.first.map { ColourCode.hex($0.color) } } ?? []
      let tiles: [String] = (e.canvas.keep()?.tiles.values).map { $0.compactMap { ($0 as? IOSurface).map { TileSurface.profile($0).title } } } ?? []
      let exports: [String] = e.canvas.selected.map { n in g?.sync { g!.scene.exports(n).map { "\($0.format.rawValue) \($0.profile)" } } ?? [] } ?? []
      var s = "file \(own), window \(e.profile.title), new files \(ColorProfile.preferred.title), fills " + fills.joined(separator: " ")
      s += ", tiles " + Set(tiles).sorted().joined(separator: " and "); s += ", undo \(e.undo.undoActionName), exports \(exports)"; say(s) }
    return 0.4 }
  private var sheet: ProfileSheet? { func find(_ v: NSView) -> ProfileSheet? { (v as? ProfileSheet) ?? v.subviews.lazy.compactMap(find).first }; return Popup.current?.contentView.flatMap(find) }
}
