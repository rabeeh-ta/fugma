import AppKit
import FigCodec

/// The guides of the page as a list in the right panel, so that they can be added, placed and removed without a pointer.
final class GuideList: NSStackView {
  private unowned let editor: Editor; private var shown: [Guide]?, page: Int?, group: Group?, fields: [Int: Field] = [:], adds: [Bool: Button] = [:], less: [Int: Button] = [:]
  init(_ e: Editor) { editor = e; super.init(frame: .zero); orientation = .vertical; alignment = .leading; spacing = 0; isHidden = true }
  required init?(coder: NSCoder) { nil }
  /// Stays until it is closed, on every page.
  private(set) var on = false
  private var list: [Guide] { guard let g = editor.engine, let p = editor.canvas.page else { return [] }; return g.sync { g.scene.guides(p.index) } }
  func open() {
    on = true; if !editor.extras.rulers { editor.extras.set(.rulers, true) }; fill(); scrollToVisible(bounds)
    if let b = adds[true] { window?.makeFirstResponder(b) } }
  func close() { guard on else { return }; on = false; isHidden = true; window?.makeFirstResponder(editor.canvas) }
  override func keyDown(with e: NSEvent) { if e.keyCode == 53 { close() } else { super.keyDown(with: e) } }
  /// Called with the page's own section. The same rows stay as long as there are as many guides.
  func fill() {
    isHidden = !on; guard on else { return }; let l = list, now = editor.canvas.page?.index
    if let s = shown, group != nil, now == page, s.map(\.upright) == l.map(\.upright) { for (i, g) in l.enumerated() where s[i] != g { fields[i]?.value = Field.text(Double(g.at)) }; shown = l; return }
    let had = group.map { g in (window?.firstResponder as? NSText)?.delegate.flatMap { ($0 as? NSView)?.isDescendant(of: g) } ?? (window?.firstResponder as? NSView)?.isDescendant(of: g) ?? false } ?? false
    shown = l; page = now; group?.removeFromSuperview(); fields = [:]; adds = [:]; less = [:]; var rows: [NSView] = []
    for up in [true, false] {
      let add = Button("", icon: "plus", .ghost, help: up ? "Add vertical guide" : "Add horizontal guide") { [weak self] in self?.add(up) }; adds[up] = add
      let t = label(up ? "Vertical" : "Horizontal", 11, UI.dim, .medium), h = Group.row(t, add); h.heightAnchor.constraint(equalToConstant: 24).isActive = true; rows.append(h)
      for (i, g) in l.enumerated() where g.upright == up {
        let f = Field(up ? "X" : "Y", range: -1e6...1e6, help: up ? "Place of the vertical guide" : "Place of the horizontal guide"); f.value = Field.text(Double(g.at)); fields[i] = f
        f.commit = { [weak self] s in if let v = Double(s) { self?.move(i, v) } }; f.scrubbed = { [weak self] v in self?.move(i, v) }
        let b = Button("", icon: "minus", .ghost, help: "Remove guide") { [weak self] in self?.remove(i) }; less[i] = b; rows.append(Group.row(f, b)) } }
    let g = Group("Page ruler guides", rows, accessory: Button("", icon: "xmark", .ghost, help: "Close") { [weak self] in self?.close() }); group = g
    addArrangedSubview(g); g.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
    // The row that had the keyboard is gone. Without this the keys would go nowhere.
    if had { window?.makeFirstResponder(editor.canvas) } }
  /// In the middle of what is in view, ready to be given its place.
  private func add(_ up: Bool) {
    guard let p = editor.canvas.page else { return }; let v = editor.canvas.visiblePage, n = list.count
    editor.extras.change(p.index, .add(Guide(upright: up, at: (up ? v.midX : v.midY).rounded()))); fill(); if let f = fields[n] { window?.makeFirstResponder(f) } }
  private func move(_ i: Int, _ v: Double) { guard let p = editor.canvas.page, let l = shown, l.indices.contains(i), Double(l[i].at) != v else { return }; editor.extras.change(p.index, .move(i, CGFloat(v))); fill() }
  private func remove(_ i: Int) {
    guard let p = editor.canvas.page, let l = shown, l.indices.contains(i) else { return }; let up = l[i].upright, had = window?.firstResponder === less[i]
    editor.extras.change(p.index, .remove(i)); fill(); if had, let b = adds[up], b.takesFocus { window?.makeFirstResponder(b) } }
}

extension Editor {
  @objc func adjustGuides() {
    guard canvas.page != nil, let l = pagePanel?.guides else { NSSound.beep(); return }; if handover.inspecting { handover.toggle() }; if handover.linking { handover.choose(0) }
    if canvas.shape != nil { tool() }; if canvas.selected != nil || !picked.isEmpty { canvas.selected = nil; canvas.onSelect(nil) }; pagePanel?.show(); settle(); l.open() }
}
