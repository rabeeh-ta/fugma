import AppKit
import FigCodec

/// Copied variables. The clipboard only carries a ticket, as for layers.
final class VariableClip {
  static var current: VariableClip?; static let kind = NSPasteboard.PasteboardType("local.tern.variables")
  let ticket = UUID().uuidString, list: [Modes.Copied]; weak var engine: Engine?
  init(_ l: [Modes.Copied], _ e: Engine) { list = l; engine = e }
  static var ready: VariableClip? { current.flatMap { Share.board.string(forType: kind) == $0.ticket ? $0 : nil } }
}

/// Several variables at once, and groups of them.
extension VariableList {
  /// Whether everything that is chosen can be changed here.
  private var free: Bool { let l = table.several; return !l.isEmpty && !table.rows.contains { r in r.item.map { l.contains($0.id) } == true && groups[r.set].library } }
  func severalMenu(_ l: [GUID]) -> [MenuEntry] {
    let own = free, sets = Set(table.rows.filter { r in r.item.map { l.contains($0.id) } == true }.map(\.set)), copy = MenuEntry("Copy", icon: "doc.on.doc", shortcut: "⌘C") { [weak self] in self?.copyVariables() }; guard own else { return [copy] }
    return [copy, MenuEntry("Paste", icon: "doc.on.clipboard", shortcut: "⌘V", enabled: VariableClip.ready != nil) { [weak self] in self?.pasteVariables() }, .separator,
      MenuEntry("New group with selection", icon: "folder.badge.plus", enabled: sets.count == 1) { [weak self] in self?.groupUp(l) }, MenuEntry("Edit variables", icon: "slider.horizontal.3") { [weak self] in self?.editSeveral(l) },
      MenuEntry("Duplicate", icon: "plus.square.on.square", shortcut: "⇧⏎", enabled: sets.count == 1) { [weak self] in self?.duplicateChosen() }, .separator, MenuEntry("Delete", icon: "trash", shortcut: "⌫", destructive: true) { [weak self] in self?.removeChosen() }] }
  /// For a group, at the left and in the table.
  func groupMenu(_ p: String, _ g: Modes.Group, _ n: Int, rename: @escaping () -> Void) -> [MenuEntry] {
    [.header("New in this group")] + kinds(p) + [.separator, MenuEntry("Rename group", icon: "pencil", run: rename), MenuEntry("Ungroup", icon: "folder.badge.minus") { [weak self] in self?.act { try $0.ungroup(p, in: g.id) } },
      MenuEntry("Duplicate group", icon: "plus.square.on.square") { [weak self] in self?.act { try $0.duplicate(group: p, in: g.id).0 } }, .separator,
      MenuEntry("Delete group", icon: "trash", destructive: true) { [weak self] in guard let self else { return }; let l = g.items.filter { $0.name.hasPrefix(p + "/") }.map(\.id); act { try $0.delete(l) }; said("Deleted \(n) variable\(n == 1 ? "" : "s")") }] }
  /// In the list at the left only the last part of the name is there to type over.
  func renameGroup(_ p: String, _ i: Int) {
    guard let g = set, !g.library else { return }; let n = Modes.split(p), r = setList.rect(i), deep = CGFloat(p.filter { $0 == "/" }.count) * 16, l = g.items.filter { $0.name.hasPrefix(p + "/") }
    type(n.last, "Name of the group", at: NSRect(x: 8 + deep, y: r.minY + 4, width: r.width - 16 - deep, height: 24), in: setList) { [weak self] t in guard let self else { return }; let t = t.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "/"); guard !t.isEmpty else { return }
      let to = n.up.isEmpty ? t : n.up + "/" + t; act { try $0.rename(Dictionary(uniqueKeysWithValues: l.map { ($0.id, to + $0.name.dropFirst(p.count)) })) }; goTo(group: to) } }

  /// Runs something that makes several, and chooses them once they are in the list.
  private func made(_ f: (Modes) throws -> (Step, [GUID])) {
    var ids: [GUID] = []; act { m in let r = try f(m); ids = r.1; return r.0 }; guard let a = ids.first else { return }
    then = { [weak self] in guard let self else { return }; table.chosen = (a, -1); for x in ids.dropFirst() { table.pick(x, range: false) }; reveal(ids.last!); footer() } }
  func duplicateChosen() { let l = table.several; guard free else { return }; if l.count == 1 { copy(l[0]) } else { made { try $0.duplicate(l) } } }
  func removeChosen() { let l = table.several; guard free else { return }; act { try $0.delete(l) }; then = { [weak self] in self?.table.chosen = nil; self?.footer() }; said("Deleted \(l.count) variables") }
  /// The new group has a name to type over at once.
  func groupUp(_ l: [GUID]) {
    var p = ""; act { m in let r = try m.group(l); p = r.1; return r.0 }; guard !p.isEmpty else { return }
    then = { [weak self] in guard let self, let i = table.rows.firstIndex(where: { $0.head && $0.path == p || $0.item.map { $0.name.hasPrefix(p + "/") } == true }) else { return }; if table.rows[i].head { table.scrollToVisible(NSRect(x: 0, y: CGFloat(i) * VariableTable.tall, width: 10, height: VariableTable.tall)); renameGroup(table.rows[i], i) } } }

  func copyVariables() {
    guard let e = engine, !table.several.isEmpty else { NSSound.beep(); return }; let l = table.several, c = VariableClip(e.sync { e.scene.modes.copied(l) }, e), b = Share.board; b.clearContents(); b.setString(c.ticket, forType: VariableClip.kind); VariableClip.current = c }
  /// Under the chosen one, or at the end of the collection that is open. In a design without any it gets one.
  func pasteVariables() {
    guard let c = VariableClip.ready else { board.editor.say(Refusal("Copy variables first, then paste them here")); return }; let home = set, here = c.engine === engine; if home?.library == true { board.editor.say(Refusal("This collection comes from a library. Only its values can be changed here")); return }
    let after = home == nil ? [] : table.several
    made { m in if let home { return try m.paste(c.list, here: here, to: home.id, after: after) }; var ids: [GUID] = []
      let s = try m.recorded { let to = try m.addSet("Variables").1; ids = try m.paste(c.list, here: here, to: to).1 }; return (s, ids) } }

  func editSeveral(_ l: [GUID]) {
    guard let e = engine, let i = table.rows.firstIndex(where: { $0.item?.id == l.first }) else { return }; let all = e.sync { l.compactMap { id in e.scene.modes.details(id).map { (id, $0) } } }, kinds = Set(table.rows.compactMap(\.item).filter { l.contains($0.id) }.map(\.kind))
    let p = SeveralPanel(self, all, kinds.count == 1 ? kinds.first : nil); Popup.show(TitledPanel("Edit \(l.count) variables", p), from: NSRect(x: table.first - 32, y: CGFloat(i) * VariableTable.tall, width: 24, height: VariableTable.tall), in: table) }
}

