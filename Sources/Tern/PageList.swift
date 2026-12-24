import AppKit

/// Pages of the open file. Shows a handful at once, folds to the current page, and filters when there are many.
final class PageList: NSView {
  var items: [String] = [] { didSet { find.value = ""; query = ""; seek.isHidden = items.count < 8; show() } }
  var index = 0 { didSet { box.list.needsDisplay = true; if oldValue != index { center() }; fold(); arrows() } }
  var pick: (Int) -> Void = { _ in }
  var add: () -> Void = {}, rename: (Int, String) -> Void = { _, _ in }, copy: (Int) -> Void = { _ in }, remove: (Int) -> Void = { _ in }, divide: (Int) -> Void = { _ in }, move: (Int, Int) -> Void = { _, _ in }
  /// Room for the rows: as dragged to, or enough for six and a half.
  private(set) var rowsTall: CGFloat = 0; private let usual: CGFloat = 32 * 6.5
  func size(_ v: CGFloat?) { Prefs.keep("pagesHeight", v.map { min(max($0, 56), max(box.list.total, 56)) }); if folded { folded = false }; show() }
  private var naming: Field?, named: NSObjectProtocol?
  private let box = QuickScroll(), title = NSTextField(labelWithString: "Pages"), find = Field(icon: "magnifyingglass", numeric: false, help: "Find a page")
  private var seek: Button!, open: Button!, back: Button!, next: Button!, query = "", shown: [Int] = [], folded = false, searching = false, tall: NSLayoutConstraint!
  override var isFlipped: Bool { true }
  static func isDivider(_ s: String) -> Bool { let t = s.trimmingCharacters(in: .whitespaces); return t.isEmpty || t.allSatisfy { "-–—_=·•".contains($0) } }
  init() {
    super.init(frame: .zero)
    title.font = .systemFont(ofSize: 11, weight: .semibold); title.textColor = UI.ink; title.lineBreakMode = .byTruncatingTail; title.setContentCompressionResistancePriority(.init(1), for: .horizontal)
    seek = Button("", icon: "magnifyingglass", .ghost, size: .compact, help: "Find a page") { [weak self] in self?.search() }
    back = Button("", icon: "chevron.up", .ghost, size: .compact, help: "Previous page (Pg↑)") { [weak self] in self?.step(-1) }
    next = Button("", icon: "chevron.down", .ghost, size: .compact, help: "Next page (Pg↓)") { [weak self] in self?.step(1) }
    open = Button("", icon: "rectangle.compress.vertical", .ghost, size: .compact, help: "Fold the page list") { [weak self] in guard let self else { return }; self.folded.toggle(); self.show() }
    let more = Button("", icon: "plus", .ghost, size: .compact, help: "New page") { [weak self] in self?.add() }
    let head = NSStackView(views: [title, NSView(), more, seek, back, next, open]); head.spacing = 0
    find.placeholder = "Find a page"; find.isHidden = true; find.typed = { [weak self] in self?.query = $0; self?.show() }
    let s = NSStackView(views: [head, find, box]); s.orientation = .vertical; s.spacing = 4; s.alignment = .centerX; s.translatesAutoresizingMaskIntoConstraints = false; addSubview(s)
    tall = box.heightAnchor.constraint(equalToConstant: 28)
    NSLayoutConstraint.activate([s.topAnchor.constraint(equalTo: topAnchor), s.bottomAnchor.constraint(equalTo: bottomAnchor), s.leadingAnchor.constraint(equalTo: leadingAnchor), s.trailingAnchor.constraint(equalTo: trailingAnchor),
      head.widthAnchor.constraint(equalTo: s.widthAnchor, constant: -24), find.widthAnchor.constraint(equalTo: s.widthAnchor, constant: -24), box.widthAnchor.constraint(equalTo: s.widthAnchor), tall])
    let l = box.list; l.rowHeight = 32; l.name = "Pages"; l.empty = "No page with that name"
    l.make = { [weak self] i in guard let self, self.shown.indices.contains(i) else { return QuickRow() }; let p = self.shown[i]; return QuickRow(title: self.items[p], icon: p == self.index ? "doc.fill" : "doc", checked: p == self.index, words: self.query.isEmpty ? [] : [self.query]) }
    l.help = { [weak self] i in guard let self, self.shown.indices.contains(i) else { return nil }; let t = self.items[self.shown[i]]; return t.count > 24 ? t : nil }     // it may be cut off
    l.act = { [weak self] i in guard let self, self.shown.indices.contains(i) else { return }; let p = self.shown[i]; if self.searching { self.search() }; self.go(p) }
    l.press = { [weak self] e, i in guard let self, self.shown.indices.contains(i) else { return }; self.press(e, i, self.box.list, self.shown, filtered: !self.query.isEmpty) }
    l.menuAt = { [weak self] e, i in guard let self else { return }; self.menu(e, i.flatMap { self.shown.indices.contains($0) ? self.shown[$0] : nil }) }
    setAccessibilityElement(false)
  }
  required init?(coder: NSCoder) { nil }
  private func go(_ p: Int) { guard p != index, items.indices.contains(p) else { return }; index = p; pick(p) }
  private func search() { searching.toggle(); find.isHidden = !searching; seek.chosen = searching; find.value = ""; query = ""; if searching { folded = false }; show(); if searching { window?.makeFirstResponder(find.subviews.first { ($0 as? NSTextField)?.isEditable == true }) } else if let c = Field.returnFocus { window?.makeFirstResponder(c) } }
  private func after(_ d: Int) -> Int? { var i = index + d; while items.indices.contains(i) { if !Self.isDivider(items[i]) { return i }; i += d }; return nil }
  /// Previous or next page, stepping over dividers. False at either end.
  @discardableResult func step(_ d: Int) -> Bool { guard let p = after(d) else { return false }; go(p); return true }
  private func arrows() { back.isEnabled = after(-1) != nil; next.isEnabled = after(1) != nil }
  private func fold() { title.stringValue = folded && items.indices.contains(index) ? items[index] : "Pages"; open.icon = folded ? "rectangle.expand.vertical" : "rectangle.compress.vertical"; open.toolTip = folded ? "Show all pages" : "Fold the page list" }
  private func show() {
    let t = query.trimmingCharacters(in: .whitespaces); shown = items.indices.filter { t.isEmpty || items[$0].localizedCaseInsensitiveContains(t) }
    box.list.set(shown.map { Self.isDivider(items[$0]) ? .divider : .item }); fold(); arrows()
    rowsTall = min(max(box.list.total, 32) + 6, min(Prefs.size("pagesHeight") ?? usual, max(84, (superview?.bounds.height ?? 0) < 300 ? usual : superview!.bounds.height - 240))); tall.constant = rowsTall; box.isHidden = folded; box.needsLayout = true; layoutSubtreeIfNeeded(); center()
  }
  /// Types a new name in the row itself.
  func edit(_ p: Int) {
    endNaming(); if folded { folded = false; show() }; guard items.indices.contains(p), let i = shown.firstIndex(of: p) else { return }
    let l = box.list, f = Field(numeric: false, help: "Page name"); l.show(i); f.value = items[p]; f.translatesAutoresizingMaskIntoConstraints = true
    let r = l.rect(i); f.frame = NSRect(x: 6, y: r.midY - 14, width: l.bounds.width - 12, height: 28); f.autoresizingMask = [.width]; l.addSubview(f); naming = f
    f.commit = { [weak self] in self?.rename(p, $0) }
    guard let input = f.subviews.first(where: { ($0 as? NSTextField)?.isEditable == true }) as? NSTextField else { return }
    window?.makeFirstResponder(input); input.currentEditor()?.selectAll(nil)
    // Afterwards, whatever ended it: Return, Escape or a click elsewhere.
    named = NotificationCenter.default.addObserver(forName: NSControl.textDidEndEditingNotification, object: input, queue: nil) { [weak self, weak f] _ in DispatchQueue.main.async { if let self, self.naming === f { self.endNaming() } } }
  }
  private func endNaming() { naming?.removeFromSuperview(); naming = nil; if let n = named { NotificationCenter.default.removeObserver(n) }; named = nil }
  private func center() { if let i = shown.firstIndex(of: index) { box.list.show(i) } }
}
