import AppKit
import FigCodec

/// Shared styles of one open file: the lists people choose from, and the work of bringing layers in line after a style changed.
final class StyleDesk {
  private static let desks = NSMapTable<Engine, StyleDesk>.weakToStrongObjects()
  static func of(_ e: Editor) -> StyleDesk? { guard let g = e.engine else { return nil }; if let d = desks.object(forKey: g) { return d }; let d = StyleDesk(g, e); desks.setObject(d, forKey: g); return d }
  private weak var engine: Engine?; private weak var editor: Editor?; private let queue = DispatchQueue(label: "styles", qos: .userInitiated); private var busy = false, again = false; private let door = NSLock()
  /// The lists as last read, so a list is there at once when it opens.
  var lists: [StyleKind: [SharedStyle]] = [:] { didSet { stamp += 1 } }; var ready = false
  /// Counts how often what the list shows was set.
  private(set) var stamp = 0
  /// What is chosen in the list of the file's styles, the folders that are closed there, the folder that gets a name next, and a style that is being made.
  var chosen: StyleChoice?, naming: (kind: StyleKind, path: [String])?, making: StyleMaking?
  var shut: [StyleKind: Set<[String]>] = [:] { didSet { stamp += 1 } }
  /// The style whose settings are open in the panel, and the colour chosen along its gradient.
  /// `alone` when the open style was opened from the list of styles, and not from a layer that uses it.
  var open: (id: GUID, slot: StyleSlot)?, alone = false, stop = 0, seen = CGRect.null; private weak var session: Session?
  /// The longest turn and how long the last change took to reach everything, for the test driver.
  var worst = 0.0, took = 0.0, turns = 0
  private init(_ g: Engine, _ e: Editor) { engine = g; editor = e; g.sync { g.scene.onStyleWork { [weak self] in self?.wake() } } }

  /// Reads the lists away from the main thread.
  func read(_ done: @escaping () -> Void) {
    queue.async { [weak self] in guard let self, let g = engine else { return }
      let l = g.shared { _ in g.scene.readyStyles(); return Dictionary(uniqueKeysWithValues: StyleKind.all.map { ($0, g.scene.sharedStyles($0)) }) }
      DispatchQueue.main.async { self.lists = l; self.ready = true; if let e = self.editor, e.engine === g, e.canvas.selected == nil, e.ready, !e.handover.inspecting { e.pagePanel?.show(); if self.alone, let a = e.asides["style"], let r = (self.open?.id).flatMap({ e.pagePanel?.place($0) }) { var b = a; b.from = r.0; b.spot = r.1; e.asides["style"] = b; e.settle() }; if self.making?.nodes.isEmpty == true { e.loneStyle(); e.settle() } }; done() } } }
  /// Before a change: which page has to follow.
  func ready(_ e: Editor) { guard let g = engine, e.engine === g else { return }; session = e.browser.session; g.sync { g.scene.show(e.canvas.page) } }
  private func wake() { door.lock(); defer { door.unlock() }; if busy { again = true; return }; busy = true; queue.async { [weak self] in self?.work() } }
  /// Short turns, so whoever needs the document never waits long. What changed on screen is drawn a few times a second.
  private func work() {
    guard let g = engine else { return }; let from = CACurrentMediaTime(); var areas: [CGRect] = [], drawn = from; worst = 0; turns = 0
    func draw() { guard !areas.isEmpty else { return }; let a = areas.count > 80 ? [areas.reduce(CGRect.null) { $0.union($1) }] : areas; areas = []; drawn = CACurrentMediaTime()
      DispatchQueue.main.async { [weak self] in guard let self, let e = editor, e.engine === g else { return }; e.canvas.invalidate(a) } }
    DispatchQueue.main.async { [weak self] in guard let self, let e = editor, e.engine === g else { return }; let v = e.canvas.visiblePage; door.lock(); seen = v; door.unlock() }
    while true {
      door.lock(); again = false; let seen = seen; door.unlock(); let t = CACurrentMediaTime(), s = session
      // While a page is being read nothing changes, so all of it is read the same way.
      let w: StyleWork? = g.shared { _ in if let s { guard s.complete || s.page == nil else { return nil }; g.scene.show(s.page) }; if !seen.isNull { g.scene.look(at: seen) }; let w = g.scene.styleWork(0.005); if case .more(let r) = w, !r.isEmpty { return .more(g.painter.affected(r)) }; return w }
      guard let w else { usleep(20000); continue }
      switch w {
      case .search(let f): f()
      case .more(let r): worst = max(worst, CACurrentMediaTime() - t); turns += 1; areas += r; if CACurrentMediaTime() - drawn > 0.12 { draw() }
      case .idle: draw(); door.lock(); if again { door.unlock(); continue }; busy = false; door.unlock(); took = CACurrentMediaTime() - from
        DispatchQueue.main.async { [weak self] in guard let self, let e = editor, e.engine === g else { return }; e.safety.changed(e)
          if turns > 0, let n = e.canvas.selected, e.texting == nil, Popup.current == nil, !(e.window.firstResponder is NSText) { e.fill(n) } }
        return }
    }
  }
}
extension Engine {
  /// Everything that changed, once styles have reached every layer that uses them. Not for the main thread while there is much to do.
  func settled() -> FigDocument.Changes {
    while true { let w: StyleWork = shared { _ in scene.styleWork(0.02) }; switch w { case .idle: return sync { scene.doc.changes }; case .search(let f): f(); case .more: break } } }
}

