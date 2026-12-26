import AppKit
import FigCodec

/// Links in texts: pointing at linked words shows where they go, a click goes there, and ⌘ keeps it from doing so.
/// https://help.figma.com/hc/en-us/articles/360045942953
extension Canvas {
  struct Linked { let node: Node, spot: LinkSpot; let box: CGRect }     // `box` is on this view
  /// The linked words under a point of the page. A link in a frame works without going into the frame first, and one in a locked layer works too.
  func link(at p: CGPoint) -> Linked? {
    guard !texting, !hand, shape == nil, only == nil, let g = engine, let (n, q) = topmost(p) else { return nil }
    if linkKnown?.layer != ObjectIdentifier(n) || linkKnown?.stamp != n.changes { guard let l = g.quick({ g.scene.linkSpots(n) }) else { return nil }; linkKnown = (ObjectIdentifier(n), n.changes, l) }
    guard let k = linkKnown?.spots.first(where: { $0.box.contains(q) }) else { return nil }; return Linked(node: n, spot: k, box: screen(k.box.applying(n.toPage))) }
  /// The text a point of the page lies on, unless something else covers it there. Only looks at layers that were read already, as it runs with every move of the mouse.
  private func topmost(_ p: CGPoint) -> (Node, CGPoint)? {
    func go(_ n: Node, _ p: CGPoint) -> (Node, CGPoint)? {
      guard n.p.visible != false, let t = n.p.transform, abs(t.a * t.d - t.b * t.c) > 1e-9 else { return nil }
      let q = p.applying(t.inverted()), inside = CGRect(origin: .zero, size: n.p.size ?? .zero).contains(q); if n.clips && !inside { return nil }
      for k in n.stacked(n.ready ?? []).reversed() { if let h = go(k, q) { return h } }
      return inside && !n.isGroup ? (n, q) : nil }
    for k in (page?.ready ?? []).reversed() { if let h = go(k, p) { return h.0.p.type == "TEXT" ? h : nil } }; return nil }
}

extension Editor {
  /// What the canvas tells about the pointer: over linked words, or not any more.
  func pointed(_ l: Canvas.Linked?) {
    guard l?.node !== linkShown?.node || l?.spot != linkShown?.spot else { return }; linkShown = l
    if let l { Tooltip.schedule(linkName(l.spot.goal), for: l.box, in: canvas) } else { Tooltip.hide() } }
  /// Where a link goes, in words.
  func linkName(_ g: LinkGoal) -> String {
    if case .web(let u) = g { return u.count > 80 ? u.prefix(79) + "…" : u }; guard let e = engine else { return "" }; return e.sync { e.scene.called(g) } ?? "The layer this goes to is gone" }
  func follow(_ g: LinkGoal) {
    Tooltip.hide(); linkShown = nil
    switch g {
    case .layer(let id): land(id)
    case .web(let t):
      guard let u = URL(string: t.contains(":") ? t : "https://" + t), ["http", "https", "mailto"].contains(u.scheme?.lowercased() ?? "") else { say(Refusal("“\(t.prefix(60))” isn't a web address")); return }
      guard Prefs.mayLeave(to: u) else { return }
      if Driver.hidden { Driver.opened.append(u.absoluteString) } else { NSWorkspace.shared.open(u) } } }
  /// What an address someone gave comes to. A link to a layer of this file is kept as one, which works wherever the file goes. nil when it can't be used, and then that is said.
  func link(typed s: String) -> TextChange? {
    let t = s.trimmingCharacters(in: .whitespacesAndNewlines); guard let u = URL(string: t), u.scheme?.lowercased() == LayerLink.scheme else { return .link(typed: t) }
    guard let l = LayerLink(u), let mine = url?.standardizedFileURL.path, l.file == mine else { say(Refusal("That link only works on this Mac. For another file, paste its web address")); return nil }
    guard let id = l.layer, let g = engine, g.sync({ g.scene.called(.layer(id)) }) != nil else { say(Refusal("The layer this link was made for is gone")); return nil }; return .link(.layer(id)) }
}

