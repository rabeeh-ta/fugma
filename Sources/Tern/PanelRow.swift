import AppKit
import FigCodec

/// The rows of one list in the panel that are highlighted.
struct RowPick: Equatable { var kind: RowKind, at: Set<Int>, last: Int }

/// One fill, stroke, effect or layout guide in the panel. A press beside its controls highlights it, its left edge moves it, and pictures can be dropped on a paint.
final class PanelRow: NSStackView {
  private(set) var kind = RowKind.fill, at = 0; private(set) weak var editor: Editor?
  /// A picture is over it.
  private(set) var isTarget = false { didSet { if isTarget != oldValue { superview?.needsDisplay = true } } }
  private static let all = NSHashTable<PanelRow>.weakObjects()
  func seat(_ k: RowKind, _ i: Int, _ e: Editor) -> PanelRow {
    kind = k; at = i; editor = e; Self.all.add(self); if k == .fill || k == .stroke { registerForDraggedTypes([.fileURL, .png, .tiff]) }
    setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel(k.title); setAccessibilityChildren(nil)
    setAccessibilityCustomActions([NSAccessibilityCustomAction(name: "Highlight") { [weak self] in guard let self else { return false }; editor?.press(self, []); return true }]); return self }
  static func relight() { for r in all.allObjects { r.superview?.needsDisplay = true } }
  var isLit: Bool { guard let p = editor?.work.rows else { return false }; return p.kind == kind && p.at.contains(at) }

  // MARK: Pictures from outside
  private var paints: PaintList? { kind == .fill ? .fills : kind == .stroke ? .strokes : nil }
  override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { guard paints != nil, Outside.on(s.draggingPasteboard).count == 1 else { return [] }; isTarget = true; return .copy }
  override func draggingUpdated(_ s: NSDraggingInfo) -> NSDragOperation { isTarget ? .copy : [] }
  override func draggingExited(_ s: NSDraggingInfo?) { isTarget = false }
  override func draggingEnded(_ s: NSDraggingInfo) { isTarget = false }
  override func performDragOperation(_ s: NSDraggingInfo) -> Bool { isTarget = false; guard let p = paints, let e = editor, let o = Outside.on(s.draggingPasteboard).first else { return false }; e.fill(e.picked, p, at, from: o); return true }
}

/// What a group of rows does with the pointer: highlighting, and moving a row by the handle at its left edge.
final class RowHand {
  private unowned let group: Group; private var hot: PanelRow?, held: (row: PanelRow, from: NSPoint, many: Bool)?; private(set) var gap: Int?
  init(_ g: Group) { group = g }
  var rows: [PanelRow] { group.arrangedSubviews.compactMap { $0 as? PanelRow } }
  private var moves: Bool { let l = rows; return l.count > 1 && l[0].kind != .guide }
  func row(at p: NSPoint) -> PanelRow? { rows.first { p.y >= $0.frame.minY - 4 && p.y < $0.frame.maxY + 4 } }
  func hover(_ p: NSPoint?) { let r = p.flatMap { row(at: $0) }; if moves, p.map({ $0.x < Group.left }) == true, r != nil { NSCursor.openHand.set() } else if hot != nil, p != nil { NSCursor.arrow.set() }; if r !== hot { hot = r; group.needsDisplay = true } }
  func down(_ p: NSPoint, _ f: NSEvent.ModifierFlags) -> Bool { guard let r = row(at: p), let e = r.editor else { return false }; let many = r.isLit && f.intersection([.command, .shift]).isEmpty; if !many { e.press(r, f) }; held = (r, p, many); return true }
  func drag(_ p: NSPoint) { guard let h = held, moves, h.from.x < Group.left, h.row.isLit, gap != nil || abs(p.y - h.from.y) > 3 else { return }; NSCursor.closedHand.set(); let g = rows.filter { $0.frame.midY > p.y }.count; if g != gap { gap = g; group.needsDisplay = true } }
  func up() {
    defer { held = nil; gap = nil; group.needsDisplay = true }; guard let h = held, let e = h.row.editor else { return }; NSCursor.arrow.set()
    // The top row is the last of the list.
    if let g = gap { e.moveRows(to: rows.count - g) } else if h.many { e.press(h.row, [], only: true) } }
  func draw() {
    let l = rows; for r in l where r.isLit || r.isTarget { UI.tint.setFill(); NSRect(x: 0, y: r.frame.minY - 4, width: group.bounds.width, height: r.frame.height + 8).fill() }
    if moves, let r = held?.row ?? hot { UI.dim.setFill(); for x in 0..<2 { for y in -1...1 { NSBezierPath(ovalIn: NSRect(x: 5 + CGFloat(x) * 4, y: r.frame.midY + CGFloat(y) * 4 - 1, width: 2, height: 2)).fill() } } }
    if let g = gap { let y = g < l.count ? l[g].frame.maxY + 4 : (l.last?.frame.minY ?? 0) - 4; UI.brand.setFill(); NSRect(x: Group.left, y: y - 1, width: group.bounds.width - Group.left - Group.right, height: 2).fill() } }
}

