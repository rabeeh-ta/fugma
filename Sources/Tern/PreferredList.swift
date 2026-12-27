import AppKit
import FigCodec

/// The components that a slot, or a property that swaps an instance, offers first: a heading with a plus, and a row for each with a minus.
/// https://help.figma.com/hc/en-us/articles/5579474826519
final class PreferredList: NSStackView {
  private unowned let editor: Editor; private let node: Node?, property: MainProperty?, noted: (([Scene.Preferred]) -> Void)?; private var list: [Scene.Preferred] = [], names: [String] = []; private var plus: Button!
  convenience init(_ e: Editor, _ n: Node, _ p: MainProperty) { self.init(e, n, p, [], nil) }
  /// For a property that isn't made yet: "Start by editing its existing instance swap property or creating a new one." `noted` gets the list each time it changes.
  convenience init(_ e: Editor, start: [Scene.Preferred], _ noted: @escaping ([Scene.Preferred]) -> Void) { self.init(e, nil, nil, start, noted) }
  private init(_ e: Editor, _ n: Node?, _ p: MainProperty?, _ start: [Scene.Preferred], _ f: (([Scene.Preferred]) -> Void)?) {
    editor = e; node = n; property = p; noted = f; super.init(frame: .zero); list = start; orientation = .vertical; alignment = .leading; spacing = 4
    plus = Button("", icon: "plus", .ghost, help: "Add preferred instances") { [weak self] in self?.offer() }; plus.setAccessibilityLabel("Add preferred instances")
    put(Group.row(label("Preferred instances", 11, UI.ink, .medium), plus)); read() }
  required init?(coder: NSCoder) { nil }
  private func put(_ v: NSView) { addArrangedSubview(v); v.widthAnchor.constraint(equalTo: widthAnchor).isActive = true }
  /// Which ones there are is read beside the window: a large file is looked through for them.
  private func read() {
    guard let n = node, let id = property?.id else { show(list, editor.engine.map { g in g.sync { list.map { $0.part.map(g.scene.componentName) ?? "Not in this file" } } } ?? []); return }
    editor.helpers.beside("preferred") { g, _ in g.shared { _ -> ([Scene.Preferred], [String]) in let l = g.scene.preferredParts(n, id); return (l, l.map { $0.part.map(g.scene.componentName) ?? "Not in this file" }) } } then: { [weak self] r in self?.show(r.0, r.1) } }
  private func show(_ l: [Scene.Preferred], _ n: [String]) {
    list = l; names = n; for v in arrangedSubviews.dropFirst() { v.removeFromSuperview() }
    for (i, p) in l.enumerated() { let t = label(n[i], 11, p.part == nil ? UI.dim : UI.ink); t.lineBreakMode = .byTruncatingTail; t.toolTip = n[i]; t.setContentCompressionResistancePriority(.init(1), for: .horizontal)
      let b = Button("", icon: "minus", .ghost, help: "Remove") { [weak self] in self?.keep { l in l.filter { $0.key != p.key } } }; b.setAccessibilityLabel("Remove \(n[i])"); put(Group.row(t, b)) }
    if l.isEmpty { let t = label("Instances to offer first when somebody swaps this one.", 11, UI.dim); t.lineBreakMode = .byWordWrapping; t.maximumNumberOfLines = 0; t.preferredMaxLayoutWidth = 248; put(t) }
    SideWindow.current?.grow() }
  private func keep(_ f: ([Scene.Preferred]) -> [Scene.Preferred]) { let l = f(list); guard let n = node, let id = property?.id else { list = l; noted?(l); read(); return }; editor.act { g in (try g.scene.setPreferred(n, id, l), nil) }; read() }
  /// Every component of the file, with a check for the ones that are chosen. Those without a key of a library can't be named in the file.
  private func offer() {
    guard let g = editor.engine else { return }
    editor.browser.parts { [weak self] l in guard let self, plus.window != nil, editor.engine === g else { return }
      editor.helpers.beside("preferred choices") { g, _ in g.shared { _ in l.map { g.scene.asPreferred($0.node) } } } then: { [weak self] k in guard let self, plus.window != nil else { return }
        let have = Set(list.map(\.key)), can = Swift.zip(l, k).filter { $0.1 != nil }
        guard !can.isEmpty else { editor.say(Refusal("Only components from a library can be preferred here. This file has none")); return }
        MenuList.show(can.map { c, p in MenuEntry(c.name, checked: have.contains(p!.key)) { [weak self] in self?.keep { l in have.contains(p!.key) ? l.filter { $0.key != p!.key } : l + [p!] } } }, from: plus.bounds, in: plus, search: can.count > 8) } } }
}
