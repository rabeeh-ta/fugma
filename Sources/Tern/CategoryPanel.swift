import AppKit
import FigCodec

/// "Edit categories…": the names and colors notes can be filed under, for the whole file.
extension Extras {
  static let categoryKey = "categories"
  static func categories(from v: NSView, _ x: Extras) -> Aside {
    var a = Aside(categoryKey, "Edit categories", from: v) { [weak x] in x?.categoryRows() ?? [] }
    a.more = { [weak x] in let can = x.flatMap { x in x.editor.engine.map { g in g.sync { g.scene.canAddCategories } } } ?? false
      let b = Button("", icon: "plus", .ghost, help: can ? "Add category" : "Categories of your own can’t be added to this file yet") { x?.addCategory() }; b.isEnabled = can; return b }
    return a }
  private func categoryRows() -> [NSView] {
    guard let g = editor.engine else { return [] }; let l = g.sync { g.scene.noteCategories() }; guard !l.isEmpty else { return [words("There are no categories in this file.")] }
    return l.map { c in
      let why = g.scene.categoryRefusal(c), dull = g.scene.categoryRefusal(c, color: true), dot = Swatch(), name = Field(numeric: false, help: why ?? "Name of the category")
      dot.color = c.shade; dot.toolTip = dull ?? "Color"; dot.setAccessibilityLabel("Color of \(c.name)"); dot.setAccessibilityValue(c.color == nil ? c.tint.flatMap { Scene.categoryColors.indices.contains($0) ? Scene.categoryColors[$0] : nil } : "Its own"); dot.isEnabled = dull == nil
      dot.tapped = { [weak self, weak dot] _ in guard let dot else { return }
        dot.openMenu = MenuList.show(Scene.categoryColors.enumerated().map { i, s in var m = MenuEntry(s, checked: i == c.tint) { if i != c.tint { self?.edit(.tint(c, i)) } }; m.swatch = NoteCategory.shade(i); return m }, from: dot.bounds, in: dot) }
      name.value = c.name; name.isEnabled = why == nil; name.commit = { [weak self] s in if s != c.name { self?.edit(.name(c, s)) } }
      let bin = Button("", icon: "minus", .ghost, help: "Delete category") { [weak self] in self?.edit(.remove(c)) }; bin.setAccessibilityLabel("Delete \(c.name)")
      name.setContentHuggingPriority(.init(1), for: .horizontal); let row = NSStackView(views: [dot, name, bin]); row.distribution = .fill; row.spacing = 4; for v in [dot, bin] as [NSView] { v.widthAnchor.constraint(equalToConstant: 24).isActive = true }; return row } }
  private func words(_ s: String) -> NSView { let t = label(s, 11, UI.dim); t.lineBreakMode = .byWordWrapping; t.maximumNumberOfLines = 0; t.preferredMaxLayoutWidth = 208; return t }
  private func addCategory() {
    guard let g = editor.engine else { return }; let l = g.sync { g.scene.noteCategories() }, names = Set(l.map(\.name)); var s = "New category", n = 2; while names.contains(s) { s = "New category \(n)"; n += 1 }
    // A color no other has yet.
    let used = Set(l.compactMap(\.tint)); edit(.add(s, tint: Scene.categoryColors.indices.first { !used.contains($0) } ?? 0))
    // Its name is there to be typed over at once.
    Later.now("panel", of: editor); func inputs(_ v: NSView) -> [NSTextField] { v is Field ? v.subviews.compactMap { $0 as? NSTextField }.filter(\.isEditable) : v.subviews.flatMap(inputs) }
    if let w = SideWindow.current, w.aside.key == Self.categoryKey, let f = inputs(w.page).last { w.makeKey(); w.makeFirstResponder(f); f.currentEditor()?.selectAll(nil); f.scrollToVisible(f.bounds) } }
  /// One change, one undo step. The notes keep what they were filed under, so undo brings that back as well.
  func edit(_ c: Scene.CategoryChange) {
    if case .remove(let k) = c, k.id != nil, k.id == only { show(only: nil) }
    editor.focusBoard.writes { editor.act(sizes: false) { g in (try g.scene.change(categories: c), nil) } }
    // In Dev Mode there is no panel that would bring the window up to date.
    if editor.handover.inspecting, SideWindow.current?.aside.key == Self.categoryKey { SideWindow.current?.again() } }
}
