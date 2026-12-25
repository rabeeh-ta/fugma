import AppKit
import FigCodec

/// Links for developers on a layer, in Inspect.
extension Editor {
  /// The last page a test wanted to open. Tests never open one.
  static private(set) var opened: URL?
  /// Opens a page of the web in the browser. Links come with files from anyone, so nothing but http and https is opened, and only after a press.
  func openPage(_ s: String) {
    guard let u = DevLink.page(s, plain: false) else { say(Refusal("Only links to web pages can be opened")); return }
    if Driver.hidden { Self.opened = u } else { NSWorkspace.shared.open(u) } }
  /// What Inspect offers for the layer as a whole.
  func layerOptions(_ n: Node) -> [MenuEntry] {
    let no = engine?.sync { engine?.scene.devLinkRefusal(n) }; var add = MenuEntry("Add a dev resource link", enabled: no == nil) { [weak self] in self?.handover.beginLink(n) }; add.help = no?.message
    return [add, MenuEntry("Copy link to selection", shortcut: "⌘L") { [weak self] in self?.copyLink() }] }
}

extension Handover {
  /// Shows the empty field for a link, with the keyboard in it.
  func beginLink(_ n: Node) {
    linkFor = n; show(n); panel.layoutSubtreeIfNeeded(); func find(_ v: NSView) -> Field? { (v as? Field).flatMap { $0.toolTip == Self.linkHelp ? $0 : nil } ?? v.subviews.lazy.compactMap(find).first }
    if let f = find(panel), let t = f.subviews.compactMap({ $0 as? NSTextField }).first(where: \.isEditable) { f.scrollToVisible(f.bounds); editor.window.makeFirstResponder(t) } }
  /// Escape, or going elsewhere without a link, puts the field away.
  private func leftEmpty(_ f: Field, _ n: Node, _ alone: Bool) {
    linkWatch.map(NotificationCenter.default.removeObserver); linkWatch = NotificationCenter.default.addObserver(forName: NSControl.textDidEndEditingNotification, object: nil, queue: .main) { [weak self, weak f] m in
      guard let f, let t = m.object as? NSView, t.isDescendant(of: f) else { return }; DispatchQueue.main.async { [weak self, weak f] in
        guard let self, let f, f.window != nil, linkFor === n, f.subviews.lazy.compactMap({ $0 as? NSTextField }).allSatisfy({ $0.currentEditor() == nil }), f.value.trimmingCharacters(in: .whitespaces).isEmpty else { return }; linkFor = nil; f.isHidden = true; if alone { f.superview?.isHidden = true } } } }
  static let linkHelp = "Paste a link and press Return"
  /// The links of a layer and of the component it comes from. nil without any.
  func linkGroup(_ n: Node) -> Group? {
    guard let g = editor.engine else { return nil }; if linkFor !== n { linkFor = nil }; let l = g.sync { g.scene.devLinks(n) }, writing = linkFor === n; guard !l.isEmpty || writing else { return nil }; let e = editor
    var rows: [NSView] = l.map { k in DevLinkRow(k, open: { [weak e] in e?.openPage(k.url) }, away: k.home == .here && !k.fixed && !n.insideInstance ? { [weak e] in e?.focusBoard.writes { e?.act { g in (try g.scene.remove(devLink: k.url, from: n), nil) } } } : nil) }
    if writing { let f = Field(icon: "link", numeric: false, help: Self.linkHelp); f.placeholder = "Paste a link"; f.commit = { [weak self, weak e] t in
      // Leaving it empty puts the field away.
      let s = t.trimmingCharacters(in: .whitespacesAndNewlines), k = Editor.refusals; if !s.isEmpty { e?.focusBoard.writes { e?.act { g in (try g.scene.add(devLink: s, to: n), nil) } } }; guard k == Editor.refusals else { return }; self?.linkFor = nil; DispatchQueue.main.async { if let self, self.inspecting, self.editor.canvas.selected === n { self.show(n) } } }; rows.append(f); leftEmpty(f, n, l.isEmpty) }
    let plus = Button("", icon: "plus", .ghost, help: "Add a dev resource link") { [weak self] in self?.beginLink(n) }; if let r = g.sync({ g.scene.devLinkRefusal(n) }) { plus.isEnabled = false; plus.toolTip = r.message }
    let box = Group("Dev resources", rows, accessory: plus); box.spacing = 4; box.stretch { $0 is DevLinkRow }; box.stretch(less: 8) { $0 is Field }; return box }
}
/// One link. A press opens it; the button at its end has the rest.
final class DevLinkRow: Control {
  private let link: DevLink, open: () -> Void, away: (() -> Void)?; private var more: Button!
  private var from: String { link.home == .main ? "From the main component" : link.home == .set ? "From the component set" : "" }
  init(_ l: DevLink, open: @escaping () -> Void, away: (() -> Void)?) {
    link = l; self.open = open; self.away = away; super.init(frame: .zero); let good = l.page != nil; toolTip = good ? l.url : "Not a link to a web page: " + l.url.prefix(200); setAccessibilityElement(true); setAccessibilityRole(good ? .link : .staticText); setAccessibilityLabel([l.title, from].filter { !$0.isEmpty }.joined(separator: ", "))
    weak var b: Button?; more = Button("", icon: "ellipsis", .ghost, help: "Additional options") { [weak self] in if let self, let b { MenuList.show(self.entries, from: b.bounds, in: b) } }; b = more; more.translatesAutoresizingMaskIntoConstraints = false; addSubview(more)
    NSLayoutConstraint.activate([more.trailingAnchor.constraint(equalTo: trailingAnchor), more.centerYAnchor.constraint(equalTo: centerYAnchor), more.widthAnchor.constraint(equalToConstant: 24), more.heightAnchor.constraint(equalToConstant: 24)]) }
  required init?(coder: NSCoder) { nil }
  private var entries: [MenuEntry] {
    var l = [MenuEntry("Open link", enabled: link.page != nil) { [weak self] in self?.open() }, MenuEntry("Copy link") { [weak self] in if let u = self?.link.url { Share.copy(u) } }]
    var d = MenuEntry("Delete link", enabled: away != nil, destructive: true) { [weak self] in self?.away?() }; if away == nil { d.help = link.home == .here ? "Another program wrote it" : "It is on the component" }; l += [.separator, d]; return l }
  override var acceptsFirstResponder: Bool { takesFocus && link.page != nil }
  override var clipsToBounds: Bool { get { false } set {} }
  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: from.isEmpty ? 24 : 40) }
  override func draw(_ r: NSRect) {
    let good = link.page != nil; if hovering || pressed || focused { let q = NSBezierPath(roundedRect: bounds.insetBy(dx: -4, dy: 0).insetBy(dx: 0.5, dy: 0.5), xRadius: UI.radius, yRadius: UI.radius); (pressed ? UI.fieldDown : UI.field).setFill(); if hovering || pressed { q.fill() }; if focused { UI.brand.setStroke(); q.stroke() } }
    symbol(good ? "link" : "exclamationmark.triangle", 12, good ? UI.dim : UI.danger)?.paint(in: NSRect(x: -4, y: 0, width: 24, height: 24)); let w = bounds.width - 24 - 28; write(link.title, UI.font(), good ? hovering ? UI.accent : UI.ink : UI.dim, in: NSRect(x: 24, y: 0, width: w, height: 24))
    if !from.isEmpty { write(from, UI.font(), UI.dim, in: NSRect(x: 24, y: 20, width: w, height: 16)) } }
  override func resetCursorRects() { if link.page != nil { addCursorRect(NSRect(x: 0, y: 0, width: bounds.width - 28, height: bounds.height), cursor: .pointingHand) } }
  override func mouseDown(with e: NSEvent) { guard link.page != nil else { return }; settle(); if press(in: bounds, { pressed = $0 }) { open() } }
  /// Return and Space open the link, the arrow down opens its menu, Delete takes it away.
  override func keyDown(with e: NSEvent) { if [36, 49, 76].contains(e.keyCode) { open() } else if e.keyCode == 125 { _ = more.accessibilityPerformPress() } else if [51, 117].contains(e.keyCode), let away { away() } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { guard link.page != nil else { return false }; open(); return true }
}
