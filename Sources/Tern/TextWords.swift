import AppKit
import FigCodec

/// The words of the selected text layers, in a field at the top of the panel. A property of the component around them, or a variable, that says the words instead is applied there too.
/// https://help.figma.com/hc/en-us/articles/5579474826519, https://help.figma.com/hc/en-us/articles/15343107263511
final class TextWords {
  /// Something that decides the words: its name when it does, what there is to choose, and how to let go of it.
  struct Tie { let name: String?, entries: (NSView) -> [MenuEntry], drop: () -> Void }
  private weak var editor: Editor?; private let nodes: [Node], on: Bool; let field = Field(numeric: false, help: "Text content"); let group: Group; private var pill: NSView?
  var property: Tie? { didSet { tie() } }
  var variable: Tie? { didSet { tie() } }
  /// The field has one line, so a new line shows as this sign.
  private var mark = "↵"
  init(_ e: Editor, _ l: [(node: Node, model: TextModel)], on: Bool) {
    editor = e; nodes = l.map(\.node); self.on = on; group = Group("Content", [field]); field.isEnabled = on; tell(l.map(\.model))
    field.commit = { [weak self] in self?.say($0) } }
  /// Shows what the texts say now. "Mixed" where they differ.
  func tell(_ l: [TextModel]) {
    guard let first = l.first?.text, l.dropFirst().allSatisfy({ $0.text == first }) else { field.value = ""; field.isMixed = true; return }
    mark = first.contains("↵") ? "⏎" : "↵"; field.value = first.replacingOccurrences(of: "\n", with: mark) }
  /// New words for all of them. What stays the same at the start and at the end keeps its look.
  private func say(_ t: String) {
    guard let e = editor else { return }; let words = t.replacingOccurrences(of: mark, with: "\n"); if e.texting != nil { e.texting?.finish() }
    guard nodes.count > 1 else { guard let n = nodes.first else { return }; e.changeText(n) { s in var m = try s.textModel(n); guard m.text != words else { return }; m.say(words); try s.write(n, m) }; return }
    guard let g = e.engine, let l = try? g.sync({ try nodes.map { n in (node: n, model: try g.scene.textModel(n)) } }) else { return }
    let new = l.filter { $0.model.text != words }.map { x in var m = x.model; m.say(words); return (node: x.node, model: m) }; if !new.isEmpty { e.changeTexts(new) } }
  /// A property stands there as its pill, in place of the words. A variable has its name in the field.
  private func tie() {
    pill?.removeFromSuperview(); pill = nil; field.isHidden = false
    if let p = property, let now = p.name { let at = Spot(), r = PropertyPill.row(now, "text", menu: { at.view.map(p.entries) ?? [] }, detach: p.drop); at.view = r.arrangedSubviews.first; group.lead(r); pill = r; field.isHidden = true; return }
    let l = [property, variable].compactMap { $0 }; guard !l.isEmpty, on else { field.variable = nil; return }
    let list = { (v: NSView) -> [MenuEntry] in l.map { $0.entries(v) }.reduce([]) { $0.isEmpty || $1.isEmpty ? $0 + $1 : $0 + [.separator] + $1 } }
    field.variable = FieldVariable(name: variable?.name, choose: { v in let m = list(v); MenuList.show(m, from: v.bounds, in: v, search: m.count > 12) }, drop: { [weak self] in self?.variable?.drop() }, list: { [weak self] in (self?.field).map(list) ?? [] }) }
}