/// Where several variables are offered, and whether they are published. A box shows a line when they differ.
final class SeveralPanel: NSView {
  override var isFlipped: Bool { true }
  private var now: [(id: GUID, d: Modes.Details)]; private weak var list: VariableList?
  init(_ l: VariableList, _ a: [(GUID, Modes.Details)], _ kind: Modes.Kind?) {
    list = l; now = a.map { (id: $0.0, d: $0.1) }; let wide: CGFloat = 280; super.init(frame: NSRect(x: 0, y: 0, width: wide, height: 10)); var out: [NSView] = []
    func same(_ f: (Modes.Details) -> Bool) -> Bool? { let l = now.map { f($0.d) }; return l.allSatisfy { $0 == l[0] } ? l[0] : nil }
    if let k = kind, !Modes.places(for: k).isEmpty { out = ScopeBoxes.make(k, own: true, state: { [weak self] l in guard let self else { return false }; let s = now.map { x in l.isEmpty ? x.d.isEverywhere : l.allSatisfy { Modes.isOn($0, x.d.scopes) } }, some = l.count > 1 && now.contains { x in l.contains { Modes.isOn($0, x.d.scopes) } }; return s.allSatisfy { $0 == s[0] } && !(some && !s[0]) ? s[0] : nil }) { [weak self] l, on in
        guard let self else { return }; for i in now.indices { now[i].d.scopes = l.isEmpty ? (on ? [Modes.everywhere] : []) : l.reduce(now[i].d.scopes) { Modes.turned($1, on, $0, k) } }; let to = now; list?.act { m in try m.recorded { for x in to { _ = try m.offer([x.id], in: x.d.scopes) } } } } + [SideLine()] }
    let h = Toggle("Hide from publishing", isOn: same(\.hidden)); h.changed = { [weak self] on in guard let self else { return }; for i in now.indices { now[i].d.hidden = on }; let ids = now.map(\.id); list?.act { try $0.hide(ids, on) } }; out.append(h)
    let s = NSStackView(views: out); s.orientation = .vertical; s.alignment = .centerX; s.spacing = 8; s.translatesAutoresizingMaskIntoConstraints = false; addSubview(s); for v in out { v.widthAnchor.constraint(equalToConstant: wide - (v is SideLine ? 2 : 32)).isActive = true }
    NSLayoutConstraint.activate([s.topAnchor.constraint(equalTo: topAnchor, constant: 8), s.leadingAnchor.constraint(equalTo: leadingAnchor), s.widthAnchor.constraint(equalToConstant: wide)]); setFrameSize(NSSize(width: wide, height: s.fittingSize.height + 24)) }
  required init?(coder: NSCoder) { nil }
}
