import AppKit
import FigCodec

/// The kind of layer at the head of the right panel. For frames, sections and groups it opens a list: what else they can be, and for frames the ready sizes.
final class KindMenu: Control {
  private let words: NSTextField, entries: () -> [MenuEntry]; private var end: NSLayoutConstraint!
  /// Whether there is a list to open. Without one it is only a word.
  var opens = false { didSet { guard opens != oldValue else { return }; end.constant = opens ? -16 : 0; if !opens { hovering = false }; setAccessibilityElement(opens); toolTip = opens ? "Change the kind or the size" : nil; needsDisplay = true } }
  init(_ l: NSTextField, _ f: @escaping () -> [MenuEntry]) {
    words = l; entries = f; super.init(frame: .zero); l.translatesAutoresizingMaskIntoConstraints = false; addSubview(l); end = l.trailingAnchor.constraint(equalTo: trailingAnchor)
    NSLayoutConstraint.activate([l.leadingAnchor.constraint(equalTo: leadingAnchor), l.centerYAnchor.constraint(equalTo: centerYAnchor), end, heightAnchor.constraint(equalToConstant: UI.height)])
    setAccessibilityElement(false); setAccessibilityRole(.popUpButton); setAccessibilityLabel("Kind of layer"); setContentCompressionResistancePriority(.init(1), for: .horizontal) }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: UI.height) }
  override var acceptsFirstResponder: Bool { opens && takesFocus }
  /// Its gray tile starts a little to the left of the word, which stands in line with the words below.
  override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsets(top: 0, left: 4, bottom: 0, right: 0) }
  override func hitTest(_ p: NSPoint) -> NSView? { opens && super.hitTest(p) != nil ? self : nil }
  override func mouseEntered(with e: NSEvent) { if opens { super.mouseEntered(with: e) } }
  override func draw(_ r: NSRect) {
    guard opens else { return }
    if hovering || pressed || focused || openMenu != nil { box(pressed || openMenu != nil ? UI.raisedDown : hovering ? UI.raisedHover : .clear, nil, focus: focused) }
    symbol("chevron.down", 8, UI.dim)?.paint(in: NSRect(x: bounds.width - 14, y: 0, width: 12, height: bounds.height)) }
  func open() { guard opens, openMenu == nil else { return }; openMenu = MenuList.show(entries(), from: bounds, in: self) { [weak self] in self?.openMenu = nil; self?.needsDisplay = true }; needsDisplay = true }
  override func mouseDown(with e: NSEvent) { settle(); open() }
  override func keyDown(with e: NSEvent) { if [36, 49, 76, 125].contains(e.keyCode) { open() } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { guard opens else { return false }; open(); return true }
  override func accessibilityPerformShowMenu() -> Bool { accessibilityPerformPress() }
}

extension Editor {
  /// Frames that can take another size. Groups, components and copies keep the word alone.
  var resizable: [Node] { let l = picked; return !l.isEmpty && l.allSatisfy { $0.p.type == "FRAME" && !$0.isGroup && !$0.insideInstance && canvas.canResize($0) } && !(engine.map { g in g.sync { l.contains(where: g.scene.isVariantSet) } } ?? true) ? l : [] }
  /// Frames, sections and groups that can be turned into each other.
  var holders: [Node] { let l = picked; guard !l.isEmpty, let g = engine else { return [] }; return g.sync { l.allSatisfy { g.scene.holder(kind: $0) != nil } } ? l : [] }
  /// What the chosen layers can become, and under that the sizes of frames.
  func kindEntries() -> [MenuEntry] {
    let l = holders, sizes = resizable.isEmpty ? [] : sizeEntries(); guard !l.isEmpty, let g = engine else { return sizes }
    let kinds = HolderKind.allCases.map { k -> MenuEntry in
      let (on, why) = g.sync { () -> (Bool, Refusal?) in let r = l.map { g.scene.obstacle(turning: $0, into: k) }; return (l.allSatisfy { g.scene.holder(kind: $0) == k }, r.contains { $0 == nil } ? nil : r[0]) }
      var m = MenuEntry(k.title, icon: "tern.layer." + k.title.lowercased(), checked: on, enabled: why == nil) { [weak self] in self?.turn(into: k) }; m.help = why?.message; return m }
    return kinds + (sizes.isEmpty ? [] : [.separator] + sizes) }
  func turn(into k: HolderKind) {
    let l = holders; guard !l.isEmpty else { return }; act { g in (try g.scene.turn(l, into: k), l) }
    let left = l.filter { n in engine.map { g in g.sync { g.scene.holder(kind: n) != k } } ?? false }.count; if left > 0, left < l.count, let root { Toast.show("\(left) \(left == 1 ? "layer" : "layers") stayed as they were", .info, in: root) } }
  /// The ready sizes, with a check at the one all chosen frames have. One choice is one step, and what is inside follows its constraints.
  func sizeEntries() -> [MenuEntry] {
    let l = resizable, has = Set(l.map { [($0.p.size?.width ?? 0).rounded(), ($0.p.size?.height ?? 0).rounded()] })
    return Self.sizes.map { group, l in var e = MenuEntry(group); e.more = l.map { n, z in var m = MenuEntry(n, checked: has == [[z.width, z.height]]) { [weak self] in guard let self, !self.resizable.isEmpty else { return }; self.change { _ in [.resize(z)] } }
      m.shortcut = "\(Int(z.width)) × \(Int(z.height))"; return m }; return e } }
}
