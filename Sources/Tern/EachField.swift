import AppKit
import FigCodec

/// Sums in fields that stand for several layers. Each layer, and each stretch of a text or corner that differs, gets the result for the number it has itself:
/// https://help.figma.com/hc/en-us/articles/360039956914
extension Editor {
  /// For `Field.each`: a sum about this number of `l`, or of whatever is selected by then.
  func sums(_ k: LayerNumber, _ l: [Node]? = nil) -> (@escaping (Double) -> Double) -> Void {
    { [weak self] f in guard let self else { return }; let all = l ?? picked; act { g in (try g.scene.each(k, all, f), nil) } } }
  /// A field for one number of all of `l`. It shows Mixed where they differ, and layers that have no such number stay as they are.
  func shared(_ k: LayerNumber, _ l: [Node], _ range: ClosedRange<Double>, _ help: String, caption: String = "", icon: String? = nil, suffix: String = "") -> Field {
    let f = Field(caption, icon: icon, suffix: suffix, range: range, help: help), all = engine.map { g in g.sync { l.flatMap { (try? g.scene.numbers(k, $0)) ?? [] } } } ?? [], said = Set(all.map(Field.text))
    if said.count == 1 { f.value = said.first! } else { f.isMixed = !said.isEmpty }
    let put = { [weak self] (v: Double) in guard let self else { return }; act { g in (try g.scene.each(k, l) { _ in v }, nil) } }
    f.commit = { if let v = Double($0) { put(v) } }; f.scrubbed = put; f.scrubbing = { [weak self] v in self?.hands.attempt(l) { g in try g.scene.each(k, l) { _ in v } } }; f.each = sums(k, l); return f }
  /// The same sum for every gap between the selected layers, also in each variant while several are edited.
  func space(each f: @escaping (Double) -> Double, across: Bool) {
    let sets = multi.parts.count > 1 ? multi.parts : [picked]
    act { g in (try g.scene.recorded { for l in sets { guard let q = g.scene.spacing(l) else { throw Refusal("These layers don't stand in rows or columns. Tidy up first") }
      _ = try g.scene.settle(q.layers, from: q.spacing.boxes, to: q.spacing.spaced(across: across) { CGFloat(f(Double($0))) }) } }, nil) } }
}

extension TextEditing {
  /// A sum about the letters that are selected, or about all of the text, and the same letters of the texts that change along.
  func sum(_ k: LayerNumber, _ f: (Double) -> Double) {
    let r = selection.isEmpty ? k == .letterSpacing ? pair : nil : selection; alter { s, m, _ in try s.each(k, &m, r, at: node?.grown ?? 1, f)
      for i in mates.indices { var q = told(mates[i]); guard r == nil || r == 0..<model.chars.count || q.chars == model.chars else { continue }; try s.each(k, &q, r == 0..<model.chars.count ? nil : r, at: mates[i].node.grown, f); mates[i].model = q } } }
}

extension TextPanel {
  /// A sum typed into one of the fields about text.
  func sum(_ k: LayerNumber, _ f: @escaping (Double) -> Double) {
    if let t = editor?.texting { t.sum(k, f); return }; guard let l = targets else { NSSound.beep(); return }; editor?.sums(k, l)(f) }
  /// A line height as it is typed: "24" is pixels, "140%" is times the font size, "Auto" or nothing is the font's own. nil when it can't be read.
  static func line(_ t: String) -> TextStyle.Measure? {
    let s = t.trimmingCharacters(in: .whitespaces).lowercased(); if s.isEmpty || s == "auto" { return .init(100, 2) }
    guard let v = FieldSum.evaluate(s), v > 0, v < 10000 else { return nil }; return s.contains("%") ? .init(CGFloat(v) / 100, 0) : .init(CGFloat(v), 1) }
  /// Room between letters: "2px" is pixels, "5%" a part of the font size, and a bare number whichever of the two it is `now`.
  static func spacing(_ t: String, now: Int) -> TextStyle.Measure? {
    let s = t.trimmingCharacters(in: .whitespaces).lowercased(); if s.isEmpty { return .init(0, 2) }
    guard let v = FieldSum.evaluate(s), abs(v) < 1000 else { return nil }; return .init(CGFloat(v), s.hasSuffix("px") ? 1 : s.contains("%") ? 2 : now == 1 ? 1 : 2) }
  /// The number in a text with a unit behind it, for arrow keys and dragging. `auto` is what stands there while the field says Auto.
  static func measure(_ t: String, auto: () -> Double?) -> (value: Double, write: (Double) -> String)? {
    let s = t.trimmingCharacters(in: .whitespaces).lowercased(); if s.isEmpty || s == "auto" { return auto().map { ($0, Field.text) } }
    let unit = s.hasSuffix("%") ? "%" : s.hasSuffix("px") ? "px" : ""; return FieldSum.evaluate(s).map { ($0, { Field.text($0) + unit }) } }
}

/// Room between two letters: "place the cursor between two letters and adjust the letter spacing", https://help.figma.com/hc/en-us/articles/360039956634
extension TextEditing {
  /// The letter before the caret when another one follows it on the same line. Its spacing is what keeps the two apart.
  var pair: Range<Int>? {
    let r = selection, at = r.lowerBound, c = model.chars; guard r.isEmpty, at > 0, at < c.count, c[at - 1] != "\n", c[at] != "\n" else { return nil }; let a = beside(at, -1); return a < at ? a..<at : nil }
  /// The keys that change how letters are set. Without letters selected, Option with a comma or full stop types a sign, unless the caret stands between two letters: then it moves them apart.
  func nudged(_ e: NSEvent) -> Bool {
    window?.firstResponder === self && !hasMarkedText() && (!selection.isEmpty || e.modifierFlags.contains(.command) || pair != nil && TextNudge(e)?.isGap == true) && editor.textPanel?.nudge(e) == true }
  /// "Use Tab, ⌘ ] or Control ] to increase the indentation of a line": https://help.figma.com/hc/en-us/articles/360040449773. Control [ is Escape to the system, so it is taken before that.
  func deeper(_ e: NSEvent) -> Bool {
    guard e.modifierFlags.intersection([.command, .option, .control, .shift]) == .control, !hasMarkedText(), let k = ["]": 1, "[": -1][e.charactersIgnoringModifiers ?? ""], model.list(selection) != 0 else { return false }; change(.indent(k)); return true }
}
extension TextChange { /// The room between letters, which a caret can be about.
  var isGap: Bool { if case .spacing = self { return true }; return false } }
extension TextNudge { var isGap: Bool { if case .spacing = self { return true }; return false } }

extension Editor {
  private static let alignments = NSMapTable<Session, NSNumber>.weakToStrongObjects()
  /// How the last text in this tab was aligned. New texts begin that way: "Figma will remember the alignment setting of the previous edited text layer until the file tab refreshes or closes",
  /// https://help.figma.com/hc/en-us/articles/4972283635863
  var lastAlignment: Int { get { browser.session.flatMap { Self.alignments.object(forKey: $0)?.intValue } ?? 0 } set { if let s = browser.session { Self.alignments.setObject(NSNumber(value: newValue), forKey: s) } } }
}
