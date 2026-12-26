import AppKit
import FigCodec

/// The menu bar in its order, and the few commands that had only a key or a button before.
enum MenuBar {
  /// Keys the menu bar can't take, since they would write characters while typing. Shown beside the words elsewhere.
  static let keys = ["Delete": "⌫", "Select none": "Esc", "Bring to front": "]", "Send to back": "[", "Add auto layout": "⇧A", "Suggest auto layout": "⌃⇧A", "Flip horizontal": "⇧H", "Flip vertical": "⇧V", "Swap fill and stroke": "⇧X", "Remove fill": "⌥/", "Remove stroke": "⇧/", "Pick color": "I", "Zoom to fit": "⇧1", "Zoom to selection": "⇧2",
    "Next frame": "N", "Previous frame": "⇧N", "Next page": "Pg↓", "Previous page": "Pg↑", "Collapse layers": "⌥L", "Show outlines": Helpers.outlineKeys, "Pixel grid": "⇧'", "Show pixel preview": "⌃P", "Rulers": "⇧R", "Layout guides": "⇧G", "Preview": "⇧Space", "Tidy up": "⌃⌥T", "Distribute horizontal spacing": "⌃⌥H", "Distribute vertical spacing": "⌃⌥V", "Union": "⌥⇧U", "Subtract": "⌥⇧S", "Intersect": "⌥⇧I", "Exclude": "⌥⇧E",
    "Align left": "⌥A", "Align horizontal centers": "⌥H", "Align right": "⌥D", "Align top": "⌥W", "Align vertical centers": "⌥V", "Align bottom": "⌥S", "Edit object": "↩"]
  /// Where what the plan doesn't name goes.
  private static let homes = ["Component": "Object", "Shape": "Object", "Go": "View", "Page": "File"]

