import AppKit
import FigCodec

/// What can be done with a flow from the panel: select its frame, copy a link that plays it, and play it. The buttons show while the pointer is near, as in Figma.
/// https://help.figma.com/hc/en-us/articles/360039823894
extension Editor {
  /// A link that opens this design and plays the prototype from this frame. It works on this Mac, as the design is a file on it.
  func copyFlow(_ screen: Int) {
    guard let g = engine, let u = url, let l = LayerLink(file: u.standardizedFileURL.path, layer: g.sync { g.scene.guid(of: screen) }, plays: true).url else { NSSound.beep(); return }
    Share.copy(l.absoluteString); if let r = root { Toast.show("Copied a link that works on this Mac", .done, in: r) } }
  /// Whether a flow can start at this frame, and none does. https://help.figma.com/hc/en-us/articles/360040314193
  func canStart(_ n: Node) -> Bool { guard let g = engine, ["CANVAS", "SECTION"].contains(n.parent?.p.type ?? "") else { return false }; return g.sync { g.scene.playable(n.index) && g.scene.playTraits(n).start == nil } }
  @objc func addStart() { guard let n = canvas.selected, canStart(n) else { say(Refusal("Select a frame on the page first")); return }; linker.nameNext(); act { g in (try g.scene.changePlay(n, .start(g.scene.nextFlow(self.pageIndex))), [n]) } }
  /// Stays in place while the frame around it scrolls. The list of layers says so. https://help.figma.com/hc/en-us/articles/360039818734
  func stays(_ n: Node) -> Bool { guard let g = engine, let p = n.parent, p.p.type != "CANVAS", p.p.type != "SECTION" else { return false }; return g.sync { g.scene.staysFixed(n) } }
  /// Plays from a frame that a link leads to, as soon as its page is there.
  func play(from id: GUID, tries: Int = 100) {
    guard let g = engine else { return }; let way = g.sync { g.scene.position(id).flatMap { i in g.scene.climb(i).map { (i, $0.page) } } }; guard let (i, page) = way else { return }
    guard ready, pageIndex == page, canvas.page != nil else { if tries > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.play(from: id, tries: tries - 1) } }; return }
    browser.start(playing: i) }
  /// The end of a flow's line in the list of them.
  func flowLine(_ f: Start) -> NSView {
    let l = [Button("", icon: "scope", .ghost, help: "Select frame") { [weak self] in _ = self?.seek(f.screen) }, Button("", icon: "link", .ghost, help: "Copy link") { [weak self] in self?.copyFlow(f.screen) }, Button("", icon: "play", .ghost, help: "Preview") { [weak self] in self?.browser.preview(from: f.screen) }]
    for (b, w) in zip(l, ["Select frame of", "Copy link to", "Preview"]) { b.setAccessibilityLabel("\(w) “\(f.name)”") }
    return NearRow(FlowRow(f.name) { [weak self] in _ = self?.seek(f.screen) }, l) }
}

/// A row with buttons at its end that show while the pointer is over it, or while one of them has the keyboard.
final class NearRow: NSStackView {
  private let ends: [Button]
  init(_ main: NSView, _ l: [Button]) {
    ends = l; super.init(frame: .zero); distribution = .fill; spacing = 0; main.setContentHuggingPriority(.init(1), for: .horizontal); main.setContentCompressionResistancePriority(.init(1), for: .horizontal)
    addArrangedSubview(main); for b in l { b.shy = true; b.setContentHuggingPriority(.required, for: .horizontal); addArrangedSubview(b); b.widthAnchor.constraint(equalToConstant: 24).isActive = true } }
  required init?(coder: NSCoder) { nil }
  override func updateTrackingAreas() { super.updateTrackingAreas(); trackingAreas.filter { $0.owner === self }.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self)) }
  private func near(_ on: Bool) { for b in ends { b.near = on } }
  override func mouseEntered(with e: NSEvent) { near(true) }
  override func mouseExited(with e: NSEvent) { near(false) }
  override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window == nil { near(false) } }
}

/// Tells buttons in the heading of a group when the pointer is anywhere in the group.
final class NearGroup: NSResponder {
  private let ends: [Button]; private static var key: UInt8 = 0
  init(_ g: Group, _ l: [Button]) {
    ends = l; super.init(); for b in l { b.shy = true }; g.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self)); objc_setAssociatedObject(g, &Self.key, self, .OBJC_ASSOCIATION_RETAIN) }
  required init?(coder: NSCoder) { nil }
  override func mouseEntered(with e: NSEvent) { for b in ends { b.near = true } }
  override func mouseExited(with e: NSEvent) { for b in ends { b.near = false } }
}
