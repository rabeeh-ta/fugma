import AppKit
import FigCodec

/// Test commands for "Check designs":
///   check                         opens it for the selected layers, or reloads it
///   checks                        what it shows
///   checktab 1                    another tab
///   checkover 2 [value]           the pointer on the third line, or on its value; -1 takes it away
///   checkclick 2 [value] [cmd] [shift]
///   checkset contrast|strict|counts on|off      checkapply      checkreload      checkclose
extension Driver {
  func checking(_ w: [String]) -> Double? {
    if w[0] == "kindopen" { editor.kindMenu.open(); return 0.3 }     // the list at the head of the right panel
    guard w[0].hasPrefix("check") else { return nil }; let v = editor.checkWindow; func note() { log += "   " + words() + "\n" }
    func event(_ t: NSEvent.EventType, _ i: Int, _ value: Bool, _ f: NSEvent.ModifierFlags = []) -> NSEvent? {
      guard let l = v?.list else { return nil }; let r = i < 0 ? NSRect(x: -20, y: -20, width: 1, height: 1) : value ? l.value(i) : NSRect(x: 20, y: l.rect(i).minY, width: 60, height: l.rect(i).height), p = l.convert(NSPoint(x: r.midX, y: r.midY), to: nil)
      return NSEvent.mouseEvent(with: t, location: p, modifierFlags: f, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: editor.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) }
    switch w[0] {
    case "check": editor.checkDesigns(); return 0.6
    case "checks": note()
    case "checktab": v?.turn(to: DesignCheck.Tab(rawValue: Int(w[1])!) ?? .colors); note()
    case "checkover": if let i = Int(w[1]), let e = event(.mouseMoved, i, w.contains("value")) { v?.list.mouseMoved(with: e) }
    case "checkclick": if let i = Int(w[1]), let e = event(.leftMouseDown, i, w.contains("value"), [w.contains("cmd") ? .command : [], w.contains("shift") ? .shift : []]) { v?.list.mouseDown(with: e) }; note(); return 0.4
    case "checkset": let on = w[2] == "on"; if w[1] == "strict" { CheckWindow.strict = on; v?.look() } else if w[1] == "counts" { v?.settings().first { $0.title == "Show row counts" }?.run() } else { v?.contrast.isOn = on; v?.contrast.changed(on) }; return 0.6
    case "checkapply": v?.apply(); return 0.6
    case "checkreload": v?.reload(); return 0.6
    case "checkclose": v?.close()
    default: return nil }
    return 0.3 }
  private func words() -> String {
    guard let v = editor.checkWindow else { return "check designs: closed" }
    return "check designs: " + v.tabs.items.enumerated().map { ($0 == v.tabs.index ? "*" : "") + $1.title }.joined(separator: " ") + " | \(v.go.isHidden ? "no button" : "\(v.go.title)\(v.go.isEnabled ? "" : " off")") | trying \(editor.hands.isTrying)" + (v.list.lines.isEmpty ? " | \(v.list.empty)" : "") + v.list.lines.enumerated().map { i, l in
      switch l { case .head(let t, let k): return "\n     \(i) \(t) (\(k.count))"
      case .row(let r): return "\n     \(i) \(v.list.chosen.contains(r.key) ? "[x] " : "")\(r.now) x\(r.layers.count)" + (v.idea(r).map { " -> \($0.name)\($0.isMatch ? " match" : "")\($0.ratio.map { String(format: " %.2f", $0) } ?? "")" } ?? "") } }.joined() }
}
