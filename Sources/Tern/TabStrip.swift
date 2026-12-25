import AppKit
import FigCodec

extension NSDraggingInfo {
  /// The designs among dragged files.
  var designs: [URL] { ((draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []).filter { $0.pathExtension.lowercased() == "fig" } }
  /// Those and pictures, which open as new designs.
  var openable: [URL] { ((draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []).filter { $0.pathExtension.lowercased() == "fig" || Drafts.isPicture($0) } }
}

/// Tabs for open files. Arrows switch, Delete closes, middle click closes, a drag puts them in another order. Tabs shrink first, then scroll.
/// The name of a group stands before its tabs, and a line in its color runs under them. A click on the name folds the group.
/// https://help.figma.com/hc/en-us/articles/5601429983767
final class TabStrip: Control {
  struct Tab { var title: String, edited = false, pinned = false, group: String?; init(_ t: String, edited: Bool = false, pinned: Bool = false, group: String? = nil) { title = t; self.edited = edited; self.pinned = pinned; self.group = group }
    /// An emoji a name begins with stands in the place of the icon.
    var emoji: String? { guard let c = title.first, let u = c.unicodeScalars.first, u.properties.isEmojiPresentation || u.properties.isEmoji && c.unicodeScalars.count > 1 else { return nil }; return String(c) }
    var words: String { emoji == nil ? title : String(title.dropFirst()).trimmingCharacters(in: .whitespaces) } }
  private enum Spot: Equatable { case tab(Int), close(Int), group(String), add }
  var tabs: [Tab] = [] { didSet { made = nil; reveal(); needsDisplay = true } }
  var groups: [TabGroup] = [] { didSet { if groups != oldValue { made = nil; turnFolds(from: oldValue); reveal(); needsDisplay = true } } }
  var index = 0 { didSet { reveal(); needsDisplay = true; setAccessibilityValue(tabs.indices.contains(index) ? tabs[index].title : "") } }
  /// The other half of the tab in front, in a split. Both are lit, and stand side by side.
  var mate: Int? { didSet { if mate != oldValue { needsDisplay = true } } }
  var pick: (Int) -> Void = { _ in }, close: (Int) -> Void = { _ in }, move: (Int, Int, String?) -> Int? = { _, _, _ in nil }, moveGroup: (String, Int) -> Void = { _, _ in }, fold: (String) -> Void = { _ in }, groupMenu: (NSEvent, String) -> Void = { _, _ in }, resized: () -> Void = {}, menuAt: (NSEvent, Int) -> Void = { _, _ in }; var add: (() -> Void)? { didSet { needsDisplay = true } }
  /// The picture of a file, asked for when the pointer rests on its tab.
  var picture: ((Int, @escaping (Any?) -> Void) -> Void)?
  /// Where a tab from another window would go, while it is held over this strip.
  var gap: (to: Int, group: String?)? { didSet { needsDisplay = true } }
  func landing(_ x: CGFloat) -> (to: Int, group: String?) { var p = plan; p.add(-1, after: p.items.last?.id); return TabLayout.spot(-1, at: x + shift, p, room: room, names: Self.wide) }
  /// Takes a tab out of the strip while it is dragged.
  var lift: ((Int) -> TabLift?)?
  /// Forces a look on one tab. Used by the gallery.
  var showsHover: Int? { didSet { spot = showsHover.map { .tab($0) } } }
  private var spot: Spot? { didSet { if spot != oldValue { needsDisplay = true } } }; private var shift: CGFloat = 0 { didSet { needsDisplay = true } }
  private let words = UI.font(11)
  init() { super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.tabGroup); setAccessibilityLabel("Open files") }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 38) }
  override var acceptsFirstResponder: Bool { takesFocus && !tabs.isEmpty }
  private var room: CGFloat { max(0, bounds.width - (add == nil ? 0 : 34)) }
  /// Pinned tabs come first, show only their icon and stay in place while the others scroll.
  private var pins: Int { tabs.prefix { $0.pinned }.count }
  private var lead: CGFloat { now.lead }
  private var whole: CGFloat { now.whole }
  var plan: TabPlan { TabPlan(tabs.enumerated().map { .init($0.offset, pinned: $0.element.pinned, group: $0.element.group) }, groups) }
  private var made: (layout: TabLayout, room: CGFloat)?
  /// Where everything stands, before scrolling.
  private var now: TabLayout { if let m = made, m.room == room { return m.layout }; let l = TabLayout(plan, room: room, names: Self.wide, open: { [opened] in opened[$0.id] ?? ($0.folded ? 0 : 1) }); made = (l, room); return l }
  /// How wide the bar wants to be.
  var wanted: CGFloat { TabLayout(plan, room: .greatestFiniteMagnitude, names: Self.wide, open: { [opened] in opened[$0.id] ?? ($0.folded ? 0 : 1) }).whole + 36 }
  private var most: CGFloat { max(0, whole - room) }
  func rect(_ i: Int) -> NSRect { guard let p = now.tab(i) else { return .zero }; let x = (i < pins ? p.x : p.x - shift).rounded(); return NSRect(x: x, y: 0, width: i < pins ? p.wide : ((p.end - shift).rounded() - x), height: bounds.height) }

  // MARK: Names of groups

  /// A name longer than that is cut off.
  private static let longest: CGFloat = 120
  static func wide(_ g: TabGroup) -> CGFloat { g.name.isEmpty ? 32 : ceil(min((g.name as NSString).size(withAttributes: [.font: UI.font(11, .medium)]).width, longest)) + 28 }
  /// The colored piece with the name.
  func badge(_ g: String) -> NSRect { guard let p = now.parts.first(where: { $0.kind == .group(g) }) else { return .zero }; return NSRect(x: (p.x - shift).rounded() + 6, y: (bounds.height - 20) / 2, width: p.wide - 12, height: 20) }
  private func named(_ g: TabGroup) -> String { g.name.isEmpty ? "Unnamed group" : g.name }
  /// How far a group is unfolded while it opens or closes.
  private var opened: [String: CGFloat] = [:], glide: PlayMotion.Glide?
  private func turnFolds(from old: [TabGroup]) {
    let l = groups.compactMap { g -> (String, CGFloat, CGFloat)? in guard let o = old.first(where: { $0.id == g.id }), o.folded != g.folded else { return nil }; return (g.id, opened[g.id] ?? (o.folded ? 0 : 1), g.folded ? 0 : 1) }
    guard !l.isEmpty else { return }; glide?.stop(); glide = nil; opened = [:]; guard window != nil, !UI.calm else { return }; for x in l { opened[x.0] = x.1 }
    glide = PlayMotion.Glide(self, Pace(.bezier(0, 0, 0.2, 1), 0.18)) { [weak self] t in guard let self else { return false }
      if t >= 0.999 { opened = [:] } else { for x in l { opened[x.0] = x.1 + (x.2 - x.1) * t } }; made = nil; resized(); reveal(); needsDisplay = true; return true } }

  private func cross(_ i: Int) -> NSRect { if i < pins { return .zero }; let q = rect(i); return NSRect(x: q.maxX - 26, y: (bounds.height - 18) / 2, width: 18, height: 18) }
  var plus: NSRect { NSRect(x: min(whole, room) + 6, y: (bounds.height - 24) / 2, width: 24, height: 24) }
  private func reveal() { guard tabs.indices.contains(index), room > 0 else { return }; if index >= pins, let p = now.tab(index) { shift = min(max(shift, p.end - room), p.x - lead) }; shift = min(max(shift, 0), most) }
  override func layout() { super.layout(); reveal() }
  override func draw(_ r: NSRect) {
    NSGraphicsContext.saveGraphicsState(); NSRect(x: 0, y: 0, width: room, height: bounds.height).clip()
    let pins = pins, lead = lead
    for (i, t) in tabs.enumerated() {
      if i == pins, shift > 0 { NSRect(x: lead, y: 0, width: max(room - lead, 0), height: bounds.height).clip() }
      let q = rect(i), on = i == index || i == mate, pair = mate.map { min($0, index) }, over = spot == .tab(i) || spot == .close(i); guard q.intersects(r), q.width > 1 else { continue }
      // While a group folds, what is in a tab is cut off with it.
      let part = q.width < TabLayout.least - 1 && i >= pins; if part { NSGraphicsContext.saveGraphicsState(); q.clip() }; defer { if part { NSGraphicsContext.restoreGraphicsState() } }
      // The open one goes over into the panels below it. The others lie on the bar, with a line between them.
      if on { UI.panel.setFill(); q.fill(); UI.line.setFill(); if pair.map({ i == $0 }) ?? true { NSRect(x: q.minX, y: 0, width: 1, height: q.height).fill() }; if i == pair { NSRect(x: q.maxX - 1, y: 12, width: 1, height: q.height - 24).fill() } else { NSRect(x: q.maxX - 1, y: 0, width: 1, height: q.height).fill() } }
      else { if over { (pressed ? UI.raisedDown : UI.raisedHover).setFill(); NSRect(x: q.minX, y: 0, width: q.width, height: q.height - 1).fill() }; if i + 1 != index, i + 1 != mate { UI.line.setFill(); NSRect(x: q.maxX - 1, y: 12, width: 1, height: q.height - 24).fill() } }
      if i == index, focused { UI.brand.setStroke(); NSBezierPath(roundedRect: q.insetBy(dx: 4.5, dy: 4.5), xRadius: UI.radius, yRadius: UI.radius).stroke() }
      let place = NSRect(x: i < pins ? q.midX - 8 : q.minX + 10, y: q.midY - 8, width: 16, height: 16), ink = i == index || over ? UI.ink : UI.dim
      if let m = t.emoji { write(m, UI.font(12), ink, in: place.insetBy(dx: -2, dy: 0), .center) } else { symbol("doc", 11, ink)?.paint(in: place) }
      if i < pins { if t.edited { UI.accent.setFill(); NSBezierPath(ovalIn: NSRect(x: place.maxX - 1, y: place.minY - 3, width: 6, height: 6)).fill() }; continue }
      write(t.words, words, ink, in: NSRect(x: q.minX + 30, y: 0, width: max(q.width - 60, 0), height: bounds.height))
      let c = cross(i); guard on || over || t.edited else { continue }
      if spot == .close(i) || !t.edited { if spot == .close(i) { UI.raisedDown.setFill(); NSBezierPath(roundedRect: c, xRadius: 4, yRadius: 4).fill() }; symbol("xmark", 9, spot == .close(i) ? UI.ink : UI.dim)?.paint(in: c) }
      else if t.edited { UI.accent.setFill(); NSBezierPath(ovalIn: NSRect(x: c.midX - 3, y: c.midY - 3, width: 6, height: 6)).fill() }
    }
    if pins > 0, shift > 0 { NSRect(x: lead, y: 0, width: max(room - lead, 0), height: bounds.height).clip() }
    for g in groups { guard let a = now.reach(g.id) else { continue }; let q = badge(g.id), c = Self.shade(g.color); guard NSRect(x: a.lowerBound - shift, y: 0, width: a.upperBound - a.lowerBound, height: bounds.height).intersects(r) else { continue }
      c.setFill(); if !g.folded || opened[g.id] != nil { NSRect(x: q.minX, y: bounds.height - 2, width: max((a.upperBound - shift).rounded() - q.minX, 0), height: 2).fill() }
      let p = NSBezierPath(roundedRect: q, xRadius: UI.radius, yRadius: UI.radius); p.fill(); if spot == .group(g.id) { NSColor.black.withAlphaComponent(pressed ? 0.2 : 0.1).setFill(); p.fill() }
      if g.name.isEmpty { NSColor.white.setFill(); NSBezierPath(ovalIn: NSRect(x: q.midX - 3, y: q.midY - 3, width: 6, height: 6)).fill() } else { write(g.name, UI.font(11, .medium), .white, in: q.insetBy(dx: 7, dy: 0), .center) } }
    if let g = gap { let x = (tabs.indices.contains(g.to) ? rect(g.to).minX : min(whole - shift, room)).rounded(); UI.accent.setFill(); NSRect(x: max(x - 1, 0), y: 4, width: 2, height: bounds.height - 8).fill() }
    NSGraphicsContext.restoreGraphicsState()
    if add != nil { if spot == .add { (pressed ? UI.lineHover : UI.raisedDown).setFill(); NSBezierPath(roundedRect: plus, xRadius: UI.radius, yRadius: UI.radius).fill() }; symbol("plus", 12, UI.ink)?.paint(in: plus) }
  }
  private func spot(_ e: NSEvent) -> Spot? {
    let p = convert(e.locationInWindow, from: nil); if add != nil, plus.contains(p) { return .add }; guard p.x < room else { return nil }
    if p.x >= lead, let g = groups.first(where: { badge($0.id).insetBy(dx: -4, dy: -9).contains(p) }) { return .group(g.id) }
    for i in tabs.indices { if i >= pins, p.x < lead { break }; if i >= pins, cross(i).insetBy(dx: -2, dy: -2).contains(p) { return .close(i) }; if rect(i).contains(p) { return .tab(i) } }; return nil }
  private func area(_ s: Spot) -> NSRect { switch s { case .tab(let i): return rect(i); case .close(let i): return cross(i); case .group(let g): return badge(g); case .add: return plus } }
  private func act(_ s: Spot) { switch s { case .tab(let i): if i != index, tabs.indices.contains(i) { index = i; pick(i) }; case .close(let i): if tabs.indices.contains(i) { close(i) }; case .group(let g): fold(g); case .add: add?() } }
  override func mouseEntered(with e: NSEvent) { mouseMoved(with: e) }
  override func mouseMoved(with e: NSEvent) {
    guard isEnabled else { return }; let s = spot(e); guard s != spot else { return }; spot = s
    switch s { case .tab(let i)?: rest(i); case .close(let i)?: Tooltip.schedule("Close (⌘W)", for: cross(i), in: self); case .group(let g)?: if let x = groups.first(where: { $0.id == g }) { let n = plan.members(g).count; Tooltip.schedule("\(named(x)), \(n) \(n == 1 ? "tab" : "tabs")", for: badge(g), in: self) }; case .add?: Tooltip.schedule("New design or open a file", for: plus, in: self); case nil: Tooltip.hide() } }
  /// Another file shows its picture and its whole name, the one in front only its name.
  private func rest(_ i: Int) {
    let t = tabs[i], q = rect(i), name = t.title + (t.edited ? ", not saved yet" : ""); guard i != index, i != mate, let f = picture else { Tooltip.schedule(name, for: q, in: self); return }
    Tooltip.schedule(name, for: q, in: self) { done in f(i) { p in done(p.map { TabCard(t, $0) }) } } }
  override func mouseExited(with e: NSEvent) { spot = nil; Tooltip.hide() }
  override func mouseDown(with e: NSEvent) {
    guard isEnabled, let s = spot(e) else { return }; settle(); if case .tab(let i) = s { act(s); drag(e, i); return }   // switching happens on press, closing on release
    if case .group(let g) = s { pressed = true; if !drag(e, group: g) { pressed = false; act(s) }; pressed = false; return }     // folding happens on release, so that the group can be dragged
    if press(in: area(s), { pressed = $0 }) { act(s) }; spot = nil }
  /// The tab goes along with the pointer, one place at a time.
  private func drag(_ e: NSEvent, _ from: Int) {
    guard let w = window else { return }; var i = from, moving = false, given = false, up: TabLift?; let pinned = tabs[from].pinned
    while let q = w.nextEvent(matching: [.leftMouseDragged, .leftMouseUp, .keyDown]) {
      // Esc puts the tab back; the rest of the drag does nothing.
      if q.type == .keyDown { if q.keyCode == 53, moving { up?.end(); up = nil; given = true }; continue }
      if q.type == .leftMouseUp { up?.drop(NSEvent.mouseLocation); return }; if given { continue }
      let y = convert(q.locationInWindow, from: nil).y, off = y < -14 || y > bounds.height + 14
      if !moving { guard off || abs(q.locationInWindow.x - e.locationInWindow.x) > 6 else { continue }; moving = true; Tooltip.hide() }
      if off { if up == nil { up = lift?(i) }; up?.move(NSEvent.mouseLocation); continue }
      if let u = up { u.end(); up = nil }; guard tabs.count > 1 else { continue }
      // A pinned tab stays among the pinned ones, and the others behind them. Between the name of a group and its last tab it goes into the group.
      let x = convert(q.locationInWindow, from: nil).x, to = TabLayout.spot(i, at: pinned ? x : x + shift, plan, room: room, names: Self.wide); if to.to != i || to.group != tabs[i].group { if let k = move(i, to.to, to.group) { i = k }; spot = nil } }
  }
  /// The whole group goes along with the pointer. False when it was only a click.
  private func drag(_ e: NSEvent, group g: String) -> Bool {
    guard let w = window else { return false }; var moving = false
    while let q = w.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
      if q.type == .leftMouseUp { return moving }
      if !moving { guard abs(q.locationInWindow.x - e.locationInWindow.x) > 6 else { continue }; moving = true; Tooltip.hide() }
      let p = plan, k = TabLayout.spot(group: g, at: convert(q.locationInWindow, from: nil).x + shift, p, room: room, names: Self.wide); var to = p; to.move(group: g, to: k); if to != p { moveGroup(g, k) } }
    return moving }
  override func rightMouseDown(with e: NSEvent) { guard isEnabled else { return }; switch spot(e) { case .tab(let i)?, .close(let i)?: Tooltip.hide(); menuAt(e, i); case .group(let g)?: Tooltip.hide(); groupMenu(e, g); default: super.rightMouseDown(with: e) } }
  override func otherMouseUp(with e: NSEvent) { guard isEnabled else { return }; switch spot(e) { case .tab(let i)?, .close(let i)?: act(.close(i)); default: break } }
  override func scrollWheel(with e: NSEvent) { guard most > 0 else { super.scrollWheel(with: e); return }; shift = min(max(shift - (abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY) ? e.scrollingDeltaX : e.scrollingDeltaY), 0), most) }
  override func keyDown(with e: NSEvent) { switch e.keyCode { case 123: act(.tab(plan.items.indices.last { $0 < index && plan.isShown($0) } ?? index)); case 124: act(.tab(plan.items.indices.first { $0 > index && plan.isShown($0) } ?? index)); case 51, 117: act(.close(index)); default: super.keyDown(with: e) } }
  override func accessibilityChildren() -> [Any]? {
    let p = plan, shown = tabs.indices.filter(p.isShown)
    let n = groups.map { g in Part(self, .disclosureTriangle, "\(named(g)), \(p.members(g.id).count) tabs", value: g.folded ? 0 : 1, on: isEnabled, { [weak self] in self?.badge(g.id) ?? .zero }) { [weak self] in self?.act(.group(g.id)) } }
    let t = shown.map { i in Part(self, .radioButton, tabs[i].title + (tabs[i].pinned ? ", pinned" : "") + (tabs[i].edited ? ", edited" : ""), value: i == index ? 1 : 0, on: isEnabled, { [weak self] in self?.rect(i) ?? .zero }) { [weak self] in self?.act(.tab(i)) } }
    let c = shown.filter { !tabs[$0].pinned }.map { i in Part(self, .button, "Close " + tabs[i].title, on: isEnabled, { [weak self] in self?.cross(i) ?? .zero }) { [weak self] in self?.act(.close(i)) } }
    return kept(n + t + c + (add == nil ? [] : [Part(self, .button, "Open a file", on: isEnabled, { [weak self] in self?.plus ?? .zero }) { [weak self] in self?.act(.add) }])) }
}