/// Which shared styles the selected layers use, and everything that can be done with them.
final class StylePanel: NSStackView {
  private weak var editor: Editor?, making: StyleMaking?; private let nodes: [Node], desk: StyleDesk; private var uses: [StyleSlot: Use] = [:], letters: Range<Int>?, model: TextModel?
  private enum Use { case none, one(SharedStyle), lost, mixed }
  static let names: [StyleSlot: String] = [.text: "Text", .fill: "Fill", .stroke: "Stroke", .effect: "Effects", .grid: "Layout guide"]

  init?(_ e: Editor, _ l: [Node]) {
    guard !l.isEmpty, let d = StyleDesk.of(e) else { return nil }
    d.alone = false; d.chosen = nil; editor = e; nodes = l; desk = d; super.init(frame: .zero); orientation = .vertical; alignment = .leading; spacing = 0
    look(); if !d.ready { d.read { [weak self] in guard let self, let e = editor, e.stylePanel === self else { return }; let was = report; look(); if report != was { e.rebuild() } } }
  }
  /// The settings of one style by itself.
  init(_ e: Editor, only t: SharedStyle, _ s: StyleSlot, _ d: StyleDesk) {
    editor = e; nodes = []; desk = d; super.init(frame: .zero); orientation = .vertical; alignment = .leading; spacing = 0 }
  /// The settings of a style that isn't in the design yet.
  init(_ e: Editor, making m: StyleMaking, _ d: StyleDesk) { editor = e; making = m; nodes = []; desk = d; super.init(frame: .zero); orientation = .vertical; alignment = .leading; spacing = 0 }
  required init?(coder: NSCoder) { nil }
  private var slots: [StyleSlot] { guard let g = editor?.engine else { return [] }; let all = nodes.map { g.scene.slots($0) }; return StyleSlot.allCases.filter { s in all.allSatisfy { $0.contains(s) } } }
  private func look() {
    guard let g = editor?.engine else { return }; uses = [:]
    let all = g.sync { nodes.prefix(200).map { g.scene.styleUses($0) } }
    for s in slots {
      let l = all.map { u -> (String, Use) in switch u[s] ?? .none { case .none: return ("", .none); case .one(let t): return ("\(t.id)", .one(t)); case .lost: return ("?", .lost) } }
      uses[s] = Set(l.map(\.0)).count == 1 ? l[0].1 : .mixed } }
  /// Follows the letters selected while typing.
  func typing(_ m: TextModel, _ r: Range<Int>?) -> Bool {
    guard editor?.texting != nil, let g = editor?.engine else { return false }; let was = uses[.text]; letters = r; model = m
    let u = g.sync { g.scene.styleUse(m, r) }; let now: Use; switch u { case .one(let s)?: now = .one(s); case .lost?: now = .lost; case nil: now = .mixed; default: now = .none }
    func id(_ u: Use?) -> String { switch u { case .one(let s)?: return "\(s.id)"; case .mixed?: return "m"; case .lost?: return "?"; default: return "" } }
    uses[.text] = now; return id(was) != id(now) }