extension Prefs {
  /// Links open without asking, once someone has ticked the box for it.
  static func mayLeave(to u: URL) -> Bool {
    if leaves { return true }; let a = NSAlert(); a.messageText = "You’re leaving Fugma"; a.informativeText = "This link opens in your browser:\n\(u.absoluteString.prefix(200))"; a.addButton(withTitle: "Open link"); a.addButton(withTitle: "Cancel"); a.showsSuppressionButton = true; a.suppressionButton?.title = "Don’t ask again"     // https://help.figma.com/hc/en-us/articles/360040035874
    guard a.ask() == .alertFirstButtonReturn else { return false }; if a.suppressionButton?.state == .on { leaves = true }; return true }
  static var leaves: Bool { get { Share.store.bool(forKey: "leavesByLinks") } set { Share.store.set(newValue, forKey: "leavesByLinks") } }
}

/// While typing, linked words show where they go, in a small window at their side. A click on the address follows it, Edit changes it.
final class LinkCard: NSView {
  private unowned let host: TextEditing; private(set) var spot: LinkSpot?, words: Range<Int>?; private var leaving: Timer?
  init(_ t: TextEditing) { host = t; super.init(frame: .zero); wantsLayer = true; layer?.cornerRadius = 8; layer?.cornerCurve = .continuous; isHidden = true; setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Link"); let s = NSShadow(); s.shadowColor = .black.withAlphaComponent(0.2); s.shadowBlurRadius = 12; s.shadowOffset = NSSize(width: 0, height: -3); shadow = s }
  required init?(coder: NSCoder) { nil }
  override var isFlipped: Bool { true }
  override func updateLayer() { layer?.backgroundColor = UI.panel.cgColor; layer?.borderColor = UI.line.cgColor; layer?.borderWidth = 0.5 }
  override var wantsUpdateLayer: Bool { true }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
  override func mouseDown(with e: NSEvent) {}
  /// `at` is where the words are on the view the card lies on.
  func show(_ s: LinkSpot, _ r: Range<Int>, at: CGRect) {
    leaving?.invalidate(); leaving = nil; guard s != spot || r != words || isHidden else { return }; spot = s; words = r; subviews.forEach { $0.removeFromSuperview() }
    let e = host.editor, go = Button(e.linkName(s.goal), .ghost, help: "Open link") { [weak self] in self?.follow() }, edit = Button("Edit", .ghost, help: "Edit link") { [weak self] in self?.edit() }, rule = NSView()
    let a = min(max(go.intrinsicContentSize.width, 48), 240), b = max(edit.intrinsicContentSize.width, 40); go.translatesAutoresizingMaskIntoConstraints = true; edit.translatesAutoresizingMaskIntoConstraints = true
    go.frame = NSRect(x: 4, y: 4, width: a, height: UI.height); rule.frame = NSRect(x: a + 8, y: 8, width: 1, height: UI.height - 8); rule.wantsLayer = true; effectiveAppearance.performAsCurrentDrawingAppearance { rule.layer?.backgroundColor = UI.line.cgColor }; edit.frame = NSRect(x: a + 13, y: 4, width: b, height: UI.height); for v in [go, rule, edit] { addSubview(v) }
    let size = NSSize(width: a + b + 17, height: UI.height + 8), room = host.bounds, low = at.maxY + 4 + size.height < room.maxY - 72     // the toolbar is down there
    frame = NSRect(x: min(max(at.minX, 8), max(room.width - size.width - 8, 8)).rounded(), y: (low ? at.maxY + 4 : max(at.minY - size.height - 4, 8)).rounded(), width: size.width, height: size.height); isHidden = false; needsDisplay = true; window?.invalidateCursorRects(for: self) }
  /// The way from the words to the card takes a moment.
  func leave() { guard !isHidden, leaving == nil else { return }; leaving = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: false) { [weak self] _ in self?.close() } }
  func stay() { leaving?.invalidate(); leaving = nil }
  func close() { leaving?.invalidate(); leaving = nil; spot = nil; words = nil; isHidden = true }
  func follow() { guard let g = spot?.goal else { return }; let e = host.editor; close(); if case .layer = g { host.finish() }; e.follow(g) }
  func edit() { guard let r = words else { return }; close(); host.choose(r); host.editor.linkBox() }
}
