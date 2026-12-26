import AppKit
import FigCodec

/// A colour variable or a colour style of the file, for the list in the picker.
struct LibraryEntry {
  let id: GUID, set: String, name: String, color: NSColor?, paint: Paint?, note: String, away: Bool, style: SharedStyle?, about: Modes.About?; var uses: Set<String> = []
  var isStyle: Bool { style != nil }
  var folder: String { name.split(separator: "/").dropLast().map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " / ") }
  var title: String { FieldVariable.short(name) }
  /// Styles go anywhere, variables where they are offered. The one that is there `now` stays in the list.
  func fits(_ use: String?, _ now: GUID?) -> Bool { isStyle || id == now || use.map(uses.contains) ?? true }
  func has(_ w: String) -> Bool { name.localizedCaseInsensitiveContains(w) || words.localizedCaseInsensitiveContains(w) || about?.source?.localizedCaseInsensitiveContains(w) == true || note.localizedCaseInsensitiveContains(w) }
  var words: String { if let a = about { return a.brief }; return color.map { ColourCode.text($0.parts, $0.alphaComponent, .hex) } ?? (paint?.isGradient == true ? "Gradient" : style != nil ? "Image" : "No color") }
  private static var last: [LibraryEntry] = []; private static weak var of: Engine?
  /// Reads them beside the window. What was read last is given at once, so the list never opens empty twice.
  static func read(_ e: Editor, _ at: Node?, styles: Bool, _ then: @escaping ([LibraryEntry]) -> Void) {
    guard let g = e.engine else { return }; if of === g { let l = last; DispatchQueue.main.async { then(styles ? l : l.filter { !$0.isStyle }) } } else { last = [] }
    let t = Thread {
      let l = g.shared { pause -> [LibraryEntry] in
        var out = g.scene.modes.choices([.color], at: at) { _ = pause() }.map { c -> LibraryEntry in let a = c.about; var k: NSColor?; if case .color(let q)? = a.value { k = NSColor(q) }; return LibraryEntry(id: a.id, set: a.home, name: a.name, color: k, paint: nil, note: a.note, away: a.library, style: nil, about: a, uses: c.uses) }
        g.scene.readyStyles(); for s in g.scene.sharedStyles(.fill) { let p = s.paints.last(where: \.visible) ?? s.paints.last; out.append(LibraryEntry(id: s.id, set: s.isOwn ? "Styles" : "Styles of other files", name: s.name, color: p?.type == 0 ? NSColor(p!.color).withAlphaComponent(p!.opacity) : nil, paint: p, note: s.note, away: !s.isOwn, style: s, about: nil)) }
        return out }
      DispatchQueue.main.async { [weak e] in guard e?.engine === g else { return }; last = l; of = g; then(styles ? l : l.filter { !$0.isStyle }) } }
    t.stackSize = 4 << 20; t.qualityOfService = .userInitiated; t.start() }
}

extension PickSpot {
  /// Where the colour goes, as variables name the places they are offered for. Nil when that is not one place.
  var use: String? { if let p = paint { return p.list == .strokes ? "STROKE" : node.map(Modes.fill(of:)) }; return role.contains("effect") ? "EFFECT_COLOR" : nil }
}