  /// What stands in place of the settings of `s`: one row with the style and, while the style itself is changed, what it holds. nil when there is no style, or several.
  func rows(_ s: StyleSlot, open spot: ((NameTag) -> Void)? = nil) -> [NSView]? {
    let tag = NameTag(), out: () -> Void = { [weak self] in self?.detach(s) }
    switch uses[s] ?? .none { case .none, .mixed: return nil
    case .lost: tag.source = ColourTag(id: 0, isStyle: true, name: "Missing style", worth: "It isn't kept in this file", drop: out); tag.sample = { UI.symbol("questionmark.square.dashed", 12, UI.dim)?.paint(in: $0) }
    case .one(let t): tag.source = ColourTag(id: t.id, isStyle: true, name: t.name, worth: t.note.isEmpty ? StyleLook.words(t) : t.note, drop: out); tag.sample = { StyleLook.sample(t, $0) }; tag.choices = { [weak self, weak tag] in tag.flatMap { self?.menu(s, t, $0) } ?? [] }
      if let o = desk.open, o.id == t.id, o.slot == s, t.isOwn { editor?.offer(sheet(s, t, from: tag)) } }
    tag.open = { [weak self, weak tag] in if let tag { self?.choose(s, tag) } }; spot?(tag)
    return [Group.row(tag, s == .text ? nil : Button("", icon: "minus", .ghost, help: "Remove") { [weak self] in self?.remove(s) })] }
  /// The window with what a style is: its name, what it is for and what it holds.
  func sheet(_ s: StyleSlot, _ t: SharedStyle, from v: NSView, at r: NSRect? = nil) -> Aside {
    var a = Aside("style", "Edit \(s.kind.word) style", from: v) { self.settings(s, t) }; a.spot = r; let d = desk
    a.closed = { [weak e = editor] in guard d.open != nil else { return }; d.open = nil; let was = d.alone; d.alone = false; if was, e?.canvas.selected == nil { e?.pagePanel?.show() } }; return a }
  /// Takes the style away and with it what it brought.
  private func remove(_ s: StyleSlot) {
    guard let e = editor else { return }; let l = nodes; e.styled { g in (try g.scene.recorded { _ = try g.scene.leave(l, s)
      for n in l { switch s { case .fill: for i in (n.p.fills ?? []).indices.reversed() { _ = try g.scene.change([(n, [.paint(.fills, .remove(i))])]) }; case .stroke: for i in (n.p.strokes ?? []).indices.reversed() { _ = try g.scene.change([(n, [.paint(.strokes, .remove(i))])]) }
        case .effect: for i in (n.p.effects ?? []).indices.reversed() { _ = try g.scene.change([(n, [.effect(.remove(i))])]) }; case .grid: for i in g.scene.grids(n).list.indices.reversed() { _ = try g.scene.change(grids: n, .remove(i)) }; case .text: break } } }, nil) } }
  func has(_ s: StyleSlot) -> Bool { slots.contains(s) }
  private func tools(_ main: NSView, _ l: [NSView]) -> NSStackView { l.count == 1 ? Group.row(main, l[0]) : { let s = NSStackView(views: [main] + l); main.setContentHuggingPriority(.init(1), for: .horizontal); s.distribution = .fill; s.spacing = 4; return s }() }
  func menu(_ s: StyleSlot, _ t: SharedStyle?, _ b: NSView) -> [MenuEntry] {
    var out = [MenuEntry("Change style…") { [weak self] in DispatchQueue.main.async { self?.choose(s, b) } }, MenuEntry("Detach style") { [weak self] in self?.detach(s) }]
    guard let t else { return out }; let own = t.isOwn, shut = desk.open.map { $0.id == t.id && $0.slot == s } != true
    out += [.separator] + (own ? [] : [.header("From another file")]) + [MenuEntry(shut ? "Edit style" : "Close settings", enabled: own) { [weak self] in guard let self else { return }; if shut { desk.open = (t.id, s); desk.stop = 0; editor?.wantsAside = "style"; editor?.rebuild() } else { SideWindow.current?.close() } },
      MenuEntry("Update style to match layer", enabled: own && nodes.count == 1 && editor?.texting == nil) { [weak self] in guard let self else { return }; change(t, .like(nodes[0], s)) },
      MenuEntry("Rename…", enabled: own) { [weak self] in DispatchQueue.main.async { guard let self else { return }; NameBox.ask("Rename style", t.name, "Rename", b) { self.change(t, .name($0)) } } }, .separator,
      MenuEntry("Delete style", enabled: own, destructive: true) { [weak self] in guard let self else { return }; desk.open = nil; editor?.styled { g in (try g.scene.delete(t), nil) }; refresh(); if let r = editor?.root { Toast.show("Style deleted. Layers keep their look.", .done, in: r) } }]
    return out }

  // MARK: What can be done
  private func refresh() { desk.read {} }
  func change(_ t: SharedStyle, _ c: StyleChange) { if let making { making.put(c); return }; guard let e = editor else { return }; let l = nodes; desk.ready(e); e.styled { g in (try g.scene.change(t, c, first: l), nil) }; refresh() }
  func choose(_ s: StyleSlot, _ from: NSView) {
    guard let e = editor, from.window != nil else { return }; var now: GUID?; if case .one(let t)? = uses[s] { now = t.id }
    let one = nodes.count == 1 && e.texting == nil
    StylePicker.show(desk, s.kind, now, from, make: one ? { [weak self, weak from] in DispatchQueue.main.async { guard let self, let from else { return }; self.editor?.newStyle(s, self.nodes, from: from) } } : nil) { [weak self] in self?.use(s, $0) }
  }
  func use(_ s: StyleSlot, _ t: SharedStyle) {
    guard let e = editor else { return }
    if s == .text, let w = e.texting { w.alter { k, m, r in try k.wear(&m, r, t) }; return }
    let l = nodes; e.styled { g in (try g.scene.wear(l, s, t), nil) } }
  func detach(_ s: StyleSlot) {
    guard let e = editor else { return }; if s == .text, let w = e.texting { w.alter { k, m, _ in try k.leave(&m) }; return }
    let l = nodes; e.styled { g in (try g.scene.leave(l, s), nil) } }
  func make(_ s: StyleSlot, _ name: String) { guard let e = editor else { return }; let n = nodes[0]; e.styled { g in let (x, t) = try g.scene.newStyle(name, from: n, s); _ = t; return (x, nil) }; refresh() }

