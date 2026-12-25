import AppKit
import FigCodec

/// Groups of tabs: what the menus of a tab and of a group's name do, and the small window for its name and color.
/// https://help.figma.com/hc/en-us/articles/5601429983767
extension TabStrip {
  private static let shades: [NSColor] = [UI.pair(UI.c(117, 117, 117), UI.c(116, 116, 116)), UI.pair(UI.c(0, 118, 212), UI.c(3, 119, 197)), UI.pair(UI.c(135, 60, 235), UI.c(144, 80, 236)), UI.pair(UI.c(210, 40, 157), UI.c(195, 61, 153)), UI.pair(UI.c(216, 48, 24), UI.c(208, 65, 46)), UI.pair(UI.c(16, 130, 72), UI.c(21, 133, 78)), UI.pair(UI.c(0, 124, 132), UI.c(8, 128, 134))]
  /// The color of a group. White words can be read on each.
  static func shade(_ i: Int) -> NSColor { shades[((i % shades.count) + shades.count) % shades.count] }
}

extension Browser {
  /// What the menu of a tab offers about groups.
  func groupEntries(_ s: Session) -> [MenuEntry] {
    var add = MenuEntry("Add to Tab Group", icon: "folder"); add.more = [MenuEntry("New Tab Group", icon: "plus") { [weak self] in self?.found(with: s) }]; let others = groups.filter { $0.id != s.group }
    if !others.isEmpty { add.more.append(.separator); for g in others { var m = MenuEntry(g.name.isEmpty ? "Unnamed group" : g.name) { [weak self] in self?.arrange { $0.join(s.id, g.id) }; self?.showing(s) }; m.swatch = TabStrip.shade(g.color); add.more.append(m) } }
    return [add] + (s.group == nil ? [] : [MenuEntry("Remove from Tab Group") { [weak self] in self?.arrange { $0.leave(s.id) } }]) }
  /// The file in front never hides in a folded group.
  private func showing(_ s: Session) { if s === session, let g = s.group { arrange { $0.change(g) { $0.folded = false } } } }
  func found(with s: Session) {
    // The first color no group has yet.
    let taken = Set(groups.map(\.color)), g = TabGroup(color: TabGroup.colors.indices.first { !taken.contains($0) } ?? groups.count % TabGroup.colors.count); arrange { $0.found(g, with: s.id) }; nameGroup(g.id) }
  func fold(_ g: String) {
    guard let now = groups.first(where: { $0.id == g }) else { return }; let front = session
    guard !now.folded, front?.group == g, let id = front?.id else { arrange { $0.change(g) { $0.folded.toggle() } }; return }
    // The file in front goes away with its group, so another one takes over.
    var p = tabPlan; p.change(g) { $0.folded = true }; if let n = p.heir(id), let k = sessions.firstIndex(where: { $0.id == n }) { activate(k) } else { goHome() }; arrange { $0.change(g) { $0.folded = true } } }
  func groupMenu(_ e: NSEvent, _ g: String) { ContextMenu.show(entries(group: g), at: e, in: shell.tabs) }
  func entries(group g: String) -> [MenuEntry] {
    guard let now = groups.first(where: { $0.id == g }) else { return [] }; var c = MenuEntry("Change color"); c.more = TabGroup.colors.indices.map { i in var m = MenuEntry(TabGroup.colors[i], checked: i == now.color) { [weak self] in self?.arrange { $0.change(g) { $0.color = i } } }; m.swatch = TabStrip.shade(i); return m }
    return [MenuEntry("Rename", icon: "pencil") { [weak self] in self?.nameGroup(g) }, c, .separator, MenuEntry("Ungroup") { [weak self] in self?.arrange { $0.ungroup(g) } }, MenuEntry("Delete", icon: "trash", destructive: true) { [weak self] in guard let self else { return }; shut(sessions.filter { $0.group == g }) }] }
  /// Asks for the name and the color. The tab bar shows both at once.
  func nameGroup(_ g: String) {
    guard let now = groups.first(where: { $0.id == g }) else { return }; shell.layoutSubtreeIfNeeded()
    let v = TabGroupPanel(now) { [weak self] n, c in self?.arrange { $0.change(g) { $0.name = n; $0.color = c } } }; Popup.show(v, from: shell.tabs.badge(g), in: shell.tabs, focus: v.name) }
}

