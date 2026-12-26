import AppKit
import FigCodec

/// Typing into several texts at once: one of them is edited, and the others take over its words, each in its own look, size and place.
/// https://help.figma.com/hc/en-us/articles/21635177948567
extension TextEditing {
  /// Another text that changes along: how it was, and how it is apart from the words typed since.
  struct Mate { let node: Node, first: TextModel; var model: TextModel }
  /// What the others come to now. Nothing changes in them until something was changed here.
  func told(_ m: Mate) -> TextModel { guard reworded else { return m.model }; var q = m.model; q.take(wordsOf: model); return q }
  /// A change of look goes to the same letters of the others. Where the words still differ, only a change of all of the text does.
  func spread(_ c: TextChange, _ r: Range<Int>?, _ s: Scene) {
    let all = r == nil || r == 0..<model.chars.count
    for i in mates.indices { var q = told(mates[i]); guard all || q.chars == model.chars else { continue }; if (try? s.restyle(&q, all ? nil : r, c.written(at: mates[i].node.grown))) != nil { mates[i].model = q } } }
  /// The texts that end up different.
  var results: [(node: Node, model: TextModel)] {
    var out: [(node: Node, model: TextModel)] = []; if let n = node, !model.same(as: first) { out.append((n, model)) }
    for m in mates { let q = told(m); if !q.same(as: m.first) { out.append((m.node, q)) } }; return out }
}

extension Editor {
  /// The selected layers when all of them are texts and there are several.
  var manyTexts: [Node]? { let l = picked; return l.count > 1 && l.allSatisfy { $0.p.type == "TEXT" } && !handover.inspecting ? l : nil }
  @objc func editTexts() { _ = editTexts(from: nil, at: nil) }
  /// Starts typing in all selected texts. `n` is the one to type in, at a point of the page; without it the first of them, with all its words selected.
  func editTexts(from n: Node?, at p: CGPoint?) -> Bool {
    Later.now("panel", of: self); guard let l = manyTexts, let g = engine, let root else { NSSound.beep(); return false }
    var can: [TextEditing.Mate] = [], not: [Node] = []
    g.sync { for k in l { if g.scene.closed(k) == nil, let m = try? g.scene.textModel(k), m.untouchable == nil, m.missingFonts.isEmpty { can.append(.init(node: k, first: m, model: m)) } else { not.append(k) } } }
    guard let i = can.firstIndex(where: { $0.node === n }) ?? can.indices.first else { Toast.show("None of these texts can be edited here", .info, in: root); return true }
    let one = can.remove(at: i); guard let parent = one.node.parent else { return false }; endTrial()
    guard let t = TextEditing(self, one.node, in: parent, one.model, first: one.first, at: one.node.toPage, mates: can) else { NSSound.beep(); return true }
    if !not.isEmpty { let names = not.prefix(2).map { "\u{201C}\($0.p.name ?? "Text")\u{201D}" }.joined(separator: ", "), more = not.count - 2
      Toast.show("Can't be edited here and stays as it is: \(names)\(more > 0 ? " and \(more) more" : "")", .info, in: root) }
    t.begin(at: p); return true }
  /// Writes them as one change.
  func changeTexts(_ l: [(node: Node, model: TextModel)], along: [Step] = []) { act(on: l.map(\.node)) { g in (along.isEmpty ? try g.scene.changeTexts(l) : try g.scene.recorded { g.scene.take(along); _ = try g.scene.changeTexts(l) }, nil) } }
}