  // MARK: Settings of a style, under its row
  func settings(_ s: StyleSlot, _ t: SharedStyle) -> [NSView] {
    guard let e = editor else { return [] }; let name = Field("", numeric: false, help: "Style name"); name.value = t.name; name.commit = { [weak self] in self?.change(t, .name($0)) }
    let note = NoteField(making?.draft.note ?? t.note, blank: "What’s it for?"); note.setAccessibilityLabel("What this style is for"); note.commit = { [weak self] in self?.change(t, .note($0)) }; making?.hold(name, note)
    var out: [NSView] = [Setting("Name", name, wide: 144), Setting("Description", note, wide: 144)] + (t.kind == .text ? [] : [SideLine()]); func row(_ n: String, _ v: NSView) -> Setting { Setting(n, v, wide: 144) }
    func number(_ c: String, _ v: CGFloat, _ range: ClosedRange<Double>, _ help: String, _ suffix: String = "", _ set: @escaping (CGFloat) -> Void) -> Field { let f = Field(c, suffix: suffix, range: range, help: help); f.value = Field.text(Double(v)); f.commit = { if let v = Double($0) { set(CGFloat(v)) } }; f.scrubbed = { set(CGFloat($0)) }; return f }
    func trying(_ l: [Edit]) { if e.texting == nil, let n = nodes.last { e.tryOut(n, l) } }
    switch t.kind {
    case .fill: let list: PaintList = s == .stroke ? .strokes : .fills
      for (i, p) in t.paints.enumerated().reversed() {
        let f = ColorField(), send = { [weak self] (c: PaintChange) in self?.change(t, .paint(c)); return () }
        if t.paints.count > 1 || !p.visible { let eye = Button("", icon: p.visible ? "eye" : "eye.slash", .ghost, help: p.visible ? "Hide" : "Show") { send(.visible(i, !p.visible)) }, less = Button("", icon: "minus", .ghost, help: "Remove") { send(.remove(i)) }; less.isEnabled = t.paints.count > 1; for b in [eye, less] { b.widthAnchor.constraint(equalToConstant: 24).isActive = true }
          out.append(tools(label(p.type == 0 ? "Solid" : p.isGradient ? "Gradient" : "Image", 11), [eye, less])) }
        if p.type == 0 { f.set(NSColor(p.color).withAlphaComponent(1), enabled: true); f.alpha.value = Field.text(Double(p.opacity) * 100)
          f.pick = { send(.color(i, Array($0.parts.prefix(3)))) }; f.commit = { send(.color(i, $0.parts)) }; f.alpha.commit = { if let v = Double($0) { send(.opacity(i, CGFloat(v) / 100)) } }
          f.preview = { let c = $0.parts; trying([.paint(list, .color(i, Array(c.prefix(3)))), .paint(list, .opacity(i, c[3]))]) }; out.append(row("Color", f))
          f.spot = PickSpot(role: "style \(i)", node: nodes.last, follow: { send(.follow(i, $0)) }); f.source = e.tag(p.colorLink, Array(p.color.prefix(3)) + [p.opacity]) { send(.follow(i, nil)) }
        } else if p.isGradient, p.stops.count > 1 {
          let bar = StopBar(p.stops, at: min(desk.stop, p.stops.count - 1)), kind = Dropdown(help: "Kind of gradient"); kind.items = Editor.kinds; kind.index = p.type; kind.pick = { send(.kind(i, $0)) }
          let show = { [weak desk] in guard let k = desk?.stop, bar.stops.indices.contains(k) else { return }; let c = bar.stops[k].0; f.set(NSColor(c).withAlphaComponent(1), enabled: true); f.alpha.value = Field.text(Double(c[3]) * 100) }; desk.stop = bar.at; show()
          bar.chosen = { [weak desk] in desk?.stop = $0; show() }; bar.preview = { trying([.paint(list, .stops(i, $0))]); show() }; bar.commit = { send(.stops(i, $0)) }
          bar.remove = { [weak desk] in guard let desk, p.stops.count > 2 else { NSSound.beep(); return }; var l = p.stops; l.remove(at: min(desk.stop, l.count - 1)); desk.stop = max(0, desk.stop - 1); send(.stops(i, l)) }
          let with = { [weak desk] (c: [CGFloat]) -> [([CGFloat], CGFloat)] in var l = p.stops; if let k = desk?.stop, l.indices.contains(k) { l[k].0 = c }; return l }
          f.commit = { send(.stops(i, with($0.parts))) }; f.preview = { let l = with($0.parts); bar.stops = l; trying([.paint(list, .stops(i, l))]) }
          f.pick = { [weak desk] in send(.stops(i, with(Array($0.parts.prefix(3)) + [p.stops[min(desk?.stop ?? 0, p.stops.count - 1)].0[3]]))) }
          f.alpha.commit = { [weak desk] in if let v = Double($0) { send(.stops(i, with(Array(p.stops[min(desk?.stop ?? 0, p.stops.count - 1)].0.prefix(3)) + [CGFloat(v) / 100]))) } }; out += [row("Type", kind), bar, row("Color", f)]
        } else { out.append(ValueRow("Image", "")) } }
      out.append(Button("Add color", icon: "plus", .secondary, help: "Add a color to this style") { [weak self] in self?.change(t, .paint(.add)) })
    case .effect:
      for (i, x) in t.effects.enumerated().reversed() { let send = { [weak self] (c: EffectChange) in self?.change(t, .effect(c)); return () }
        let kind = Dropdown(help: "Effect type"), order = EffectChange.order; if let k = order.firstIndex(of: x.type) { kind.items = order.map { EffectChange.names[$0]! }; kind.index = k; kind.pick = { send(.kind(i, order[$0])) }; kind.tries = { trying([.effect(.kind(i, order[$0]))]) }; kind.untry = { [weak e] in e?.endTrial() } } else { kind.items = ["Other effect"]; kind.isEnabled = false }
        let mix = BlendMenu.button(i, x, tries: { trying([.effect($0)]) }, untry: { [weak e] in e?.endTrial() }, send: send)
        out.append(tools(kind, (mix.map { [$0] } ?? []) + [Button("", icon: "minus", .ghost, help: "Remove") { send(.remove(i)) }])); guard order.contains(x.type) else { continue }
        func knob(_ q: EffectNumber, _ c: String, _ v: CGFloat, _ r: ClosedRange<Double>, _ h: String, _ s: String = "", _ f: @escaping (CGFloat) -> EffectChange) -> Field { let o = number(c, v, r, h, s) { send(f($0)) }; e.wire(o, q, x, at: nodes.last ?? e.canvas.page) { send(.bind(i, q, $0)) }; return o }
        guard x.type < 2 else { out += EffectKnobs.rows(i, x, number: { q, c, v, r, h, s, f in knob(q, c, v, r, h, s, f) }, send: send, preview: { trying([.effect($0)]) }); continue }
        let f = ColorField(); f.set(NSColor(x.color).withAlphaComponent(1), enabled: true); f.alpha.value = Field.text(Double(x.color[3]) * 100); f.pick = { send(.color(i, Array($0.parts.prefix(3)))) }; f.commit = { send(.color(i, $0.parts)) }; f.alpha.commit = { if let v = Double($0) { send(.alpha(i, CGFloat(v) / 100)) } }
        f.preview = { let c = $0.parts; trying([.effect(.color(i, c))]) }
        f.spot = PickSpot(role: "style effect \(i)", node: nodes.last, follow: { send(.follow(i, $0)) }); f.source = e.tag(x.colorLink, x.color) { send(.follow(i, nil)) }
        out += [row("Position", knob(.x, "X", x.offset.x, -1000...1000, "Across") { .offset(i, x: $0, y: nil) }), row("", knob(.y, "Y", x.offset.y, -1000...1000, "Down") { .offset(i, x: nil, y: $0) }), row("Blur", knob(.blur, "", x.radius, 0...1000, "Blur") { .radius(i, $0) }), row("Spread", knob(.spread, "", x.spread, -1000...1000, "Spread") { .spread(i, $0) }), row("Color", f)] + (x.type == 1 ? [Editor.behind(x.behind) { send(.behind(i, $0)) }] : []) }
      var add: Button!; add = Button("Add effect", icon: "plus", .secondary, help: "Add an effect to this style") { [weak self] in MenuList.show(EffectChange.order.map { k in MenuEntry(EffectChange.names[k]!) { self?.change(t, .effect(.add(k))) } }, from: add.bounds, in: add) }; out.append(add)
    case .grid:
      for (i, x) in t.grids.enumerated().reversed() { let send = { [weak self] (c: GridChange) in self?.change(t, .grid(c)); return () }
        let eye = Button("", icon: x.shown ? "eye" : "eye.slash", .ghost, help: x.shown ? "Hide" : "Show") { var w = x; w.shown.toggle(); send(.set(i, w)) }, less = Button("", icon: "minus", .ghost, help: "Remove") { send(.remove(i)) }; for b in [eye, less] { b.widthAnchor.constraint(equalToConstant: 24).isActive = true }
        out += Extras.gridRows(x, e, e.canvas.page, beside: [eye, less]) { send(.set(i, $0)) } + [SideLine()] }
      out.append(Button("Add layout guide", icon: "plus", .secondary, help: "Add a layout guide to this style") { [weak self] in self?.change(t, .grid(.add(LayoutGrid(.squares)))) })
    case .text:
      if let g = e.engine, let m = making?.draft.words ?? (try? g.sync({ try g.scene.textModel(t.node) })) { let p = TextPanel(e, nil, m, instead: { [weak self] in self?.change(t, .text($0)) }); out.append(p) } }
    return out
  }

