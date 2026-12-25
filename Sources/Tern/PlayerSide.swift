import AppKit
import FigCodec

/// One flow in the list beside the prototype: its name and what the designer wrote about it.
final class SideFlow: Control {
  static let width: CGFloat = PlaySide.width - 16; private static let pad: CGFloat = 8
  let flow: Start; private let run: () -> Void
  /// The one that plays now.
  var chosen = false { didSet { needsDisplay = true; setAccessibilityValue(chosen ? 1 : 0) } }
  init(_ f: Start, run r: @escaping () -> Void) {
    flow = f; run = r; super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.radioButton); setAccessibilityLabel(f.about.isEmpty ? f.name : "\(f.name), \(f.about)"); setAccessibilityValue(0)
    if width(f.name, UI.font(11, .medium)) > Self.width - Self.pad * 2 { toolTip = f.name } }
  required init?(coder: NSCoder) { nil }
  private var about: NSAttributedString? { flow.about.isEmpty ? nil : NSAttributedString(string: flow.about, attributes: [.font: UI.font(11), .foregroundColor: UI.dim]) }
  private lazy var tall: CGFloat = about.map { ceil($0.boundingRect(with: NSSize(width: Self.width - Self.pad * 2, height: 10_000), options: [.usesLineFragmentOrigin, .usesFontLeading]).height) } ?? 0
  override var intrinsicContentSize: NSSize { NSSize(width: Self.width, height: 32 + (tall > 0 ? tall + 4 : 0)) }
  override var acceptsFirstResponder: Bool { takesFocus }
  override func draw(_ r: NSRect) {
    box(chosen ? (pressed || hovering ? UI.tintDown : UI.tint) : pressed ? UI.raisedDown : hovering ? UI.raised : .clear, nil, focus: focused); let w = bounds.width - Self.pad * 2
    write(flow.name, UI.font(11, .medium), UI.ink, in: NSRect(x: Self.pad, y: 0, width: w, height: 32)); about?.draw(with: NSRect(x: Self.pad, y: 28, width: w, height: tall + 2), options: [.usesLineFragmentOrigin, .usesFontLeading]) }
  override func mouseDown(with e: NSEvent) { guard isEnabled else { return }; Tooltip.hide(); if press(in: bounds, { pressed = $0 }) { run() } }
  override func accessibilityPerformPress() -> Bool { guard isEnabled else { return false }; run(); return true }
  override func keyDown(with e: NSEvent) { switch e.keyCode { case 36, 49, 76: run(); case 125: step(1); case 126: step(-1); default: super.keyDown(with: e) } }
  private func step(_ d: Int) { let l = superview?.subviews.compactMap { $0 as? SideFlow } ?? []; guard let i = l.firstIndex(where: { $0 === self }), l.indices.contains(i + d) else { return }; window?.makeFirstResponder(l[i + d]); l[i + d].scrollToVisible(l[i + d].bounds) }
}

/// The flows of the page, beside the prototype.
final class PlaySide: NSView {
  static let width: CGFloat = 240
  private final class Pile: NSStackView { override var isFlipped: Bool { true } }
  let rows: [SideFlow]
  /// The screen that the flow which plays starts at.
  var now = -1 { didSet { for r in rows { r.chosen = r.flow.screen == now } } }
  init(_ l: [Start], pick: @escaping (Int) -> Void) {
    rows = l.map { f in SideFlow(f) { pick(f.screen) } }; super.init(frame: .zero); fill(UI.panel)
    let head = label("Flows", 11, UI.ink), s = NSScrollView(), p = Pile(views: rows), line = NSView(); line.fill(UI.line); head.font = UI.font(11, .semibold); p.orientation = .vertical; p.alignment = .leading; p.spacing = 2; p.edgeInsets = NSEdgeInsets(top: 0, left: 8, bottom: 12, right: 8)
    s.drawsBackground = false; s.hasVerticalScroller = true; s.verticalScroller = SlimScroller(); s.scrollerStyle = .overlay; s.autohidesScrollers = true; s.documentView = p
    for v in [head, s, line, p] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false }; for v in [head, s, line] as [NSView] { addSubview(v) }
    NSLayoutConstraint.activate([head.topAnchor.constraint(equalTo: topAnchor, constant: 12), head.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16), s.topAnchor.constraint(equalTo: topAnchor, constant: 36), s.leadingAnchor.constraint(equalTo: leadingAnchor), s.trailingAnchor.constraint(equalTo: trailingAnchor), s.bottomAnchor.constraint(equalTo: bottomAnchor),
      p.topAnchor.constraint(equalTo: s.contentView.topAnchor), p.leadingAnchor.constraint(equalTo: s.contentView.leadingAnchor), p.widthAnchor.constraint(equalToConstant: Self.width), line.topAnchor.constraint(equalTo: topAnchor), line.leadingAnchor.constraint(equalTo: leadingAnchor), line.trailingAnchor.constraint(equalTo: trailingAnchor), line.heightAnchor.constraint(equalToConstant: 1), widthAnchor.constraint(equalToConstant: Self.width)])
    setAccessibilityElement(true); setAccessibilityRole(.radioGroup); setAccessibilityLabel("Flows") }
  required init?(coder: NSCoder) { nil }
}

/// What the options of the player switch on and off. Every time a prototype is played it starts with the bar, the shortcuts and the hints on.
extension Player {
  func options(from b: Button) {
    func key(_ s: String) -> String { keysOff ? "" : s }
    var l = [MenuEntry("Show hotspot hints", icon: "hand.point.up.left", shortcut: key("L")) { [weak self] in self?.flash(2) }, .separator,
      MenuEntry("Fit to window", shortcut: key(actual ? "F" : ""), checked: !actual) { [weak self] in if self?.actual == true { self?.toggleSize() } }, MenuEntry("Actual size (100%)", shortcut: key(actual ? "" : "F"), checked: actual) { [weak self] in if self?.actual == false { self?.toggleSize() } }, .separator]
    if !starts.isEmpty { l.append(MenuEntry("Show sidebar", checked: sideShown) { [weak self] in self?.toggleSide() }) }
    l += [MenuEntry("Enable \(appName) shortcuts", checked: !keysOff) { [weak self] in self?.toggleKeys() }, MenuEntry("Show hints on click", checked: !hintsOff) { [weak self] in self?.hintsOff.toggle() }, .separator, MenuEntry("Hide UI", shortcut: key("⌘\\")) { [weak self] in self?.toggleUI() }]
    MenuList.show(l, from: b.bounds, in: b) }
  /// The bar and the list of flows, or the prototype alone.
  func toggleUI() { uiHidden.toggle(); arrange(); if uiHidden { window?.makeFirstResponder(touch); say("Press \(KeyMap.label("⌘\\")) to show the UI again") } else { Toast.clear() } }
  func toggleSide() { sideShown.toggle(); arrange() }
}
