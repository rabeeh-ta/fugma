import AppKit
import FigCodec

extension Driver {
  /// finding open | replace | words x | with x | kinds text frame … | page | file | case | whole | row n [cmd] [shift] | next | prev | key n [shift] | hover n | one | everything | say | menu | close
  func findingLine(_ w: [String], _ line: String) {
    let e = editor, rest = w.count > 1 ? String(line.dropFirst(9 + w[1].count)) : ""; if w[1] == "open" { e.browser.searchFile(); return }; if w[1] == "replace" { e.findAndReplace(); return }
    guard let v = e.seeking else { log += "   no search\n"; return }; let l = v.box.list
    switch w[1] {
    case "words": v.find.value = rest; v.find.typed?(rest)
    case "with": v.with.value = rest; v.with.typed?(rest)
    case "kinds": v.ask.kinds = Set(w.dropFirst(2).compactMap(LayerKind.init(rawValue:))); v.search()
    case "page", "file": v.scope.index = w[1] == "page" ? 0 : 1; v.scope.pick(v.scope.index)
    case "case": v.ask.exact.toggle(); v.search()
    case "whole": v.ask.whole.toggle(); v.search()
    case "row": let i = Int(w[2])!, at = l.convert(NSPoint(x: 60, y: l.rect(i).midY), to: nil); l.show(i)
      if let m = NSEvent.mouseEvent(with: .leftMouseDown, location: at, modifierFlags: NSEvent.ModifierFlags((w.contains("cmd") ? [.command] : []) + (w.contains("shift") ? [.shift] : [])), timestamp: 0, windowNumber: e.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { l.mouseDown(with: m); l.mouseUp(with: m) }
    case "next": v.step(1)
    case "prev": v.step(-1)
    case "hover": l.hot = Int(w[2])!
    case "one": v.replace(all: false)
    case "everything": v.replace(all: true)
    case "menu": log += "   " + v.entries().map { $0.kind == .separator ? "--" : ($0.checked ? "✓ " : "") + $0.title }.joined(separator: ", ") + "\n"
    case "say": log += "   \(v.isHidden ? "hidden, " : "")\(v.count.stringValue)\(v.lost.stringValue.isEmpty ? "" : " (" + v.lost.stringValue + ")") | " + (l.kinds.isEmpty ? l.empty : l.kinds.indices.prefix(12).map { i in let r = l.make(i); return (l.kinds[i] == .header ? "# " : r.checked ? "* " : "") + r.title.prefix(28) + (r.detail.isEmpty ? "" : " <\(r.detail)>") }.joined(separator: "; ")) + " | page \(e.pageIndex), picked \(e.picked.map { $0.p.name ?? "" }), hover \(e.canvas.hovered?.p.name ?? "-"), one \(v.one.isEnabled) all \(v.all.isEnabled)\n"
    case "close": v.close()
    default: log += "?? \(line)\n" }
  }
}