  // For the test driver
  var report: String { slots.map { s in Self.names[s]! + ": " + { switch uses[s] ?? .none { case .none: return "none"; case .one(let t): return "#\(t.node)\(t.isOwn ? "" : " (other file)")"; case .lost: return "lost"; case .mixed: return "mixed" } }() }.joined(separator: ", ") }
  func used(_ s: StyleSlot) -> SharedStyle? { if case .one(let t)? = uses[s] { return t }; return nil }
}

/// Small pictures of styles.
enum StyleLook {
  static func sample(_ t: SharedStyle, _ r: NSRect) {
    switch t.kind {
    case .fill: guard let p = t.paints.last(where: \.visible) ?? t.paints.last else { return }
      if p.type == 0 { let o = NSBezierPath(ovalIn: r.insetBy(dx: 0.5, dy: 0.5)), c = NSColor(p.color).withAlphaComponent(p.opacity).seen; Checker.draw(under: c, o, r); c.setFill(); o.fill(); UI.lineHover.setStroke(); o.stroke() }
      else if p.isGradient { Editor.paintSample(p, r, radius: r.width / 2) } else { UI.symbol("photo", 12, UI.dim)?.paint(in: r) }
    case .text: UI.symbol("textformat", 12, UI.dim)?.paint(in: r)
    case .grid: UI.symbol("grid", 12, UI.dim)?.paint(in: r)
    case .effect: UI.symbol(t.effects.first.map { $0.type > 1 } == true ? "drop" : "square.on.square", 12, UI.dim)?.paint(in: r) }
  }
  static func words(_ t: SharedStyle) -> String {
    switch t.kind {
    case .fill: guard let p = t.paints.last(where: \.visible) ?? t.paints.last else { return "Empty" }; if p.type == 0 { return "#" + ColorField.hex(NSColor(p.color)) + (p.opacity < 0.995 ? " \(Field.text(Double(p.opacity) * 100))%" : "") }; return p.isGradient ? "Gradient" : "Image"
    case .text: let s = t.text, l = s.line; return "\(s.family) \(s.style) · \(Field.text(Double(s.size)))" + (l.units == 1 ? "/\(Field.text(Double(l.value)))" : l.units == 0 ? "/\(Field.text(Double(l.value) * 100))%" : "")
    case .grid: return t.grids.isEmpty ? "None" : t.grids.map { Extras.names[$0.shape.rawValue] + " " + Extras.words($0) }.joined(separator: ", ")
    case .effect: return t.effects.isEmpty ? "None" : t.effects.map { EffectChange.names[$0.type] ?? "Effect" }.joined(separator: ", ") } }
  /// Letters set in the style, or a card with the effect, for the list.
  static func picture(_ t: SharedStyle, _ p: ColorProfile = .srgb) -> CGImage? {
    func tint(_ c: [CGFloat], _ a: CGFloat) -> CGColor { CGColor(colorSpace: p.space, components: [c[0], c[1], c[2], a])! }
    let s = 76; guard let c = CGContext(data: nil, width: s, height: s, bitsPerComponent: 8, bytesPerRow: 0, space: p.space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    c.scaleBy(x: 2, y: 2); let ink = CGColor(gray: 0.12, alpha: 1)
    switch t.kind {
    case .text: let f = Fonts.has(t.text.family, t.text.style) ? CTFontCreateWithFontDescriptor(CTFontDescriptorCreateWithAttributes([kCTFontFamilyNameAttribute: t.text.family, kCTFontStyleNameAttribute: t.text.style] as CFDictionary), 18, nil) : CTFontCreateWithName("Helvetica Neue" as CFString, 18, nil)
      let l = CTLineCreateWithAttributedString(NSAttributedString(string: "Ag", attributes: [kCTFontAttributeName as NSAttributedString.Key: f, kCTForegroundColorAttributeName as NSAttributedString.Key: ink])), w = CTLineGetTypographicBounds(l, nil, nil, nil); c.textPosition = CGPoint(x: (38 - w) / 2, y: 13); CTLineDraw(l, c)
    case .effect: if let e = t.effects.first(where: { $0.type == 1 && $0.visible }) { c.setShadow(offset: CGSize(width: min(max(e.offset.x, -6), 6) * 2, height: -min(max(e.offset.y, -6), 6) * 2), blur: min(e.radius, 16), color: tint(e.color, max(e.color[3], 0.15))) }
      c.setFillColor(CGColor(gray: 1, alpha: 1)); c.addPath(CGPath(roundedRect: CGRect(x: 8, y: 9, width: 22, height: 20), cornerWidth: 4, cornerHeight: 4, transform: nil)); c.fillPath()
    case .grid: let card = CGRect(x: 5, y: 5, width: 28, height: 28), edge = CGPath(roundedRect: card, cornerWidth: 4, cornerHeight: 4, transform: nil); c.addPath(edge); c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fillPath(); c.saveGState(); c.addPath(edge); c.clip()
      for g in t.grids where g.shown { let k = g.color; c.setFillColor(tint(k, max(k[3], 0.4)))
        for i in 0..<4 { let at = CGFloat(i) * 7 + 2; switch g.shape { case .columns: c.fill(CGRect(x: card.minX + at, y: card.minY, width: 4, height: 28)); case .rows: c.fill(CGRect(x: card.minX, y: card.minY + at, width: 28, height: 4)); case .squares: c.fill(CGRect(x: card.minX + at + 1.5, y: card.minY, width: 0.5, height: 28)); c.fill(CGRect(x: card.minX, y: card.minY + at + 1.5, width: 28, height: 0.5)) } } }; c.restoreGState()
    case .fill: return nil }
    return c.makeImage() }
}

/// A list of styles with a search box, shown over the panel.
final class StylePicker: NSView, NSTextFieldDelegate {
  private let box = QuickScroll(), input = NSTextField(), desk: StyleDesk, kind: StyleKind, now: GUID?, use: (SharedStyle) -> Void; private var lines: [SharedStyle?] = [], heads: [Int: (String, String)] = [:], pictures: [Int: CGImage] = [:], asked = Set<Int>()
  override var isFlipped: Bool { true }
  /// For the test driver.
  static weak var current: StylePicker?
  static func show(_ d: StyleDesk, _ k: StyleKind, _ now: GUID?, _ from: NSView, make: (() -> Void)?, use: @escaping (SharedStyle) -> Void) {
    let v = StylePicker(d, k, now, make, use); current = v; Popup.show(v, from: from.bounds, in: from, side: .left, focus: v.input); d.read { [weak v] in v?.fill() } }
  private init(_ d: StyleDesk, _ k: StyleKind, _ g: GUID?, _ make: (() -> Void)?, _ f: @escaping (SharedStyle) -> Void) {
    desk = d; kind = k; now = g; use = f; let h: CGFloat = 400, foot: CGFloat = make == nil ? 0 : 46; super.init(frame: NSRect(x: 0, y: 0, width: 280, height: h))
    input.isBordered = false; input.drawsBackground = false; input.focusRingType = .none; input.font = UI.font(11); input.textColor = UI.ink; input.delegate = self; input.cell?.isScrollable = true; input.cell?.wraps = false
    input.placeholderAttributedString = NSAttributedString(string: "Find a style", attributes: [.font: UI.font(11), .foregroundColor: UI.dim]); input.setAccessibilityLabel("Find a style"); input.frame = NSRect(x: 30, y: 12, width: 238, height: 17); addSubview(input)
    box.frame = NSRect(x: 1, y: 41, width: 278, height: h - 42 - foot); addSubview(box)
    if let make { let b = Button("Create style", icon: "plus", .secondary, help: "Keep how this layer looks as a style") { Popup.current?.close(); make() }; b.frame = NSRect(x: 10, y: h - 38, width: 260, height: UI.height); addSubview(b) }
    let l = box.list; l.sticky = true; l.name = "Styles"; l.make = { [weak self] in self?.row($0) ?? QuickRow() }; l.act = { [weak self] i in guard let self, let s = lines[i] else { return }; Popup.current?.close(); use(s) }
    l.help = { [weak self] i in self?.lines[i].map { $0.note.isEmpty ? $0.name : $0.name + "\n" + $0.note } }; fill() }
  required init?(coder: NSCoder) { nil }
  override func draw(_ r: NSRect) { if let m = UI.symbol("magnifyingglass", 11, UI.dim) { m.paint(in: NSRect(x: 10, y: 12, width: 16, height: 17)) }; UI.line.setFill(); NSRect(x: 1, y: 40, width: bounds.width - 2, height: 1).fill() }
  private func fill() {
    let w = FileSearch.split(input.stringValue), known = desk.lists[kind] ?? [], all = SharedStyle.rows(known.filter(\.isOwn)).compactMap { r in if case .style(let s, _) = r { return s }; return nil } + known.filter { !$0.isOwn }, l = all.filter { s in w.allSatisfy { s.name.localizedCaseInsensitiveContains($0) || s.note.localizedCaseInsensitiveContains($0) || StyleLook.words(s).localizedCaseInsensitiveContains($0) } }
    let hot = box.list.hot.flatMap { lines.indices.contains($0) ? lines[$0]?.id : nil }; lines = []; heads = [:]; var last: String?
    // Under the folder names people gave them; the ones from other files come last.
    for s in l { let t = s.isOwn ? s.folder : s.folder.isEmpty ? "From other files" : "From other files · " + s.folder; if t != last { if !t.isEmpty || last != nil { heads[lines.count] = (t, ""); lines.append(nil) }; last = t }; lines.append(s) }
    box.list.empty = !desk.ready ? "Reading the file…" : all.isEmpty ? "This file has no such styles yet." : "No style with that name or description."
    box.list.below = { [weak self] i in self?.kind != .fill }; let tall: CGFloat = kind == .fill ? 28 : 46; box.list.set(lines.map { $0 == nil ? .header : .item }) { [heads] in heads[$0] != nil ? 28 : tall }
    if let i = lines.firstIndex(where: { $0 != nil && $0!.id == (w.isEmpty ? hot ?? now : hot) }) ?? (w.isEmpty ? nil : lines.firstIndex { $0 != nil }) { box.list.hot = i; box.list.show(i) }
  }
  private func row(_ i: Int) -> QuickRow {
    guard lines.indices.contains(i) else { return QuickRow() }; guard let s = lines[i] else { return QuickRow(title: heads[i]?.0 ?? "", detail: heads[i]?.1 ?? "") }
    var q = QuickRow(title: s.title, detail: StyleLook.words(s), words: FileSearch.split(input.stringValue)); q.checked = s.id == now
    if s.kind == .fill { if let p = s.paints.last(where: \.visible) ?? s.paints.last { if p.type == 0 { q.swatch = NSColor(p.color).withAlphaComponent(p.opacity).seen(in: Desk.profile) } else if p.isGradient, let c = p.stops.first { q.swatch = NSColor(c.0).seen(in: Desk.profile) } else { q.icon = "photo" } }; return q }
    // Fonts take a moment the first time, so the samples are drawn beside.
    if let im = pictures[s.node] { q.picture = im } else if asked.insert(s.node).inserted { DispatchQueue.global(qos: .userInitiated).async { [p = Desk.profile] in let im = StyleLook.picture(s, p); DispatchQueue.main.async { [weak self] in self?.pictures[s.node] = im; self?.box.list.needsDisplay = true } } }
    q.card = true; return q }
  func controlTextDidChange(_ n: Notification) { fill() }
  func control(_ c: NSControl, textView t: NSTextView, doCommandBy s: Selector) -> Bool {
    switch s { case #selector(moveUp(_:)): box.list.step(-1); case #selector(moveDown(_:)): box.list.step(1); case #selector(insertNewline(_:)): box.list.choose(); case #selector(cancelOperation(_:)): Popup.current?.close(); default: return false }; return true }
  func type(_ s: String) { input.stringValue = s; fill() }
  var count: Int { lines.filter { $0 != nil }.count }
}

/// Asks for a name in a small box over the panel.
final class NameBox: NSView, NSTextFieldDelegate {
  private let input = NSTextField(); private var done: (String) -> Void = { _ in }
  static func ask(_ title: String, _ now: String, _ verb: String, _ from: NSView, _ f: @escaping (String) -> Void) {
    guard from.window != nil else { return }; let v = NameBox(frame: NSRect(x: 0, y: 0, width: 260, height: 84)); v.done = f; let i = v.input; i.stringValue = now
    i.isBordered = false; i.drawsBackground = false; i.focusRingType = .none; i.font = UI.font(11); i.textColor = UI.ink; i.delegate = v; i.cell?.isScrollable = true; i.cell?.wraps = false; i.setAccessibilityLabel("Name")
    i.placeholderAttributedString = NSAttributedString(string: "Name, or Folder / Name", attributes: [.font: UI.font(11), .foregroundColor: UI.dim]); i.frame = NSRect(x: 12, y: 10, width: 236, height: 17); v.addSubview(i)
    let b = Button(verb, .primary, help: verb) { [weak v] in v?.finish() }; b.frame = NSRect(x: 260 - 92, y: 42, width: 80, height: UI.height); v.addSubview(b)
    Popup.show(TitledPanel(title, v), from: from.bounds, in: from, side: .left, focus: i); i.currentEditor()?.selectAll(nil) }
  override var isFlipped: Bool { true }
  override func draw(_ r: NSRect) { UI.line.setFill(); NSRect(x: 12, y: 32, width: bounds.width - 24, height: 1).fill() }
  func finish() { let t = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines); guard !t.isEmpty else { NSSound.beep(); return }; Popup.current?.close(); done(t) }
  func control(_ c: NSControl, textView t: NSTextView, doCommandBy s: Selector) -> Bool { switch s { case #selector(insertNewline(_:)): finish(); case #selector(cancelOperation(_:)): Popup.current?.close(); default: return false }; return true }
}

extension Editor {
  /// `act`, but whatever goes wrong is said inside the window.
  func styled(_ f: (Engine) throws -> (Step, [Node]?)) { act { g in do { return try f(g) } catch let r as Refusal { throw r } catch { throw Refusal("This style couldn't be changed") } } }
  /// The styles of the selected layers, as a group of its own in the panel.
  func showStyles(_ l: [Node]) {
    stylePanel = nil; guard !handover.inspecting, let p = StylePanel(self, l) else { return }; stylePanel = p }
  /// The button for shared styles in the head of a section, before the one that adds something.
  func styling(_ s: StyleSlot, _ plus: NSView?) -> NSView {
    weak var held: Button?; let b = Button("", icon: "circle.grid.2x2", .ghost, help: "Apply styles" + (s == .fill || s == .stroke ? " or variables" : "")) { [weak self] in guard let self, let v = window.stage else { return }
      // Colours have their styles and variables in the picker.
      let role = s == .fill ? "fillPaints" : "strokePaints"; if s == .fill || s == .stroke, let p = PaintWindow.places(v).first(where: { $0.spot.role.hasPrefix(role) }) { PaintWindow.open(p, library: true) } else if let held { stylePanel?.choose(s, held) } }; held = b
    if let m = StyleDesk.of(self)?.making, m.slot == s, !m.nodes.isEmpty, m.nodes.elementsEqual(picked, by: ===) { offer(m.sheet(from: b)) }
    b.isHidden = stylePanel?.has(s) != true; let v = NSStackView(views: [b] + (plus.map { [$0] } ?? [])); v.spacing = 4; return v }
}
