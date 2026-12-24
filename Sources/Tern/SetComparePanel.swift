import AppKit
import FigCodec

/// Two sets of variables side by side: what differs, what only one of them has, or everything.
extension VariableList {
  /// `with`: the set to start with. Without it, the one with the same name, or else the one that shares most names.
  func compare(_ g: GUID, _ with: GUID? = nil) {
    guard let e = engine, let i = groups.firstIndex(where: { $0.id == g }) else { return }; finish(); let w = min(max(bounds.width - 60, 480), 660), p = SetComparePanel(self, e, groups[i], groups, with, NSSize(width: w, height: min(max(bounds.height - 120, 300), 460)))
    Popup.show(TitledPanel("Compare collections", p), from: NSRect(x: bounds.midX - w / 2, y: 20, width: 1, height: 1), in: self, focus: p) }
}

final class SetComparePanel: NSView {
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  private weak var list: VariableList?; private let e: Engine, from: Modes.Group, groups: [Modes.Group]; private var found: [GUID] = [], shown: SetComparison?, turn = 0
  private let pick = Dropdown(help: "Collection to compare with"), part = Segmented([.init("Different"), .init("Only in One"), .init("All")], index: 0, help: "What to show"), note = label("Looking for collections with the same names…", 12, UI.dim), scroll = PanelScroll(), table = CompareTable(); private var use: Button!
  init(_ l: VariableList, _ e: Engine, _ g: Modes.Group, _ all: [Modes.Group], _ with: GUID?, _ size: NSSize) {
    list = l; self.e = e; from = g; groups = all; super.init(frame: NSRect(origin: .zero, size: size)); let w = size.width, h = size.height; table.frame.size.width = w - 2; let (a, b) = table.sides
    let t = label(Self.title(g), 12, UI.ink, .semibold); t.lineBreakMode = .byTruncatingMiddle; t.toolTip = Self.title(g); t.frame = NSRect(x: a, y: 50, width: b - a - 12, height: 16); pick.frame = NSRect(x: b - 8, y: 44, width: w - b - 4, height: 28)
    part.frame = NSRect(x: 12, y: 8, width: 260, height: 28); part.pick = { [weak self] _ in self?.fill() }; pick.isEnabled = false; pick.pick = { [weak self] _ in self?.read() }
    scroll.frame = NSRect(x: 1, y: 78, width: w - 2, height: h - 78 - 48); scroll.documentView = table; scroll.hasVerticalScroller = true; scroll.verticalScroller = SlimScroller(); scroll.scrollerStyle = .overlay; scroll.drawsBackground = false; scroll.automaticallyAdjustsContentInsets = false
    note.frame = NSRect(x: 12, y: h - 32, width: w - 24 - 150, height: 16); use = Button("Use It Instead…", .secondary, help: "Let layers follow the other collection") { [weak self] in guard let self, let l = self.list, self.found.indices.contains(self.pick.index), let i = l.groups.firstIndex(where: { $0.id == g.id }) else { return }; let to = self.found[self.pick.index]; Popup.current?.close(); l.swap(i, to: to) }
    use.frame = NSRect(x: w - 12 - 134, y: h - 38, width: 134, height: 28); use.isEnabled = false; for v in [t, pick, part, scroll, note, use] as [NSView] { addSubview(v) }; table.empty = "Reading…"; table.fit()
    aside({ m, _ in m.rivals(of: g.id).map(\.set) }) { [weak self] l in guard let self else { return }; let shared = Set(l); self.found = l + self.groups.map(\.id).filter { $0 != g.id && !shared.contains($0) }; guard !self.found.isEmpty else { self.note.stringValue = "There is no other collection."; self.table.empty = ""; return }
      self.pick.items = self.found.map { f in self.groups.first { $0.id == f }.map(Self.title) ?? "" }; self.pick.index = with.flatMap { self.found.firstIndex(of: $0) } ?? 0; self.pick.isEnabled = true; self.read() } }
  required init?(coder: NSCoder) { nil }
  private static func title(_ g: Modes.Group) -> String { g.home }
  override func draw(_ r: NSRect) { UI.line.setFill(); for y in [77, bounds.height - 48] { NSRect(x: 1, y: y, width: bounds.width - 2, height: 1).fill() } }
  override func keyDown(with e: NSEvent) { let c = scroll.contentView, d: CGFloat? = [125: CompareTable.tall, 126: -CompareTable.tall, 121: c.bounds.height - 28, 116: 28 - c.bounds.height, 115: -1e6, 119: 1e6][e.keyCode]; guard let d else { return super.keyDown(with: e) }; c.scroll(to: NSPoint(x: 0, y: min(max(c.bounds.minY + d, 0), max(table.frame.height - c.bounds.height, 0)))); scroll.reflectScrolledClipView(c) }