/// What shows under a tab the pointer rests on: the file as it was last seen, and its whole name.
final class TabCard: NSView {
  private let tab: TabStrip.Tab, name: NSAttributedString, tall: CGFloat; private static let wide: CGFloat = 240, view = NSSize(width: 224, height: 126)
  override var isFlipped: Bool { true }
  /// `picture` is a surface or an image.
  private let view = CALayer()
  init(_ t: TabStrip.Tab, _ picture: Any?) {
    tab = t; name = NSAttributedString(string: t.title, attributes: [.font: UI.font(11, .semibold), .foregroundColor: UI.ink]); tall = min(ceil(name.boundingRect(with: NSSize(width: Self.view.width, height: 200), options: .usesLineFragmentOrigin).height), 42)
    super.init(frame: NSRect(x: 0, y: 0, width: Self.wide, height: 8 + Self.view.height + 8 + tall + (t.edited ? 18 : 0) + 10)); wantsLayer = true
    let l = view; l.frame = CGRect(x: 8, y: 8, width: Self.view.width, height: Self.view.height); l.contents = picture; if picture == nil { l.backgroundColor = NSColor.gray.withAlphaComponent(0.2).cgColor }; l.contentsGravity = .resizeAspectFill; l.masksToBounds = true; l.cornerRadius = 4; layer?.addSublayer(l) }
  required init?(coder: NSCoder) { nil }
  func show(_ picture: Any) { CATransaction.begin(); CATransaction.setDisableActions(true); view.contents = picture; view.backgroundColor = nil; CATransaction.commit() }
  override func draw(_ r: NSRect) {
    let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8); UI.popover.setFill(); p.fill(); UI.popoverEdge.setStroke(); p.stroke(); let y = 8 + Self.view.height + 8
    name.draw(with: NSRect(x: 8, y: y, width: Self.view.width, height: tall), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    if tab.edited { NSAttributedString(string: "Not saved yet", attributes: [.font: UI.font(11), .foregroundColor: UI.dim]).draw(at: NSPoint(x: 8, y: y + tall + 2)) } }
}
