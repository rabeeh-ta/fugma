import AppKit

/// Pages of the open file. Shows a handful at once, folds to the current page, and filters when there are many.
final class PageList: NSView {
  var items: [String] = [] { didSet { find.value = ""; query = ""; seek.isHidden = items.count < 8; show() } }
  var index = 0 { didSet { box.list.needsDisplay = true; if oldValue != index { center() }; fold(); arrows() } }
  var pick: (Int) -> Void = { _ in }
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
    let head = NSStackView(views: [title, NSView(), seek, back, next, open]); head.spacing = 0
    find.placeholder = "Find a page"; find.isHidden = true; find.typed = { [weak self] in self?.query = $0; self?.show() }
    let s = NSStackView(views: [head, find, box]); s.orientation = .vertical; s.spacing = 4; s.alignment = .centerX; s.translatesAutoresizingMaskIntoConstraints = false; addSubview(s)
    tall = box.heightAnchor.constraint(equalToConstant: 28)
    NSLayoutConstraint.activate([s.topAnchor.constraint(equalTo: topAnchor), s.bottomAnchor.constraint(equalTo: bottomAnchor), s.leadingAnchor.constraint(equalTo: leadingAnchor), s.trailingAnchor.constraint(equalTo: trailingAnchor),
      head.widthAnchor.constraint(equalTo: s.widthAnchor, constant: -24), find.widthAnchor.constraint(equalTo: s.widthAnchor, constant: -24), box.widthAnchor.constraint(equalTo: s.widthAnchor), tall])
    let l = box.list; l.name = "Pages"; l.empty = "No page with that name"
    l.make = { [weak self] i in guard let self, self.shown.indices.contains(i) else { return QuickRow() }; let p = self.shown[i]; return QuickRow(title: self.items[p], icon: p == self.index ? "doc.fill" : "doc", checked: p == self.index, words: self.query.isEmpty ? [] : [self.query]) }
    l.act = { [weak self] i in guard let self, self.shown.indices.contains(i) else { return }; let p = self.shown[i]; if self.searching { self.search() }; self.go(p) }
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
    tall.constant = min(max(box.list.total, 28), 28 * 6.5); box.isHidden = folded; box.needsLayout = true; layoutSubtreeIfNeeded(); center()
  }
  private func center() { if let i = shown.firstIndex(of: index) { box.list.show(i) } }
}