  private func aside<T>(_ f: @escaping (Modes, @escaping () -> Void) -> T, _ then: @escaping (T) -> Void) {
    let e = e, t = Thread { let r = e.shared { pause in f(e.scene.modes) { _ = pause() } }; DispatchQueue.main.async { then(r) } }; t.stackSize = 4 << 20; t.qualityOfService = .userInitiated; t.start() }
  private func read() {
    guard found.indices.contains(pick.index) else { return }; let to = found[pick.index], a = from.id; turn += 1; let mine = turn; aside({ $0.compare(a, to, $1) }) { [weak self] c in guard let self, self.turn == mine else { return }; self.shown = c; self.use.isEnabled = c.rows.contains(where: \.both); self.fill() } }
  private func fill() {
    guard let c = shown else { return }; let k = part.index ?? 0, l = k == 0 ? c.different : k == 1 ? c.alone : c.rows, both = c.shared, d = c.changed, x = c.onlyLeft, y = c.onlyRight
    table.empty = k == 0 ? (both == 0 ? "No variable has the same name in both collections" : "Every variable with the same name has the same value") : k == 1 ? "Both collections have the same names" : "Both collections are empty"; table.show(c, l, all: k == 2)
    note.stringValue = "\(both) name\(both == 1 ? "" : "s") in both" + (both > 0 ? ", \(d == 0 ? "all the same" : "\(d) differ\(d == 1 ? "s" : "")")" : "") + (x > 0 ? " · \(x) only at the left" : "") + (y > 0 ? " · \(y) only at the right" : "") + (c.twice.left > 0 ? " · \(c.twice.left) twice at the left" : "") + (c.twice.right > 0 ? " · \(c.twice.right) twice at the right" : ""); note.toolTip = note.stringValue }
}

