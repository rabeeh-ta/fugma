import AppKit
import FigCodec

/// What is chosen in the list of styles. All of it is of one kind.
struct StyleChoice { var kind: StyleKind, picks: [StylePick], last: StylePick }

extension StyleDesk {
  /// A folder has another name or place: it stays open or closed.
  func moved(_ k: StyleKind, _ from: [String], to: [String]) { shut[k] = Set((shut[k] ?? []).map { $0.starts(with: from) ? to + $0.dropFirst(from.count) : $0 }) }
}

/// The file's own styles in one drawing, so a file with hundreds of them is as quick as one with five. A click chooses, with Shift a range and with Command one more.
/// The button at the end of a row opens the settings. What is chosen can be dragged to another place or folder.
final class StyleBoard: Control {
  enum Line { case head(StyleKind), row(StyleKind, StyleRow)
    var mark: String { switch self { case .head(let k): return "h \(k)"; case .row(_, .folder(let p, let n, let o)): return "f \(p) \(n) \(o)"; case .row(_, .style(let s, let d)): return "s \(s.id) \(s.name) \(d) \(StyleLook.words(s)) \(s.note)" } } }
  /// Where something that is dragged would go: into a folder, in front of something there, or behind all of it.
  struct Drop: Equatable { var into: [String], before: StylePick?, y: CGFloat?, deep: Int, over: Int?; var isPlace = true }
  static let tall: CGFloat = 28, step: CGFloat = 16
  static func lines(_ d: StyleDesk) -> [Line] { StyleKind.all.flatMap { k -> [Line] in let l = (d.lists[k] ?? []).filter(\.isOwn); return l.isEmpty ? [] : [.head(k)] + SharedStyle.rows(l, shut: d.shut[k] ?? []).map { .row(k, $0) } } }

