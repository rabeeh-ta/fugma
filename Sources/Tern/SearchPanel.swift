import AppKit
import FigCodec

/// Finds pages, screens, layers and text in the whole file while you type.
final class SearchPanel: NSView, NSTextFieldDelegate {
  private enum Line { case page(Int), hit(FileSearch.Hit), more(Int) }
  static let filters: [FileSearch.Kind?] = [nil, .screen, .layer, .text]
  let input = NSTextField(), box = QuickScroll(), filter = Segmented([.init("All"), .init("Screens"), .init("Layers"), .init("Text")], index: 0, help: "What to look for"), note = label("", 11)
  private let pages: [String], current: Int, source: FileSearch, queue: DispatchQueue, prepare: () -> Void
  private var lines: [Line] = [], heads: [Int: (String, String)] = [:], words: [String] = []
  // Read by the searching thread.
  private let lock = NSLock(); private var ticket = 0
  /// Jump to a page, or to a layer.
  var goPage: (Int) -> Void = { _ in }, goNode: (Int) -> Void = { _ in }, changed: (String) -> Void = { _ in }
  override var isFlipped: Bool { true }
  /// `prepare` runs first, on `queue`.
  init(_ s: FileSearch, pages: [String], current: Int, query: String, screens: Bool, height: CGFloat, queue: DispatchQueue, prepare: @escaping () -> Void) {
    source = s; self.pages = pages; self.current = current; self.queue = queue; self.prepare = prepare
    super.init(frame: NSRect(x: 0, y: 0, width: 560, height: height))
    input.isBordered = false; input.drawsBackground = false; input.focusRingType = .none; input.font = .systemFont(ofSize: 15); input.textColor = UI.ink; input.delegate = self; input.cell?.isScrollable = true; input.cell?.wraps = false
    input.placeholderAttributedString = NSAttributedString(string: "Search every page", attributes: [.font: NSFont.systemFont(ofSize: 15), .foregroundColor: UI.dim]); input.setAccessibilityLabel("Search every page"); input.cell?.setAccessibilityLabel("Search every page"); input.stringValue = query
    input.frame = NSRect(x: 42, y: 13, width: 560 - 56, height: 22); addSubview(input)
    filter.frame = NSRect(x: 12, y: 50, width: 270, height: 28); filter.index = screens ? 1 : 0; filter.pick = { [weak self] _ in self?.run() }; addSubview(filter)
    note.alignment = .right; note.frame = NSRect(x: 292, y: 57, width: 560 - 306, height: 15); addSubview(note)
    box.frame = NSRect(x: 1, y: 86, width: 558, height: height - 88); addSubview(box)
    let l = box.list; l.sticky = true; l.rowHeight = 30; l.empty = ""
    l.make = { [weak self] in self?.row($0) ?? QuickRow() }; l.act = { [weak self] in self?.act($0) }
    run()
  }
  required init?(coder: NSCoder) { nil }
  override func draw(_ r: NSRect) { UI.symbol("magnifyingglass", 15, UI.dim)?.paint(in: NSRect(x: 12, y: 12, width: 24, height: 24)); UI.line.setFill(); NSRect(x: 1, y: 85, width: bounds.width - 2, height: 1).fill() }
  static func icon(_ t: String) -> String { ["TEXT": "character", "INSTANCE": "shippingbox", "SYMBOL": "shippingbox.fill", "SECTION": "rectangle.dashed", "FRAME": "rectangle.split.2x1", "ELLIPSE": "circle", "VECTOR": "scribble", "LINE": "line.diagonal"][t] ?? "square" }
  private func row(_ i: Int) -> QuickRow {
    guard lines.indices.contains(i) else { return QuickRow() }
    if let h = heads[i] { return QuickRow(title: h.0, detail: h.1) }
    switch lines[i] {
    case .page(let p): return QuickRow(title: pages[p], detail: p == current ? "This page" : "", icon: "doc", words: words)
    case .more(let n): return QuickRow(title: "\(n.formatted()) more. Type more to narrow it down.", dim: true)
    case .hit(let h):
      var t = source.title(h).split(whereSeparator: \.isNewline).joined(separator: " ")
      // Long text starts a little before the match.
      if let w = words.first, let r = t.range(of: w, options: .caseInsensitive), t.distance(from: t.startIndex, to: r.lowerBound) > 45 { let from = t.index(r.lowerBound, offsetBy: -28); t = "…" + t[(t[from..<r.lowerBound].firstIndex(of: " ").map { t.index(after: $0) } ?? from)...] }
      return QuickRow(title: t, detail: source.screen(of: h.node) ?? "", icon: h.kind == .screen ? "rectangle" : h.kind == .text ? "character" : Self.icon(source.type(h.node)), words: words) }
  }
  private func act(_ i: Int) {
    guard lines.indices.contains(i), heads[i] == nil else { return }
    let l = lines[i]; if case .more = l { return }
    let page = goPage, node = goNode; Popup.current?.close()
    Later.run("jump") { switch l { case .page(let p): page(p); case .hit(let h): node(h.node); case .more: break } }
  }
  private func isLive(_ t: Int) -> Bool { lock.lock(); defer { lock.unlock() }; return ticket == t }
  func stop() { lock.lock(); ticket += 1; lock.unlock() }
  private func run() {
    let q = input.stringValue, only = Self.filters[filter.index ?? 0], first = current; changed(q)
    lock.lock(); ticket += 1; let t = ticket; lock.unlock()
    let blank = q.trimmingCharacters(in: .whitespaces).isEmpty
    if !blank || only == .screen, !source.ready { note.stringValue = "Reading the file…" }
    queue.async { [weak self, source, prepare] in
      prepare(); guard let self, self.isLive(t) else { return }
      let g = blank && only != .screen ? [] : source.find(q, only: only, first: first) { [weak self] in self?.isLive(t) ?? false }
      guard let g else { return }
      DispatchQueue.main.async { if self.isLive(t) { self.show(g, q, blank, only) } }
    }
  }
  private func show(_ groups: [FileSearch.Group], _ q: String, _ blank: Bool, _ only: FileSearch.Kind?) {
    words = FileSearch.split(q); lines = []; heads = [:]; var kinds: [QuickRow.Kind] = []
    func head(_ a: String, _ b: String) { heads[lines.count] = (a, b); lines.append(.more(0)); kinds.append(.header) }
    if only == nil && !blank || only == .screen {
      let p = pages.indices.filter { i in !PageList.isDivider(pages[i]) && words.allSatisfy { pages[i].localizedCaseInsensitiveContains($0) } }
      if !p.isEmpty { head("Pages", "\(p.count)"); for i in p { lines.append(.page(i)); kinds.append(.item) } } }
    for g in groups { head(pages.indices.contains(g.page) ? pages[g.page] : "", g.total.formatted()); for h in g.hits { lines.append(.hit(h)); kinds.append(.item) }; if g.total > g.hits.count { lines.append(.more(g.total - g.hits.count)); kinds.append(.item) } }
    let n = groups.reduce(0) { $0 + $1.total }, k = groups.count
    note.stringValue = blank ? "" : n == 0 ? "" : "\(n.formatted()) \(n == 1 ? "match" : "matches") on \(k) \(k == 1 ? "page" : "pages")"
    box.list.empty = blank ? "Type a name or any words you can see in the design." : "Nothing matches “\(q)”."
    box.list.set(kinds); box.top(); if !kinds.isEmpty { box.list.step(1); box.top() }
  }
  func controlTextDidChange(_ n: Notification) { run() }
  func control(_ c: NSControl, textView t: NSTextView, doCommandBy s: Selector) -> Bool {
    switch s {
    case #selector(moveUp(_:)): box.list.step(-1)
    case #selector(moveDown(_:)): box.list.step(1)
    case #selector(insertTab(_:)): filter.index = ((filter.index ?? 0) + 1) % 4; run()
    case #selector(insertBacktab(_:)): filter.index = ((filter.index ?? 0) + 3) % 4; run()
    case #selector(scrollPageDown(_:)), #selector(pageDown(_:)): for _ in 0..<8 { box.list.step(1) }
    case #selector(scrollPageUp(_:)), #selector(pageUp(_:)): for _ in 0..<8 { box.list.step(-1) }
    case #selector(insertNewline(_:)): box.list.choose()
    case #selector(cancelOperation(_:)): Popup.current?.close()
    default: return false }
    return true
  }
}