  static func arrange(_ bar: NSMenu, _ e: Editor) {
    guard let first = bar.items.first else { return }; let agents = bar.items.first { e.agents.owns($0.submenu) }
    var all = e.menuDeeds.items().map { (title: $0.title, item: (item: $0, home: "Object")) }
    for top in bar.items where top !== first && top !== agents { guard let m = top.submenu else { continue }; for i in m.items { m.removeItem(i); if !i.isSeparatorItem { all.append((i.title, (i, homes[m.title] ?? m.title))) } } }
    bar.removeAllItems(); bar.addItem(first)
    if let agents, let m = first.submenu { m.insertItem(agents, at: (m.items.firstIndex { $0.action == #selector(Browser.openSettings) } ?? 0) + 1) }
    func fill(_ m: NSMenu, _ l: [MenuRow<(item: NSMenuItem, home: String)>]) {
      for r in l { switch r { case .line: m.addItem(.separator()); case .item(let x): m.addItem(x.item)
        case .more(let t, let q): let i = NSMenuItem(title: t, action: nil, keyEquivalent: ""), s = NSMenu(title: t); i.submenu = s; fill(s, q); m.addItem(i) } } }
    var made: [String: NSMenu] = [:]
    for (t, plan) in MenuPlan.bar { let (rows, rest) = MenuPlan.arrange(all, plan), m = NSMenu(title: t), h = NSMenuItem(); all = rest; fill(m, rows); h.submenu = m; bar.addItem(h); made[t] = m }
    // Something new that nobody gave a place yet.
    var cut = Set<String>(); for x in all { guard let m = made[x.item.home] ?? made["Object"] else { continue }; if cut.insert(m.title).inserted { m.addItem(.separator()) }; m.addItem(x.item.item) }
  }

  /// A menu with only what the plan names, in its order.
  static func only(_ m: NSMenu, _ plan: [MenuSlot]) -> NSMenu {
    let l = m.items.filter { !$0.isSeparatorItem }.map { (title: $0.title, item: $0) }; m.removeAllItems()
    func fill(_ m: NSMenu, _ l: [MenuRow<NSMenuItem>]) { m.autoenablesItems = false; for r in l { switch r { case .line: m.addItem(.separator()); case .item(let i): m.addItem(i); case .more(let t, let q): let i = NSMenuItem(title: t, action: nil, keyEquivalent: ""), s = NSMenu(title: t); fill(s, q); i.submenu = s; i.isEnabled = s.items.contains(where: \.isEnabled); m.addItem(i) } } }
    fill(m, MenuPlan.arrange(l, plan).rows); return m }
}

/// What the items that are new in the menus do.
final class MenuDeeds: NSObject, NSMenuItemValidation {
  private unowned let editor: Editor
  init(_ e: Editor) { editor = e }

  func items() -> [NSMenuItem] {
    func item(_ t: String, _ a: Selector, _ k: String = "", _ f: NSEvent.ModifierFlags = .command, tag: Int = 0, on: AnyObject? = nil) -> NSMenuItem { let i = NSMenuItem(title: t, action: a, keyEquivalent: k); i.keyEquivalentModifierMask = f; i.target = on ?? self; i.tag = tag; return i }
    let e = editor
    return [item("Copy text", #selector(Editor.copyText), on: e), item("Copy as PNG", #selector(Editor.copyPicture), "c", [.command, .shift], on: e), item("Paste here", #selector(Editor.pasteHere), on: e), item("Delete", #selector(remove)), item("Pick color", #selector(pickColour), "c", .control), item("Select none", #selector(none)), item("Select layer…", #selector(Editor.chooseUnder), on: e),
      item("Zoom to fit", #selector(Editor.fitPage), on: e), item("Zoom to selection", #selector(Editor.zoomToSelection), on: e), item("Create multiple components", #selector(Editor.makeComponents), on: e), item("Reset slot", #selector(Editor.resetSlot), on: e),
      item("Flip horizontal", #selector(across)), item("Flip vertical", #selector(down)), item("Resize to fit", #selector(Editor.fitFrames), "r", [.command, .option, .shift], on: e), item("Additional labels", #selector(Editor.flipLabels), on: e), item("Rotate 180°", #selector(turn(_:)), tag: 180), item("Rotate 90° left", #selector(turn(_:)), tag: -90), item("Rotate 90° right", #selector(turn(_:)), tag: 90), item("Remove fill", #selector(noFill)), item("Remove stroke", #selector(noStroke)),
      SpellMenu.shared.item(), item("Bold", #selector(bold), "b"), item("Italic", #selector(italic), "i"), item("Underline", #selector(line(_:)), "u", tag: 1), item("Strikethrough", #selector(line(_:)), "x", [.command, .shift], tag: 2), item("Create link", #selector(Editor.linkBox), "u", [.command, .shift], on: e), item("Bulleted list", #selector(list(_:)), "8", [.command, .shift], tag: 2), item("Numbered list", #selector(list(_:)), "7", [.command, .shift], tag: 1),
      item("Suggest auto layout", #selector(Editor.suggestLayout), on: e), item("Update layout version for selection", #selector(newLayoutPicked)), item("Update layout version for page", #selector(newLayoutPage)),
      item("Text align left", #selector(alignText(_:)), "l", [.command, .option], tag: 0), item("Text align center", #selector(alignText(_:)), "t", [.command, .option], tag: 1), item("Text align right", #selector(alignText(_:)), "r", [.command, .option], tag: 2), item("Text align justified", #selector(alignText(_:)), "j", [.command, .option], tag: 3),
      item("Text align top", #selector(alignText(_:)), tag: 10), item("Text align middle", #selector(alignText(_:)), tag: 11), item("Text align bottom", #selector(alignText(_:)), tag: 12),
      item("Left to right", #selector(reads(_:)), tag: 1), item("Right to left", #selector(reads(_:)), tag: 2),
      item("Original case", #selector(letters(_:)), tag: 0), item("Uppercase", #selector(letters(_:)), tag: 1), item("Lowercase", #selector(letters(_:)), tag: 2), item("Title case", #selector(letters(_:)), tag: 3), item("Small caps", #selector(letters(_:)), tag: 4)] }

  func validateMenuItem(_ i: NSMenuItem) -> Bool {
    guard editor.ready, editor.engine != nil, editor.browser.player == nil, editor.browser.showing == nil, let a = i.action else { return false }; let texts = editor.textPanel != nil && editor.textPanel?.window != nil
    if editor.focusBoard.view != nil, a != #selector(none) { return false }     // there a design is only looked at
    if editor.focusBoard.bars(i) { return false }
    switch a {
    case #selector(Editor.linkBox): return texts
    case #selector(bold), #selector(italic), #selector(line(_:)), #selector(list(_:)), #selector(alignText(_:)), #selector(letters(_:)): return texts
    case #selector(reads(_:)): i.state = texts && text?.readsBack == true && text?.model.side(text?.range) == i.tag ? .on : .off; return texts && text?.readsBack == true
    case #selector(pickColour): return true
    case #selector(newLayoutPage): return true
    default: return !editor.picked.isEmpty } }

  @objc private func newLayoutPicked() { editor.updateLayout(editor.picked) }
  @objc private func newLayoutPage() { if let p = editor.canvas.page { editor.updateLayout([p]) } }
  @objc private func remove() { editor.deletePicked() }
  @objc private func none() { editor.pick([]) }
  @objc private func across() { editor.flip(true) }
  @objc private func down() { editor.flip(false) }
  @objc private func turn(_ i: NSMenuItem) { guard let f = editor.canvas.selectionFrame else { return }; editor.turn(editor.picked, clockwise: CGFloat(i.tag) * .pi / 180, f) }
  @objc private func noFill() { editor.change { n in (n.p.fills ?? []).indices.reversed().map { .paint(.fills, .remove($0)) } } }
  @objc private func noStroke() { editor.change { n in (n.p.strokes ?? []).indices.reversed().map { .paint(.strokes, .remove($0)) } } }
  /// From the design into the fill of what is selected, or copied when nothing is.
  @objc func pickColour() { editor.pickColor() }

  // MARK: Text
  private var text: TextPanel? { editor.textPanel }
  @objc private func bold() { _ = text?.key("b") }
  @objc private func italic() { _ = text?.key("i") }
  @objc private func line(_ i: NSMenuItem) { guard let t = text else { return }; t.change(.decoration(t.model.looks(t.range).allSatisfy { $0.decoration == i.tag } ? 0 : i.tag)) }
  @objc private func list(_ i: NSMenuItem) { guard let t = text else { return }; t.change(.list(t.model.list(t.range) == i.tag ? 0 : i.tag)) }
  @objc private func alignText(_ i: NSMenuItem) { text?.change(i.tag < 10 ? .alignH(i.tag) : .alignV(i.tag - 10)) }
  @objc private func reads(_ i: NSMenuItem) { text?.change(.side(i.tag)) }
  @objc private func letters(_ i: NSMenuItem) { text?.change(.textCase(i.tag)) }
}

extension Editor {
  private static var deeds: UInt8 = 0
  var menuDeeds: MenuDeeds { if let d = objc_getAssociatedObject(self, &Self.deeds) as? MenuDeeds { return d }; let d = MenuDeeds(self); objc_setAssociatedObject(self, &Self.deeds, d, .OBJC_ASSOCIATION_RETAIN); return d }

  /// The layers under the pointer, to choose one.
  func underItem() -> NSMenuItem? {
    guard let g = engine, let p = canvas.page, let q = hands.pressed, canvas.bounds.contains(q) else { return nil }
    let l = g.peek { Scene.under(CGPoint(x: self.canvas.origin.x + q.x / self.canvas.zoom, y: self.canvas.origin.y + q.y / self.canvas.zoom), p, $0) }; guard !l.isEmpty else { return nil }
    let i = NSMenuItem(title: "Select layer", action: nil, keyEquivalent: ""), m = NSMenu(title: i.title); m.autoenablesItems = false
    for n in l.prefix(40) { let k = m.addItem(withTitle: String((n.p.name ?? "Layer").prefix(60)), action: #selector(pickUnder(_:)), keyEquivalent: ""); k.target = self; k.representedObject = n; k.state = picked.contains { $0 === n } ? .on : .off }
    i.submenu = m; return i }
  @objc func pickUnder(_ i: NSMenuItem) { if let n = i.representedObject as? Node { pick([n]) } }

  /// Keys that no menu can hold.
  func menuKey(_ e: NSEvent) -> Bool {
    let f = e.modifierFlags.intersection([.command, .option, .control, .shift]), c = e.charactersIgnoringModifiers?.lowercased() ?? ""
    switch (f, c) {
    case ([], "a"): tool(shape: "FRAME"); return true
    case ([], "i"), (.control, "c"): menuDeeds.pickColour(); return true
    case (.shift, "t"): if let n = canvas.selected, picked.count == 1 { extras.write(n, new: true) } else { say(Refusal("Select one layer to annotate")) }; return true
    case (.shift, "g"): extras.flipGrids(); return true
    case (.shift, "i"): quickInsert(); return true
    case ([], "q"): if points == nil { multi.toggle() }; return true
    case ([.command, .shift], "o") where Prefs.oldOutlines: if picked.isEmpty { return false }; outlineBorders(); return true
    default: return false } }
}