  /// Where each row is.
  private let places: [StyleKind: [StylePick: Int]]
  private let lines: [Line]; let desk: StyleDesk; private(set) weak var editor: Editor?; private var wants = false
  private var hot: Int? { didSet { if hot != oldValue { needsDisplay = true } } }
  private var held: (row: Int, from: NSPoint, many: Bool)?
  private var drop: Drop? { didSet { if drop != oldValue { needsDisplay = true } } }
  /// The row whose button is held down.
  private var geared: Int?
  private var entry: VariableEntry?
  var open: GUID? { didSet { if open != oldValue { needsDisplay = true } } }
  init(_ l: [Line], _ e: Editor, _ d: StyleDesk) { var at: [StyleKind: [StylePick: Int]] = [:]; for (i, x) in l.enumerated() { if case .row(let k, let r) = x { at[k, default: [:]][r.pick] = i } }; places = at; lines = l; editor = e; desk = d; super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.list); setAccessibilityLabel("Styles") }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: CGFloat(lines.count) * Self.tall) }
  override var clipsToBounds: Bool { get { false } set {} }
  override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); if let e = entry { e.frame.size.width = max(bounds.width - e.frame.minX + 8, 40) } }

  // MARK: Rows
  private func box(_ i: Int) -> NSRect { NSRect(x: -8, y: CGFloat(i) * Self.tall, width: bounds.width + 16, height: Self.tall) }
  private func row(_ i: Int?) -> (kind: StyleKind, row: StyleRow)? { if let i, lines.indices.contains(i), case .row(let k, let r) = lines[i] { return (k, r) }; return nil }
  private func style(_ i: Int?) -> SharedStyle? { if case .style(let s, _)? = row(i)?.row { return s }; return nil }
  private func index(_ k: StyleKind, _ p: StylePick) -> Int? { places[k]?[p] }
  private func at(_ p: NSPoint) -> Int? { let i = Int((p.y / Self.tall).rounded(.down)); return p.y >= 0 && lines.indices.contains(i) ? i : nil }
  func rect(_ id: GUID) -> NSRect? { lines.firstIndex { if case .row(_, .style(let s, _)) = $0 { return s.id == id }; return false }.map(box) }
  /// The folder something is in.
  private func home(_ r: StyleRow) -> [String] { switch r { case .folder(let p, _, _): return Array(p.dropLast()); case .style(let s, _): return s.folders } }
  /// What is chosen and still there.
  var choice: StyleChoice? { desk.chosen.flatMap { c in let l = c.picks.filter { index(c.kind, $0) != nil }; return l.isEmpty ? nil : StyleChoice(kind: c.kind, picks: l, last: c.last) } }
  /// The rows that are chosen, and those that lie in a chosen folder.
  private func marks(_ c: StyleChoice?) -> (own: Set<Int>, inside: Set<Int>) {
    guard let c else { return ([], []) }; let own = Set(c.picks.compactMap { index(c.kind, $0) }); var inside = Set<Int>()
    for p in c.picks { if case .folder(let f) = p, var i = index(c.kind, p) { i += 1; while let r = row(i), r.kind == c.kind, home(r.row).starts(with: f) { inside.insert(i); i += 1 } } }; return (own, inside) }
  private func picked(_ i: Int) -> Bool { marks(choice).own.contains(i) }

  override func draw(_ r: NSRect) {
    let c = choice, m = marks(c), f = UI.font()
    for (i, l) in lines.enumerated() { let b = box(i), y = b.minY, h = b.height; guard b.maxY > r.minY, y < r.maxY else { continue }
      guard case .row(_, let x) = l else { if case .head(let k) = l { write(k.title + " styles", UI.font(11), UI.dim, in: NSRect(x: 0, y: y, width: bounds.width, height: h)) }; continue }
      let on = m.own.contains(i) || m.inside.contains(i), s = style(i), mine = on || s != nil && s?.id == open || drop?.over == i, lights = mine || i == hot, left = CGFloat(x.deep) * Self.step, tool = s != nil && (i == hot || s?.id == open), free = bounds.width - (tool ? 20 : 0)
      if lights { let p = NSBezierPath(roundedRect: b.insetBy(dx: 0, dy: 2), xRadius: UI.radius, yRadius: UI.radius); (!mine ? UI.field : on && !m.own.contains(i) && s?.id != open ? UI.tint.withAlphaComponent(0.5) : UI.tint).setFill(); p.fill(); if drop?.over == i || focused && !wants && c?.last == x.pick { UI.brand.setStroke(); p.stroke() } }
      switch x {
      case .folder(let p, _, let open): symbol(open ? "chevron.down" : "chevron.right", 8, UI.dim)?.paint(in: NSRect(x: left, y: y, width: 16, height: h)); write(p.last ?? "", f, UI.ink, in: NSRect(x: left + 24, y: y, width: free - left - 24, height: h))
      case .style(let s, _): StyleLook.sample(s, NSRect(x: left, y: y + (h - 16) / 2, width: 16, height: 16)); let w = min(width(s.title, f), free - left - 24); write(s.title, f, UI.ink, in: NSRect(x: left + 24, y: y, width: w + 1, height: h))
        if s.kind == .text, free - left - 24 - w > 40 { let z = s.text, n = Field.text(Double(z.size)) + (z.line.units == 1 ? "/" + Field.text(Double(z.line.value)) : ""); write("· " + n, UI.font(11), UI.dim, in: NSRect(x: left + 24 + w + 5, y: y, width: free - left - 24 - w - 5, height: h)) }
        if tool { symbol("slider.horizontal.3", 12, UI.ink)?.paint(in: gear(i)) } } }
    if let d = drop, let y = d.y { UI.brand.setFill(); NSRect(x: CGFloat(d.deep) * Self.step, y: y - 1, width: bounds.width - CGFloat(d.deep) * Self.step, height: 2).fill() } }
  /// The button at the end of a style's row.
  private func gear(_ i: Int) -> NSRect { NSRect(x: bounds.width - 18, y: box(i).minY, width: 24, height: Self.tall) }

  // MARK: The mouse
  override func mouseMoved(with e: NSEvent) { guard !isCovered, entry == nil else { hot = nil; return }; let p = convert(e.locationInWindow, from: nil), i = at(p); hot = row(i) == nil ? nil : i
    let t = style(hot).map { gear(hot!).contains(p) ? "Edit style" : $0.note.isEmpty ? StyleLook.words($0) : $0.note }; if t != toolTip { toolTip = t; Tooltip.hide(); if let h = hot, let t { Tooltip.schedule(t, for: box(h), in: self) } } }
  override func mouseEntered(with e: NSEvent) { mouseMoved(with: e) }
  override func mouseExited(with e: NSEvent) { hot = nil; toolTip = nil; super.mouseExited(with: e) }
  override func mouseDown(with e: NSEvent) {
    settle(); Tooltip.hide(); held = nil; geared = nil; let p = convert(e.locationInWindow, from: nil); guard let i = at(p), let r = row(i) else { desk.chosen = nil; needsDisplay = true; return }; focus()
    if style(i) != nil, gear(i).contains(p) { geared = i; return }
    if case .folder(let f, _, _) = r.row, p.x < CGFloat(r.row.deep) * Self.step + 20 { fold(r.kind, f); return }
    if e.clickCount == 2 { if let s = style(i) { edit(s) } else if case .folder(let f, _, _) = r.row { fold(r.kind, f) }; return }
    let f = e.modifierFlags.intersection([.shift, .command]), many = f.isEmpty && picked(i); if !many { choose(i, f) }; held = (i, p, many) }
  override func mouseDragged(with e: NSEvent) {
    guard let h = held, let k = row(h.row)?.kind, let c = choice, c.kind == k, marks(c).own.contains(h.row) else { return }; let p = convert(e.locationInWindow, from: nil); guard drop != nil || abs(p.y - h.from.y) > 3 else { return }
    autoscroll(with: e); hot = nil; NSCursor.closedHand.set(); drop = spot(p, k, c) }
  override func mouseUp(with e: NSEvent) {
    if let i = geared { geared = nil; if gear(i).contains(convert(e.locationInWindow, from: nil)), let s = style(i) { edit(s) }; return }
    defer { held = nil; drop = nil }; guard let h = held else { return }; guard let d = drop, let c = choice else { if h.many, row(h.row) != nil { choose(h.row, []) }; return }; NSCursor.arrow.set(); if d.isPlace { move(c, d.into, d.before) } }
  /// The place under the pointer. The middle of a folder is the folder itself; the edges of a row are in front of it and behind it.
  private func spot(_ p: NSPoint, _ k: StyleKind, _ c: StyleChoice) -> Drop? {
    let l = lines.indices.filter { row($0)?.kind == k }; guard let a = l.first, let z = l.last else { return nil }; let y = p.y, t = Self.tall
    func fits(_ d: Drop) -> Drop? { c.picks.contains { if case .folder(let f) = $0 { return d.into.starts(with: f) }; return false } ? Drop(into: [], before: nil, y: nil, deep: 0, over: nil, isPlace: false) : d }
    if y >= CGFloat(z + 1) * t { return Drop(into: [], before: nil, y: CGFloat(z + 1) * t, deep: 0, over: nil) }
    let i = min(max(Int((y / t).rounded(.down)), a), z), r = row(i)!.row, part = y / t - CGFloat(i), up = home(r), front = Drop(into: up, before: r.pick, y: CGFloat(i) * t, deep: r.deep, over: nil)
    func behind() -> Drop { let next = l.first { $0 > i && !home(row($0)!.row).starts(with: up + (r.isFolder ? [r.last] : ["\u{0}"])) }.flatMap { row($0)!.row }; return Drop(into: up, before: next.flatMap { home($0) == up ? $0.pick : nil }, y: CGFloat(i + 1) * t, deep: r.deep, over: nil) }
    guard case .folder(let f, _, let open) = r else { return fits(part < 0.5 ? front : behind()) }
    if part < 0.25 { return fits(front) }; if part > 0.75 { return fits(open ? Drop(into: f, before: row(i + 1)?.row.pick, y: CGFloat(i + 1) * t, deep: f.count, over: nil) : behind()) }
    return fits(Drop(into: f, before: nil, y: nil, deep: f.count, over: i)) }
  override func rightMouseDown(with e: NSEvent) {
    settle(); let p = convert(e.locationInWindow, from: nil); guard let i = at(p), row(i) != nil else { return }; focus(); if !picked(i) { choose(i, []) }; Tooltip.hide(); ContextMenu.show(menu(NSRect(origin: p, size: NSSize(width: 1, height: 1))), at: e, in: self) }

  // MARK: Choosing
  func focus() { wants = true; window?.makeFirstResponder(self) }
  override var acceptsFirstResponder: Bool { takesFocus || wants }
  /// Work on the canvas ends the choice; menus and windows that open for it don't.
  override func resignFirstResponder() -> Bool { DispatchQueue.main.async { [weak self] in guard let self, let e = editor, let w = window, w.firstResponder === e.canvas else { return }; wants = false; desk.chosen = nil; needsDisplay = true }; return super.resignFirstResponder() }
  private func choose(_ i: Int, _ f: NSEvent.ModifierFlags) {
    guard let (k, r) = row(i) else { return }; var c = choice.flatMap { $0.kind == k ? $0 : nil } ?? StyleChoice(kind: k, picks: [], last: r.pick)
    if f.contains(.shift), !c.picks.isEmpty, let a = index(k, c.last) { c.picks = (min(a, i)...max(a, i)).compactMap { row($0)?.row.pick } }
    else { if f.contains(.command) { if let at = c.picks.firstIndex(of: r.pick) { c.picks.remove(at: at) } else { c.picks.append(r.pick) } } else { c.picks = [r.pick] }; c.last = r.pick }
    desk.chosen = c.picks.isEmpty ? nil : c; needsDisplay = true }
  private func fold(_ k: StyleKind, _ p: [String]) { var s = desk.shut[k] ?? []; if s.remove(p) == nil { s.insert(p) }; desk.shut[k] = s; editor?.pagePanel?.show() }
  private func edit(_ s: SharedStyle) { Tooltip.hide(); if open == s.id { SideWindow.current?.close() } else { editor?.edit(style: s, s.kind.slot) } }

  // MARK: What can be done
  func menu(_ r: NSRect) -> [MenuEntry] {
    guard let c = choice, let e = editor else { return [] }; let one = c.picks.count == 1 ? row(index(c.kind, c.picks[0])) : nil, new = MenuEntry("Add new folder") { [weak self] in self?.group() }
    switch one?.row {
    case .folder(let p, _, _)?: return [new, MenuEntry("Rename") { [weak self] in self?.rename(c.kind, p) }, .separator, MenuEntry("Delete", destructive: true) { [weak self] in self?.remove() }]
    case .style(let t, _)?: return [new, MenuEntry("Edit style") { [weak self] in self?.edit(t) }, MenuEntry("Copy style", shortcut: "⌘C") { [weak self] in self?.copy(nil) }, MenuEntry("Duplicate style") { [weak self] in self?.copy() }, .separator] + e.searches(t, self, r) + [.separator, MenuEntry("Delete style", destructive: true) { [weak self] in self?.remove() }]
    case nil: return [new, MenuEntry("Copy style", shortcut: "⌘C") { [weak self] in self?.copy(nil) }, MenuEntry("Duplicate style") { [weak self] in self?.copy() }, .separator, MenuEntry("Delete style", destructive: true) { [weak self] in self?.remove() }] } }
  /// Puts what is chosen in a folder, whose name is there to type over at once.
  func group() {
    guard let c = choice else { return }; var to: [String] = []; editor?.styled { g in let r = try g.scene.group(styles: c.picks, c.kind); to = r.1; return (r.0, nil) }; guard !to.isEmpty else { return }
    desk.chosen = StyleChoice(kind: c.kind, picks: [.folder(to)], last: .folder(to)); desk.naming = (c.kind, to) }
  private func move(_ c: StyleChoice, _ into: [String], _ before: StylePick?) {
    var now: [StylePick] = []; editor?.styled { g in let r = try g.scene.move(styles: c.picks, c.kind, into: into, before: before); now = r.1; return (r.0, nil) }; guard !now.isEmpty else { return }
    for (a, b) in zip(c.picks, now) { if case .folder(let x) = a, case .folder(let y) = b, x != y { desk.moved(c.kind, x, to: y) } }
    if !into.isEmpty { desk.shut[c.kind]?.subtract((1...into.count).map { Array(into.prefix($0)) }) }     // it can be seen where it went
    desk.chosen = StyleChoice(kind: c.kind, picks: now, last: now[c.picks.firstIndex(of: c.last) ?? 0]) }
  private func copy() {
    guard let c = choice else { return }; var new: [GUID] = []; editor?.styled { g in let r = try g.scene.duplicate(styles: c.picks, c.kind); new = r.1.map(\.id); return (r.0, nil) }; guard let l = new.last else { return }
    desk.chosen = StyleChoice(kind: c.kind, picks: new.map { .style($0) }, last: .style(l)) }
  private func remove() {
    guard let c = choice else { return }; var n = 0; editor?.styled { g in let r = try g.scene.delete(styles: c.picks, c.kind); n = r.1; return (r.0, nil) }; guard n > 0 else { return }; desk.chosen = nil
    if let r = editor?.root { Toast.show(n == 1 ? "Style deleted. Layers keep their look." : "\(n) styles deleted. Layers keep their look.", .done, in: r) } }

  /// The folder that was just made gets its name once the list shows it.
  func name() { guard let n = desk.naming, index(n.kind, .folder(n.path)) != nil else { return }; desk.naming = nil; DispatchQueue.main.async { [weak self] in self?.rename(n.kind, n.path) } }
  func rename(_ k: StyleKind, _ p: [String]) {
    guard let i = index(k, .folder(p)), window != nil else { return }; entry?.end(); hot = nil; if bounds.width < 40 { enclosingScrollView?.layoutSubtreeIfNeeded() }; let b = box(i), x = CGFloat(p.count - 1) * Self.step + 17, t = VariableEntry(p.last ?? "", "Name of the folder"); t.frame = NSRect(x: x, y: b.minY + 2, width: bounds.width - x + 8, height: 24); entry = t; addSubview(t); scrollToVisible(b); t.begin()
    t.done = { [weak self, weak t] s in t?.removeFromSuperview(); guard let self else { return }; entry = nil; if window?.firstResponder === window { focus() }; needsDisplay = true
      guard let s, s != p.last, s.contains(where: { $0 != "/" && !$0.isWhitespace }) else { return }; var to: [String] = []; editor?.styled { g in let r = try g.scene.rename(folder: p, k, to: s); to = r.1; return (r.0, nil) }; guard !to.isEmpty else { return }
      desk.moved(k, p, to: to); desk.chosen = StyleChoice(kind: k, picks: [.folder(to)], last: .folder(to)) } }

  // MARK: The keyboard
  override func keyDown(with e: NSEvent) {
    let c = choice, f = e.modifierFlags.intersection([.shift, .option, .command]), here = c.flatMap { index($0.kind, $0.last) }
    func step(_ d: Int) { var i = (here ?? (d > 0 ? -1 : lines.count)) + d; while lines.indices.contains(i), row(i) == nil { i += d }; guard lines.indices.contains(i) else { return }
      if f == .shift, let k = c?.kind { guard row(i)?.kind == k, let p = row(i)?.row.pick, var c else { return }; if c.picks.contains(p) { c.picks.removeAll { $0 == c.last } } else { c.picks.append(p) }; c.last = p; desk.chosen = c; needsDisplay = true } else { choose(i, []) }; scrollToVisible(box(i)) }
    /// One place up or down in its folder.
    func shift(_ d: Int) { guard let c, let i = here, let r = row(i)?.row else { return }; let kin = lines.indices.filter { row($0).map { $0.kind == c.kind && home($0.row) == home(r) } == true }; guard let k = kin.firstIndex(of: i), kin.indices.contains(k + d) else { return }
      move(StyleChoice(kind: c.kind, picks: [r.pick], last: r.pick), home(r), d < 0 ? row(kin[k - 1])?.row.pick : kin.indices.contains(k + 2) ? row(kin[k + 2])?.row.pick : nil) }
    switch e.keyCode {
    case 125 where f == .option: shift(1); case 126 where f == .option: shift(-1); case 125: step(1); case 126: step(-1)
    case 123, 124: if let i = here, let (k, r) = row(i) { if case .folder(let p, _, let open) = r, open == (e.keyCode == 123) { fold(k, p) } else if e.keyCode == 123, let up = index(k, .folder(home(r))) { choose(up, []) } }
    case 36, 76, 49: if let i = here { if let s = style(i) { edit(s) } else if case .folder(let p, _, _)? = row(i)?.row { if e.keyCode == 49 { fold(row(i)!.kind, p) } else { rename(row(i)!.kind, p) } } }
    case 51, 117: remove()
    case 53: if drop != nil { drop = nil; held = nil; NSCursor.arrow.set() } else if c != nil { desk.chosen = nil; needsDisplay = true } else { editor?.window.makeFirstResponder(editor?.canvas) }
    default: super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { guard let c = choice, let s = style(index(c.kind, c.last)) else { return false }; edit(s); return true }
  override func accessibilityChildren() -> [Any]? { kept(lines.indices.compactMap { i in guard let (k, r) = row(i) else { return nil }
    switch r { case .folder(let p, let n, let open): return Part(self, .button, "\(p.joined(separator: " / ")), folder with \(n) \(n == 1 ? "style" : "styles"), \(open ? "open" : "closed")", { [weak self] in self?.box(i) ?? .zero }) { [weak self] in self?.fold(k, p) }
    case .style(let s, _): return Part(self, .button, s.name + ", " + StyleLook.words(s), { [weak self] in self?.box(i) ?? .zero }) { [weak self] in self?.edit(s) } } }) }

  // For the test driver
  func chooseAll() { guard let (k, r) = lines.indices.lazy.compactMap({ self.row($0) }).first else { return }; focus(); desk.chosen = StyleChoice(kind: k, picks: lines.indices.compactMap { i in row(i).flatMap { $0.kind == k ? $0.row.pick : nil } }, last: r.pick); needsDisplay = true }
  var count: Int { lines.filter { if case .row = $0 { return true }; return false }.count }
  /// The middle of the n-th row, folders counted and heads not, or of its button. `part` is how far down in the row.
  func point(_ n: Int, part: CGFloat = 0.5, gear g: Bool = false) -> NSPoint? { let l = lines.indices.filter { row($0) != nil }; guard l.indices.contains(n) else { return nil }; let b = box(l[n]); return convert(NSPoint(x: g ? gear(l[n]).midX : 60, y: b.minY + b.height * part), to: nil) }
  func chevron(_ n: Int) -> NSPoint? { let l = lines.indices.filter { row($0) != nil }; guard l.indices.contains(n) else { return nil }; return convert(NSPoint(x: CGFloat(row(l[n])!.row.deep) * Self.step + 8, y: box(l[n]).midY), to: nil) }
  var report: String { let m = marks(choice); return lines.enumerated().map { i, l in switch l { case .head(let k): return "[\(k.title)]"; case .row(_, let r): let t = { if case .folder(let p, let n, let o) = r { return "\(o ? "v" : ">") \(p.last ?? "") (\(n))" }; return style(i)?.title ?? "" }(); return String(repeating: "  ", count: r.deep) + t + (m.own.contains(i) ? " *" : m.inside.contains(i) ? " +" : "") } }.joined(separator: " | ") }
}

private extension StyleRow {
  var isFolder: Bool { if case .folder = self { return true }; return false }
  var last: String { if case .folder(let p, _, _) = self { return p.last ?? "" }; return "" }
}