/// The name of a group and a row of colors.
final class TabGroupPanel: NSView {
  let name = Field("", numeric: false, help: "Name of the group"), colors: ColorRow
  override var isFlipped: Bool { true }
  init(_ g: TabGroup, _ change: @escaping (String, Int) -> Void) {
    colors = ColorRow(g.color); super.init(frame: NSRect(x: 0, y: 0, width: 220, height: 84)); var words = g.name; setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Tab group")
    name.placeholder = "Name this group"; name.value = g.name; name.frame = NSRect(x: 12, y: 12, width: 196, height: UI.height); colors.frame = NSRect(x: 12, y: 48, width: 196, height: 24)
    for v in [name, colors] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = true; addSubview(v) }
    func say() { change(words.trimmingCharacters(in: .whitespacesAndNewlines), colors.index) }
    name.typed = { words = $0; say() }; name.commit = { words = $0; say(); if NSApp.currentEvent?.type == .keyDown, [36, 76].contains(NSApp.currentEvent?.keyCode) { Popup.current?.close() } }; colors.pick = { _ in say() } }
  required init?(coder: NSCoder) { nil }
}

/// Round colors to choose one from. Arrows go from one to the next.
final class ColorRow: Control {
  private(set) var index: Int; var pick: (Int) -> Void = { _ in }; private var hot: Int? { didSet { if hot != oldValue { needsDisplay = true } } }
  init(_ i: Int) { index = i; super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.radioGroup); setAccessibilityLabel("Color") }
  required init?(coder: NSCoder) { nil }
  override var acceptsFirstResponder: Bool { takesFocus }
  func rect(_ i: Int) -> NSRect { let n = CGFloat(TabGroup.colors.count), step = (bounds.width - 20) / max(n - 1, 1); return NSRect(x: (CGFloat(i) * step).rounded(), y: (bounds.height - 20) / 2, width: 20, height: 20) }
  override func draw(_ r: NSRect) {
    for i in TabGroup.colors.indices { let q = rect(i), on = i == index; TabStrip.shade(i).setFill(); NSBezierPath(ovalIn: q.insetBy(dx: on ? 4 : 3, dy: on ? 4 : 3)).fill()
      if on || hot == i { let p = NSBezierPath(ovalIn: q.insetBy(dx: 1, dy: 1)); p.lineWidth = on ? 2 : 1; (on ? focused ? UI.brand : TabStrip.shade(i) : UI.lineHover).setStroke(); p.stroke() } } }
  func choose(_ i: Int) { guard TabGroup.colors.indices.contains(i) else { return }; index = i; needsDisplay = true; pick(i) }
  private func spot(_ e: NSEvent) -> Int? { let p = convert(e.locationInWindow, from: nil); return TabGroup.colors.indices.first { rect($0).insetBy(dx: -4, dy: -4).contains(p) } }
  override func mouseMoved(with e: NSEvent) { let i = spot(e); guard i != hot else { return }; hot = i; if let i { Tooltip.schedule(TabGroup.colors[i], for: rect(i), in: self) } else { Tooltip.hide() } }
  override func mouseExited(with e: NSEvent) { hot = nil; super.mouseExited(with: e) }
  override func mouseDown(with e: NSEvent) { if let i = spot(e) { choose(i) } }
  override func keyDown(with e: NSEvent) { switch e.keyCode { case 123, 126: choose(max(index - 1, 0)); case 124, 125: choose(min(index + 1, TabGroup.colors.count - 1)); case 36, 76: Popup.current?.close(); default: super.keyDown(with: e) } }
  override func accessibilityChildren() -> [Any]? { kept(TabGroup.colors.indices.map { i in Part(self, .radioButton, TabGroup.colors[i], value: i == index ? 1 : 0, on: isEnabled, { [weak self] in self?.rect(i) ?? .zero }) { [weak self] in self?.choose(i) } }) }
}