/// Every style and variable that can give a colour: searched, by set, as a list or as swatches.
final class LibraryTab: NSView, NSTextFieldDelegate {
  let input = NSTextField()
  var now: GUID? { didSet { if now != oldValue { fill() } } }
  private let list = QuickScroll(), grid = SwatchGrid(), slide = PanelScroll(), sets = Dropdown(help: "Which set to show"), look: Segmented, use: (LibraryEntry) -> Void; private weak var editor: Editor?; private let spot: PickSpot
  private var all: [LibraryEntry] = [], read = false, others = false, lines: [LibraryEntry?] = [], heads: [Int: String] = [:]; private static var only: String?
  private static var tiles: Bool { get { Share.store.bool(forKey: "libraryTiles") } set { Share.store.set(newValue, forKey: "libraryTiles") } }
  override var isFlipped: Bool { true }
  init(_ e: Editor, now: GUID?, _ s: PickSpot, use: @escaping (LibraryEntry) -> Void) {
    editor = e; self.now = now; spot = s; self.use = use; look = Segmented([.init(icon: "list.bullet", help: "List"), .init(icon: "square.grid.2x2", help: "Swatches")], index: Self.tiles ? 1 : 0, help: "List or swatches"); super.init(frame: NSRect(x: 0, y: 0, width: 238, height: 430))
    input.isBordered = false; input.drawsBackground = false; input.focusRingType = .none; input.font = UI.font(11); input.textColor = UI.ink; input.delegate = self; input.cell?.isScrollable = true; input.cell?.wraps = false
    input.placeholderAttributedString = NSAttributedString(string: "Search", attributes: [.font: UI.font(11), .foregroundColor: UI.dim]); input.setAccessibilityLabel("Find a style or variable"); input.frame = NSRect(x: 39, y: 12, width: 188, height: 17); addSubview(input)
    sets.frame = NSRect(x: 15, y: 48, width: 140, height: 24); addSubview(sets); look.frame = NSRect(x: 163, y: 48, width: 60, height: 24); addSubview(look)
    sets.pick = { [weak self] i in guard let self else { return }; Self.only = i == 0 ? nil : sets.items[i]; fill() }; look.pick = { [weak self] i in Self.tiles = i == 1; self?.fill() }
    let r = NSRect(x: 0, y: 80, width: 238, height: 350); list.frame = r; addSubview(list); slide.frame = r; slide.drawsBackground = false; slide.hasVerticalScroller = true; slide.verticalScroller = SlimScroller(); slide.scrollerStyle = .overlay; slide.documentView = grid; addSubview(slide)
    let l = list.list; l.sticky = true; l.name = "Styles and variables"; l.make = { [weak self] in self?.row($0) ?? QuickRow() }; l.act = { [weak self] i in guard let self, lines.indices.contains(i), let x = lines[i] else { return }; use(x) }
    l.help = { [weak self] i in self?.lines[i].map(Self.help) }; l.tool = { [weak self] i in self?.lines[i].flatMap { self?.edits($0) }.map { _ in "pencil" } }; l.toolRun = { [weak self] i in self?.lines[i].flatMap { self?.edits($0) }?() }
    grid.use = { [weak self] in self?.use($0) }; grid.help = Self.help; fill() }
  required init?(coder: NSCoder) { nil }
  override func draw(_ r: NSRect) { if let m = UI.symbol("magnifyingglass", 11, UI.dim) { m.paint(in: NSRect(x: 11, y: 8, width: 24, height: 24)) }; UI.line.setFill(); NSRect(x: 0, y: 39, width: bounds.width, height: 1).fill() }
  private static func help(_ x: LibraryEntry) -> String { if let a = x.about { return a.told }; return [x.name, x.words, x.note].filter { !$0.isEmpty }.joined(separator: "\n") }
  /// What the pencil does. Things from other files are changed there.
  private func edits(_ x: LibraryEntry) -> (() -> Void)? {
    guard let e = editor, !x.away else { return nil }
    if x.style == nil { return { [weak e] in PaintWindow.current?.close(); e?.modes.show(variable: x.id) } }
    guard x.id == now, let p = spot.paint else { return nil }; return { [weak e] in guard let e else { return }; PaintWindow.current?.close(); StyleDesk.of(e)?.open = (x.id, p.list == .fills ? .fill : .stroke); e.rebuild() } }
  /// `others`: the file has more, which are not for this place.
  func show(_ l: [LibraryEntry], others: Bool, read r: Bool) { all = l; self.others = others; read = r; fill() }
  private func fill() {
    var names: [String] = []; for x in all where !names.contains(x.set) { names.append(x.set) }; sets.items = ["All libraries"] + names; if let o = Self.only, let i = names.firstIndex(of: o) { sets.index = i + 1 } else { sets.index = 0 }
    let only = sets.index == 0 ? nil : names[sets.index - 1], w = FileSearch.split(input.stringValue), l = all.filter { x in (only == nil || x.set == only) && w.allSatisfy(x.has) }
    lines = []; heads = [:]; var last: String?, parts: [(String, [LibraryEntry])] = []
    for x in l { let t = only == nil ? x.set + (x.folder.isEmpty ? "" : " · " + x.folder) : x.folder; if t != last { if !t.isEmpty { heads[lines.count] = t; lines.append(nil) }; parts.append((t, [])); last = t }; lines.append(x); parts[parts.count - 1].1.append(x) }
    let tiles = Self.tiles; list.isHidden = tiles; slide.isHidden = !tiles; let none = !read && all.isEmpty ? "Reading the file…" : all.isEmpty ? others ? "Nothing is offered for this place. A variable’s details say where it is." : "No color styles or variables yet. Make one with +." : "Nothing with that name."
    if tiles { grid.empty = none; grid.now = now; grid.parts = parts; grid.frame = NSRect(x: 0, y: 0, width: 238, height: max(grid.tall, 350)) }
    else { list.list.empty = none; list.list.set(lines.map { $0 == nil ? .header : .item }); if let i = lines.firstIndex(where: { $0 != nil && (w.isEmpty ? $0!.id == now : true) }) { list.list.hot = i; list.list.show(i) } } }
  private func row(_ i: Int) -> QuickRow {
    guard lines.indices.contains(i) else { return QuickRow() }; guard let x = lines[i] else { return QuickRow(title: heads[i] ?? "") }
    var q = QuickRow(title: x.title, detail: x.words, words: FileSearch.split(input.stringValue)); q.checked = x.id == now; if let c = x.color ?? x.paint?.stops.first.map({ NSColor($0.0) }) { q.swatch = c.seen(in: Desk.profile); q.round = x.isStyle } else { q.icon = x.isStyle ? "photo" : "function" }; return q }
  func controlTextDidChange(_ n: Notification) { fill() }
  func control(_ c: NSControl, textView t: NSTextView, doCommandBy s: Selector) -> Bool {
    switch s { case #selector(moveUp(_:)): list.list.step(-1); case #selector(moveDown(_:)): list.list.step(1); case #selector(insertNewline(_:)): if Self.tiles { if let x = grid.parts.first?.1.first, !input.stringValue.isEmpty { use(x) } } else { list.list.choose() }; case #selector(cancelOperation(_:)): window?.close(); default: return false }; return true }
}

/// Swatches under their headings. Draws only what is in view.
final class SwatchGrid: NSView {
  var parts: [(String, [LibraryEntry])] = [] { didSet { measure(); needsDisplay = true } }; var now: GUID?, empty = "", use: (LibraryEntry) -> Void = { _ in }, help: (LibraryEntry) -> String = { $0.name }
  private var tops: [CGFloat] = []; private var hot: (Int, Int)? { didSet { needsDisplay = true } }; private(set) var tall: CGFloat = 0; private let across = 9, step: CGFloat = 24
  override var isFlipped: Bool { true }
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  private func measure() { var y: CGFloat = 4; tops = parts.map { p in let t = y; y += (p.0.isEmpty ? 4 : 26) + CGFloat((p.1.count + across - 1) / across) * step + 4; return t }; tall = y + 6; hot = nil }
  private func rect(_ i: Int, _ k: Int) -> NSRect { NSRect(x: 15 + CGFloat(k % across) * step, y: tops[i] + (parts[i].0.isEmpty ? 4 : 26) + CGFloat(k / across) * step, width: 16, height: 16) }
  private func at(_ e: NSEvent) -> (Int, Int)? { let p = convert(e.locationInWindow, from: nil); guard let i = tops.lastIndex(where: { $0 <= p.y }) else { return nil }; return parts[i].1.indices.first { rect(i, $0).insetBy(dx: -3, dy: -3).contains(p) }.map { (i, $0) } }
  override func draw(_ r: NSRect) {
    let cut = NSMutableParagraphStyle(); cut.lineBreakMode = .byTruncatingTail
    if parts.isEmpty { NSAttributedString(string: empty, attributes: [.font: UI.font(11), .foregroundColor: UI.dim]).draw(in: NSRect(x: 14, y: 12, width: bounds.width - 28, height: 64)); return }
    for i in parts.indices { let end = i + 1 < tops.count ? tops[i + 1] : tall; guard end > r.minY, tops[i] < r.maxY else { continue }
      NSAttributedString(string: parts[i].0, attributes: [.font: UI.font(11, .semibold), .foregroundColor: UI.dim, .paragraphStyle: cut]).draw(in: NSRect(x: 14, y: tops[i] + 6, width: bounds.width - 28, height: 15))
      for (k, x) in parts[i].1.enumerated() { let q = rect(i, k); guard q.insetBy(dx: -3, dy: -3).intersects(r) else { continue }; // Styles are round and variables square. https://help.figma.com/hc/en-us/articles/15343107263511
        let bow: CGFloat = x.isStyle ? 8 : 3, p = NSBezierPath(roundedRect: q, xRadius: bow, yRadius: bow)
        if let c = x.color { Checker.split(c, p, q) } else if let g = x.paint, g.isGradient { Editor.paintSample(g, q, radius: bow) } else { UI.raised.setFill(); p.fill(); UI.symbol(x.isStyle ? "photo" : "function", 11, UI.dim)?.paint(in: q) }
        let e = NSBezierPath(roundedRect: q.insetBy(dx: 0.5, dy: 0.5), xRadius: bow - 0.5, yRadius: bow - 0.5); UI.popoverEdge.setStroke(); e.stroke()
        let over = hot.map { $0 == (i, k) } ?? false; if x.id == now || over { let o = NSBezierPath(roundedRect: q.insetBy(dx: -2.25, dy: -2.25), xRadius: bow + 2, yRadius: bow + 2); o.lineWidth = 1.5; (x.id == now ? UI.accent : UI.lineHover).setStroke(); o.stroke() } } } }
  override func updateTrackingAreas() { trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)); super.updateTrackingAreas() }
  override func mouseMoved(with e: NSEvent) { let h = at(e); if h?.0 != hot?.0 || h?.1 != hot?.1 { hot = h; if let h { Tooltip.schedule(help(parts[h.0].1[h.1]), for: rect(h.0, h.1), in: self) } else { Tooltip.hide() } } }
  override func mouseExited(with e: NSEvent) { hot = nil; Tooltip.hide() }
  override func mouseDown(with e: NSEvent) { if let h = at(e) { use(parts[h.0].1[h.1]) } }
  override func isAccessibilityElement() -> Bool { true }
  override func accessibilityRole() -> NSAccessibility.Role? { .group }
  override func accessibilityLabel() -> String? { "Styles and variables" }
  override func accessibilityChildren() -> [Any]? { var out: [Part] = []; for i in parts.indices { for (k, x) in parts[i].1.enumerated() where rect(i, k).intersects(visibleRect) { out.append(Part(self, .button, x.name, value: x.id == now ? "Selected" : nil, { [weak self] in self.map { $0.parts.indices.contains(i) && $0.parts[i].1.indices.contains(k) ? $0.rect(i, k) : .zero } ?? .zero }) { [weak self] in self?.use(x) }) } }; return kept(out) }
  override func accessibilityHitTest(_ p: NSPoint) -> Any? { part(at: p) }
}