/// Copied rows, while they are what was copied last.
final class RowClip {
  static let kind = NSPasteboard.PasteboardType("local.tern.rows"); private static var current: RowClip?, queue = DispatchQueue(label: "rows")
  let ticket = UUID().uuidString, rows: CopiedRows
  static var ready: RowClip? { current.flatMap { Share.board.string(forType: kind) == $0.ticket ? $0 : nil } }
  init(_ r: CopiedRows) { rows = r }
  static func put(_ r: CopiedRows, _ g: Engine) { let c = RowClip(r), b = Share.board; b.clearContents(); b.setString(c.ticket, forType: kind); current = c; queue.async { g.sync { try? r.pack(g.archive) } } }     // now, as the file may be closed by the time it is pasted
  static func settle() { queue.sync {} }
}

extension Editor {
  func highlight(_ p: RowPick?) { if work.rows != p { work.rows = p; PanelRow.relight() } }
  /// Settings that belong to a row of the panel highlight it.
  func highlight(_ key: String) { let w = key.split(separator: " "); guard w.count == 2, let i = Int(w[1]), let k = [Substring("effect"): RowKind.effect, "guide": .guide][w[0]] else { return }; highlight(RowPick(kind: k, at: [i], last: i)) }
  func press(_ r: PanelRow, _ f: NSEvent.ModifierFlags, only: Bool = false) {
    window.makeFirstResponder(canvas); var p = work.rows.flatMap { $0.kind == r.kind ? $0 : nil } ?? RowPick(kind: r.kind, at: [], last: r.at)
    if f.contains(.shift), !p.at.isEmpty { p.at = Set(min(p.last, r.at)...max(p.last, r.at)) } else { if f.contains(.command) { p.at.formSymmetricDifference([r.at]) } else { p.at = [r.at] }; p.last = r.at }
    highlight(p.at.isEmpty ? nil : p) }
  private func rowStep(_ p: RowPick, _ at: [Int]) { if let l = at.last { highlight(RowPick(kind: p.kind, at: Set(at), last: l)) } else { highlight(nil) } }

  /// These take the keys for layers while rows are highlighted. False when there are none.
  func copyRows() -> Bool {
    guard let p = work.rows, let n = picked.last, let g = engine else { return false }
    do { RowClip.put(try g.sync { try g.scene.copied(p.kind, Array(p.at), of: n) }, g) } catch let r as Refusal { say(r) } catch { NSSound.beep() }; return true }
  func removeRows() -> Bool { guard let p = work.rows, !picked.isEmpty else { return false }; let l = picked; act { g in (try g.scene.remove(p.kind, Array(p.at), of: l), nil) }; highlight(nil); return true }
  func duplicateRows() -> Bool { guard let p = work.rows, !picked.isEmpty else { return false }; let l = picked; var new: [Int]?; act { g in let r = try g.scene.duplicate(p.kind, Array(p.at), of: l); new = r.new; return (r.step, nil) }; if let new { rowStep(p, new) }; return true }
  /// `to`: before which entry of the list.
  func moveRows(to: Int) {
    guard let p = work.rows, !picked.isEmpty else { return }; let l = picked, at = p.at.sorted(); if at == Array(at[0]..<at[0] + at.count), at[0]...at[0] + at.count ~= to { return }
    var now: [Int]?; act { g in let r = try g.scene.move(p.kind, at, to: to, of: l); now = r.now; return (r.step, nil) }; if let now { rowStep(p, now) } }
  /// Puts copied rows on the selected layers. A copied picture takes the place of a highlighted paint. False when it is not about rows.
  func pasteRows() -> Bool {
    let p = work.rows
    if let c = RowClip.ready?.rows {
      guard !picked.isEmpty, let g = engine else { say(Refusal("Select a layer to paste the \(c.kind.title) on")); return true }; if !c.isFrom(g.scene) { RowClip.settle() }
      let l = picked, after = p?.kind == c.kind ? p?.at.max() : nil; var no: [Refusal] = [], done = false
      act { g in let r = try g.scene.paste(c, on: l, after: after, g.archive); no = r.refused; done = true; return (r.step, nil) }; helpers.stayed(no)
      if done, let after { rowStep(p!, (1...c.count).map { after + $0 }) }; return true }
    if let p, let at = p.at.max(), let list = p.kind == .fill ? PaintList.fills : p.kind == .stroke ? .strokes : nil, let o = Outside.on(Share.board).first { fill(picked, list, at, from: o); return true }
    return false }
}
