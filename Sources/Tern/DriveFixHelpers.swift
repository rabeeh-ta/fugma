import AppKit
import FigCodec

/// Test commands for the time-savers. They say numbers, no names from the design:
///   pickfirst n            selects the first n layers beside the selected one, or all of the page's own
///   same fill|stroke|text|font|effect|component
///   colours                what the list in the panel shows, and how long gathering took
///   recolour n RRGGBB
///   renamer base|find|with|first text, renamer way 0|1, renamer down, renamer go
///   keepexports on|off, exportpage folder, contrast, wires
extension Driver {
  func helping(_ w: [String], _ line: String) -> Double? {
    let h = editor.helpers, c = editor.canvas; func rest(_ n: Int) -> String { w.dropFirst(n).joined(separator: " ") }
    switch w[0] {
    case "pickfirst": let l = editor.kids(c.selected?.parent).filter { $0.p.visible != false }; let t = CACurrentMediaTime(); h.pick(Array(l.prefix(Int(w[1]) ?? 1))); log += String(format: "   %d picked in %.1f ms\n", c.selection.count, (CACurrentMediaTime() - t) * 1000)
    case "same": if let a = Alike.allCases.first(where: { "\($0)" == w[1] }) { h.select(same: a); return 1.5 }
    case "picked": log += String(format: "   %d picked, %d in copies, same took %.0f ms\n", c.selection.count, c.selection.filter(\.insideInstance).count, h.times["same"] ?? -1)
    case "colours":
      let s = h.colours.survey, took = h.times["colours"] ?? -1; var l: [String] = []
      for k in s?.colours.prefix(8) ?? [] { l.append(ColorField.hex(NSColor(srgbRed: k.rgb[0], green: k.rgb[1], blue: k.rgb[2], alpha: 1)) + " x\(k.layers)") }
      log += "   \(s?.colours.count ?? -1) colours in \(s?.seen ?? 0) layers" + (s?.cut == true ? ", cut" : "") + String(format: ", %.0f ms: ", took) + l.joined(separator: ", ") + "\n"
    case "recolour": if let x = ColorField.parse(w[2]) { h.colours.change(Int(w[1])!, x); log += String(format: "   took %.0f ms\n", h.times["recolour"] ?? -1); NSApp.postEvent(NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0)!, atStart: false) }; return 1
    case "renamer":
      guard let r = editor.renaming else { log += "   no rename panel\n"; break }
      switch w[1] { case "base": r.base.value = rest(2); case "find": r.find.value = rest(2); case "with": r.with.value = rest(2); case "first": r.first.value = rest(2); case "way": r.way.index = Int(w[2]); r.way.pick(Int(w[2])!); case "down": r.order.index = 1
        case "go": log += "   \(r.note.stringValue)\n"; r.apply(); return 0.6
        default: break }; r.work(); log += "   \(r.note.stringValue), inside the window: \(editor.window.contentView!.bounds.contains(r.convert(r.bounds, to: nil)))\n"
    case "called": log += "   " + c.selection.map { $0.p.name ?? "" }.joined(separator: ", ") + "\n"      // only for designs made for tests
    case "keepexports": editor.shareOut.keep(w[1] == "on")
    case "exportpage": guard let p = c.page else { break }; let to = URL(fileURLWithPath: rest(1)); h.beside("exports", { g, pause in g.scene.exportable(on: p, pause) }) { [weak self] l in self?.log += "   \(l.count) layers with settings\n"; self?.editor.shareOut.run(l, to: to) }; return 2
    case "contrast": let r = editor.extra.arrangedSubviews.compactMap { ($0 as? Group)?.arrangedSubviews.compactMap { $0 as? ContrastRow }.first }.first; log += "   contrast: \(r?.accessibilityValue() as? String ?? "no row"), " + String(format: "%.0f ms\n", h.times["contrast"] ?? -1)
    case "wires": h.flipWires(); return 1
    default: return nil }
    return 0.3
  }
}