/// A line for each mode in which a variable is looked at. Draws only what is in view.
final class CompareTable: NSView {
  static let tall: CGFloat = 28
  private struct Line { let row: SetComparison.Row, k: Int, first: Bool }
  private var lines: [Line] = [], columns: [SetComparison.Column] = []; var empty = ""
  override var isFlipped: Bool { true }
  /// Where the values of the two sets stand.
  var sides: (CGFloat, CGFloat) { let w = bounds.width, a = (w * 0.42).rounded(); return (a, a + ((w - a) / 2).rounded()) }
  func fit() { let h = max(CGFloat(lines.count) * Self.tall + 8, enclosingScrollView?.contentSize.height ?? 0); if frame.height != h { setFrameSize(NSSize(width: frame.width, height: h)) }; needsDisplay = true }
  func show(_ c: SetComparison, _ l: [SetComparison.Row], all: Bool) {
    columns = c.columns; lines = l.flatMap { r -> [Line] in var k = Array(r.cells.indices); if !all, r.both { k = k.filter { !r.cells[$0].same } }; return k.enumerated().map { Line(row: r, k: $1, first: $0 == 0) } }; Tooltip.hide(); hot = nil; fit(); scroll(.zero) }
  private func rect(_ i: Int) -> NSRect { NSRect(x: 0, y: 4 + CGFloat(i) * Self.tall, width: bounds.width, height: Self.tall) }
  override func draw(_ r: NSRect) {
    func text(_ s: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ c: NSColor, _ size: CGFloat = 12, middle: Bool = false) { let p = NSMutableParagraphStyle(); p.lineBreakMode = middle ? .byTruncatingMiddle : .byTruncatingTail; NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size), .foregroundColor: c, .paragraphStyle: p]).draw(in: NSRect(x: x, y: y, width: max(w, 0), height: 16)) }
    guard !lines.isEmpty else { text(empty, 14, 14, bounds.width - 28, UI.dim); return }; let (a, b) = sides, modes = columns.count > 1, name = a - 14 - 8 - (modes ? 84 : 0)
    for i in max(Int((r.minY - 4) / Self.tall), 0)..<min(Int((r.maxY - 4) / Self.tall) + 1, lines.count) { let l = lines[i], q = rect(i), y = q.minY + 6, c = l.row.cells[l.k]
      if i == hot { UI.raised.setFill(); NSBezierPath(roundedRect: q.insetBy(dx: 5, dy: 0), xRadius: 5, yRadius: 5).fill() }
      if l.first { text(l.row.name, 14, y, name, UI.ink, middle: true) }; if modes { text(columns[l.k].name, a - 84, y + 0.5, 76, UI.dim, 11) }
      func value(_ v: Modes.Value?, _ s: String, _ there: Bool, _ x: CGFloat, _ w: CGFloat) { guard there else { text("Not there", x, y, w, UI.faint); return }; var x = x, w = w
        if case .color(let k)? = v { let s = NSRect(x: x, y: q.midY - 8, width: 16, height: 16), p = NSBezierPath(roundedRect: s, xRadius: 4, yRadius: 4); Checker.split(NSColor(k), p, s); UI.popoverEdge.setStroke(); let o = NSBezierPath(roundedRect: s.insetBy(dx: 0.5, dy: 0.5), xRadius: 3.5, yRadius: 3.5); o.stroke(); x += 24; w -= 24 }
        text(v == nil ? "No value" : s.replacingOccurrences(of: "\n", with: " "), x, y, w, c.same || v == nil ? UI.dim : UI.ink) }
      value(c.a, c.left, l.row.a != nil, a, b - a - 12); value(c.b, c.right, l.row.b != nil, b, bounds.width - b - 14) } }
  private func told(_ i: Int) -> String { let l = lines[i], c = l.row.cells[l.k]; func side(_ s: String, _ from: String?, _ there: Bool) -> String { !there ? "Not there" : (s.isEmpty ? "No value" : s) + (from.map { $0 == s || $0 == "Formula" ? "" : ", from " + $0 } ?? "") }; return l.row.name + (columns.count > 1 ? "\n" + columns[l.k].name : "") + "\nLeft: " + side(c.left, c.leftFrom, l.row.a != nil) + "\nRight: " + side(c.right, c.rightFrom, l.row.b != nil) }
  private var hot: Int? { didSet { if hot != oldValue { for i in [oldValue, hot].compactMap({ $0 }) { setNeedsDisplay(rect(i)) } } } }
  override func updateTrackingAreas() { trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)); super.updateTrackingAreas() }
  override func mouseMoved(with e: NSEvent) { let i = Int(((convert(e.locationInWindow, from: nil).y - 4) / Self.tall).rounded(.down)), h = lines.indices.contains(i) ? i : nil; guard h != hot else { return }; hot = h; if let h { Tooltip.schedule(told(h), for: rect(h), in: self) } else { Tooltip.hide() } }
  override func mouseExited(with e: NSEvent) { hot = nil; Tooltip.hide() }
  override func isAccessibilityElement() -> Bool { true }
  override func accessibilityRole() -> NSAccessibility.Role? { .list }
  override func accessibilityLabel() -> String? { "Variables of both collections" }
  override func accessibilityChildren() -> [Any]? { kept(lines.indices.filter { rect($0).intersects(visibleRect) }.map { i in Part(self, .staticText, told(i).replacingOccurrences(of: "\n", with: ", "), { [weak self] in self?.rect(i) ?? .zero }) {} }) }
}
