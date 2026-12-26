import AppKit
import FigCodec

/// Test commands for the number fields of the right panel.
extension Driver {
  private func all<T: NSView>(_ v: NSView) -> [T] { ((v as? T).map { [$0] } ?? []) + v.subviews.flatMap { all($0) as [T] } }
  /// Every field in the panel and in the window beside it.
  private var shownFields: [Field] { let l: [Field] = (editor.root.map { all($0) } ?? []) + (SideWindow.current?.contentView.map { all($0) } ?? []); return l.filter { !$0.isHiddenOrHasHiddenAncestor } }
  private func named(_ s: String) -> Field? { shownFields.first { $0.toolTip == s || $0.toolTip?.hasPrefix(s) == true } }
  private func settlePanel() { for n in ["panel", "inspect", "code", "export"] { Later.now(n, of: editor) }; editor.settle(); editor.root?.layoutSubtreeIfNeeded() }
  /// nil when the command isn't one of these.
  func fieldLine(_ w: [String], _ line: String) -> Double? {
    let rest = w.dropFirst().joined(separator: " "), parts = rest.components(separatedBy: " = ")
    switch w[0] {
    case "enter2":       // enter2 Help text = 20 : typed into the field and left, as with Return
      guard let f = named(parts[0]), f.isEnabled else { log += "NOT FOUND field \(parts[0])\n"; return 0.1 }; f.enter(parts[1]); return 0.3
    case "dragfield":    // dragfield Help text = 12 [hold] : its label or, with Option, the field dragged so many steps, through the same code as the pointer
      guard let f = named(parts[0]), f.isEnabled else { log += "NOT FOUND field \(parts[0])\n"; return 0.1 }; let hold = parts[1].hasSuffix(" hold"); log += "   dragged from \(f.value) to \(f.drag(by: Double(parts[1].split(separator: " ")[0]) ?? 0, hold: hold) ?? "nothing, it can't be dragged")\n"; return 0.3
    case "mixed":        // mixed +2 : types this sum into every field that says Mixed, looks at each layer alone, and takes it back. FAIL where layers got one number
      let l = editor.picked, sum = rest.isEmpty ? "+2" : rest; guard l.count > 1 else { log += "NOT FOUND several layers\n"; return 0.1 }
      func look(_ h: String) -> [Double?] { defer { editor.pick(l); settlePanel() }; return l.map { n in editor.pick([n]); settlePanel(); return shownFields.first { $0.toolTip == h }.flatMap { $0.isMixed ? nil : FieldSum.evaluate($0.value) } } }
      let every = shownFields.filter { $0.numeric || $0.measure != nil }; log += "   number fields: " + every.map { "\($0.toolTip ?? "?") \($0.isMixed ? "Mixed" : $0.value.isEmpty ? "-" : $0.value)\($0.isEnabled ? "" : " off")\($0.isMixed && $0.each == nil ? " (takes no sums)" : "")" }.joined(separator: "; ") + "\n"
      let names = shownFields.filter { $0.isMixed && $0.isEnabled && ($0.numeric || $0.measure != nil) }.compactMap(\.toolTip); var bad = 0
      for h in names {
        let was = look(h); guard let f = shownFields.first(where: { $0.toolTip == h }) else { log += "FAIL \(h): the field is gone\n"; bad += 1; continue }
        let r = f.range, t = FieldSum.about(sum, mixed: true, share: f.numeric && f.suffix != "%") ?? sum, before = editor.revision; f.enter(sum); settlePanel(); let now = look(h), want = was.map { $0.map { min(max(FieldSum.evaluate(t, x: $0) ?? $0, r.lowerBound), r.upperBound) } }
        let good = Swift.zip(now, want).allSatisfy { a, b in b == nil || a != nil && abs(a! - b!) < 0.51 } && now.contains { $0 != nil }     // nil is Auto, which has no number to compare
        log += "\(good ? "   ok" : "FAIL") \(h): \(was.map { $0.map(Field.text) ?? "-" }) \(sum) \(now.map { $0.map(Field.text) ?? "-" })\n"; if !good { bad += 1 }
        if editor.revision != before { editor.undo.undo() }; settlePanel() }
      log += "mixed \(sum): \(names.count) fields, \(bad) failed\n"; return 0.5
    case "letters":      // how the letters of the text look, stretch by stretch
      guard let g = editor.engine, let m = editor.texting?.model ?? editor.canvas.selected.flatMap({ n in try? g.sync { try g.scene.textModel(n) } }) else { log += "NOT FOUND a text\n"; return 0.05 }
      var out: [String] = [], i = 0; while i < m.chars.count { var j = i; while j < m.chars.count, m.ids[j] == m.ids[i] { j += 1 }; let k = m.style(m.ids[i]), c = m.color(k).map { Field.text(Double($0)) }.joined(separator: " ")
        let named = g.sync { if case .one(let s)? = g.scene.styleUse(m, i..<j) { return " style " + s.name }; return "" }; out.append("\(String(String.UnicodeScalarView(m.chars[i..<j])).debugDescription) \(k.style) \(Field.text(Double(k.size))) \(c)\(g.scene.goal(of: k) == nil ? "" : " link")\(named)"); i = j }
      log += "   letters: \(out.joined(separator: " | ")); lists \(m.marks)\n"; return 0.05
    case "pick":         // pick 3 9 : these letters while typing
      if w.count > 2, let a = Int(w[1]), let b = Int(w[2]) { editor.texting?.choose(a..<b) }; return 0.1
    default: return nil }
  }
}
