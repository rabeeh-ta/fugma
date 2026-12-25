import AppKit
import FigCodec

/// The rows or columns of a grid that are picked. Their labels on the canvas and their list in the panel share them. They go when something else is selected.
final class TrackDesk {
  unowned let editor: Editor; private(set) lazy var view = TrackView(self); private let lists = NSHashTable<TrackList>.weakObjects()
  private(set) weak var grid: Node?; private(set) var rows = false, ids: Set<GUID> = []; private var last: GUID?
  init(_ e: Editor) { editor = e }
  func join(_ l: TrackList) { lists.add(l) }
  static func all(_ n: Node, _ rows: Bool) -> [Lattice.Track] { rows ? n.gridRows : n.gridColumns }
  static func title(_ rows: Bool, _ i: Int) -> String { (rows ? "Row " : "Column ") + String(i + 1) }

  // MARK: Which
  /// Where the picked ones are now.
  func picked(_ n: Node, _ r: Bool) -> [Int] { guard n === grid, r == rows, !ids.isEmpty else { return [] }; let l = Self.all(n, r); return l.indices.filter { ids.contains(l[$0].id) } }
  /// The picked ones when this is one of them, and otherwise only this one.
  func along(_ n: Node, _ r: Bool, _ i: Int) -> [Int] { let l = picked(n, r); return l.contains(i) ? l : [i] }
  /// ⌘ adds one or takes it away, ⇧ picks everything up to it.
  func pick(_ n: Node, _ r: Bool, _ i: Int, _ f: NSEvent.ModifierFlags = []) {
    let l = Self.all(n, r); guard l.indices.contains(i) else { return }; var now = picked(n, r)
    if f.contains(.shift), !now.isEmpty, let from = l.firstIndex(where: { $0.id == last }) { now = Array(min(from, i)...max(from, i)) }
    else { if f.contains(.command) { if let k = now.firstIndex(of: i) { now.remove(at: k) } else { now.append(i) } } else { now = [i] }; last = l[i].id }
    set(n, r, now) }
  func set(_ n: Node, _ r: Bool, _ at: [Int]) { let l = Self.all(n, r); editor.highlight(nil); grid = n; rows = r; ids = Set(at.filter(l.indices.contains).map { l[$0].id }); if !ids.contains(last ?? 0) { last = at.last.map { l[$0].id } }; relight() }
  @discardableResult func clear() -> Bool { guard !ids.isEmpty else { return false }; ids = []; last = nil; relight(); return true }
  private func relight() { view.needsDisplay = true; for l in lists.allObjects { l.needsDisplay = true } }
  /// After every change, and whenever something else is selected.
  func refresh() {
    if !ids.isEmpty { let l = editor.picked; if l.count == 1, l[0] === grid, l[0].isGrid { let has = Set(Self.all(l[0], rows).map(\.id)); if !ids.isSubset(of: has) { ids.formIntersection(has); relight() } } else { clear() } }
    view.refresh() }

  // MARK: What they are
  static func word(_ t: Lattice.Track) -> String { switch t.kind { case .fixed: return Field.text(Double(t.value)); case .flex: return Field.text(Double(t.value)) + "fr"; case .hug: return "Hug" } }
  /// 120, 2fr, Auto or A for one share of the space, Hug. nil when it is none of these.
  static func read(_ s: String) -> (kind: Lattice.Kind, value: CGFloat?)? {
    let t = s.trimmingCharacters(in: .whitespaces).lowercased(); if ["auto", "a", "fill"].contains(t) { return (.flex, 1) }; if t == "hug" { return (.hug, nil) }
    if t.hasSuffix("fr") { return Field.evaluate(String(t.dropLast(2))).flatMap { $0 > 0 ? (.flex, CGFloat($0)) : nil } }
    return Field.evaluate(t).flatMap { $0 >= 0 ? (.fixed, CGFloat($0)) : nil } }
  func size(_ n: Node, _ r: Bool, _ i: Int, _ k: Lattice.Kind, _ v: CGFloat?) { editor.apply(flow: n, [.tracks(row: r, along(n, r, i), k, v)]) }
  func type(_ n: Node, _ r: Bool, _ i: Int, _ s: String) { guard let q = Self.read(s) else { NSSound.beep(); return }; size(n, r, i, q.kind, q.value) }
  /// How they get their size. The one all of them have is marked.
  func ways(_ n: Node, _ r: Bool, _ i: Int) -> [MenuEntry] {
    let l = Self.all(n, r), kinds = Set(along(n, r, i).compactMap { l.indices.contains($0) ? l[$0].kind : nil })
    return [(Lattice.Kind.fixed, r ? "Fixed height" : "Fixed width", "ruler"), (.hug, "Hug contents", "arrow.down.right.and.arrow.up.left"), (.flex, "Fill container", "arrow.up.left.and.arrow.down.right")].map { k, t, icon in
      MenuEntry(t, icon: icon, checked: kinds == [k]) { [weak self] in if kinds != [k] { self?.size(n, r, i, k, nil) } } } }
  func menu(_ n: Node, _ r: Bool, _ i: Int) -> [MenuEntry] {
    let l = along(n, r, i), word = r ? "row" : "column", many = l.count > 1
    return ways(n, r, i) + [.separator, MenuEntry(r ? "Add row above" : "Add column to the left") { [weak self] in self?.add(n, r, l[0]) }, MenuEntry(r ? "Add row below" : "Add column to the right") { [weak self] in self?.add(n, r, l[l.count - 1] + 1) },
      .separator, MenuEntry(many ? "Delete \(word)s" : "Delete \(word)", shortcut: "⌫") { [weak self] in self?.remove(n, r, l) }] }

  // MARK: Adding, deleting, moving
  func add(_ n: Node, _ r: Bool, _ at: Int) { let k = Editor.refusals; editor.act { g in (try g.scene.addTrack(rows: r, at: at, of: n), nil) }; if k == Editor.refusals { set(n, r, [at]) } }
  func remove(_ n: Node, _ r: Bool, _ l: [Int]) { let k = Editor.refusals; editor.act { g in (try g.scene.removeTracks(l, rows: r, of: n), nil) }; if k == Editor.refusals { clear() } }
  func move(_ n: Node, _ r: Bool, _ l: [Int], to: Int) { var now: [Int]?; editor.act { g in let m = try g.scene.moveTracks(l, rows: r, to: to, of: n); now = m.now; return (m.step, nil) }; if let now { set(n, r, now) } }
  /// Delete with rows or columns picked. False when there are none, so that the layers go.
  func removePicked() -> Bool { guard let n = grid, editor.picked.count == 1, editor.picked[0] === n else { return false }; let l = picked(n, rows); guard !l.isEmpty else { return false }; remove(n, rows, l); return true }
}
