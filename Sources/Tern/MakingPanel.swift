import AppKit
import FigCodec

/// Making components in the window: properties and variants of a main component, what a layer follows, and what a copy is set to.
extension Editor {
  /// Copies out of view follow their component a few at a time, between other things.
  func keepUp() { DispatchQueue.main.async { [weak self] in guard let self, let g = self.engine else { return }; if g.sync({ !g.scene.waiting.isEmpty }) { g.sync { _ = g.scene.catchUp(for: 0.005) }; self.canvas.invalidate(self.fresher()) } } }
  @objc func makeComponent() { if multi.stops() { return }; let l = picked; act { g in let (s, n) = try g.scene.makeComponent(l); return (s, [n]) } }
  @objc func combineVariants() { if multi.stops() { return }; let l = picked, plain = l.contains { $0.p.type != "SYMBOL" }; act { g in let (s, n) = try plain ? g.scene.makeSet(l) : g.scene.combine(l); return (s, [n]) } }
  @objc func addVariant() { guard let n = canvas.selected else { say(Refusal("Select a component first")); return }; act { g in let (s, v) = try g.scene.addVariant(n); return (s, [v]) } }
  func canRename(_ n: Node) -> Bool { onlyLooks ? false : n.isLoose || engine.map { g in g.sync { g.scene.canRename(n) } } == true }
  /// A new name from the panel. A variant's name sets its values.
  /// "-> and <- switch to → and ← in section and frame titles": Figma's release notes, September 2023.
  func rename(_ n: Node, _ name: String) { let name = ["FRAME", "SECTION"].contains(n.p.type ?? "") && !n.isGroup ? name.replacingOccurrences(of: "->", with: "→").replacingOccurrences(of: "<-", with: "←") : name, l = multi.mates(n); act(on: l) { g in (try g.scene.renameVariant(n, name) ?? g.scene.change(l.map { ($0, [.rename(name)]) }), nil) } }

  func makingMenu(_ n: Node, _ item: (String, Selector, String, NSEvent.ModifierFlags, Bool) -> Void) {
    guard !n.insideInstance, let g = engine else { return }; let all = picked, mains = all.allSatisfy { $0.p.type == "SYMBOL" }, set = g.sync { g.scene.isVariantSet(n) }
    if !mains, !set, n.p.type != "SECTION" { item("Create component", #selector(makeComponent), "k", [.command, .option], true) }
    if mains, all.count > 1 { item("Combine as variants", #selector(combineVariants), "", .command, true) }
    if all.count == 1, mains || set { item("Add variant", #selector(addVariant), "", .command, true) }
  }

  /// Slots, and taking auto layout away, for the right-click menu.
  func partMenu(_ n: Node, _ item: (String, Selector, String, NSEvent.ModifierFlags, Bool) -> Void) {
    guard let g = engine else { return }; let l = picked
    if l.contains(where: { $0.isLoose && ($0.p.stack ?? 0) != 0 && $0.p.type != "INSTANCE" }) { item("Remove auto layout", #selector(removeLayout), "", .command, true) }
    if l.contains(where: { $0.isLoose && $0.p.type != "INSTANCE" && $0.hasChildren && !$0.isGroup }) { item("Remove all auto layout", #selector(removeAllLayout), "", .command, true) }
    if g.sync({ g.scene.canSuggest(l) }) { item("Suggest auto layout", #selector(suggestLayout), "", .command, true) }
    item("Check designs", #selector(checkDesigns), "", .command, true)
    let (wrap, slot) = g.sync { (g.scene.canWrapInSlot(l), l.count == 1 && g.scene.canBeSlot(n)) }
    if wrap { item("Wrap in new slot", #selector(wrapInSlot), "", .command, true) }; if slot { item("Convert to slot", #selector(convertToSlot), "s", [.command, .shift], true) } }
  @objc func removeLayout() { let l = picked.filter { $0.isLoose && ($0.p.stack ?? 0) != 0 && $0.p.type != "INSTANCE" }; guard !l.isEmpty else { say(Refusal("There is no auto layout here")); return }; act { g in (try g.scene.change(l.map { ($0, [.flow(.direction(0))]) }), nil) } }
  @objc func removeAllLayout() { let l = picked; act { g in (try g.scene.unarrange(l), nil) } }
  @objc func wrapInSlot() { if multi.stops() { return }; let l = picked; act { g in let (s, n) = try g.scene.wrapInSlot(l); return (s, [n]) } }
  @objc func convertToSlot() { if multi.stops() { return }; guard let n = canvas.selected, picked.count == 1 else { return }; act { g in guard g.scene.canBeSlot(n) else { throw Refusal("Select a frame inside a main component") }; return (try g.scene.makeProperty(n, .slot).0, nil) } }
  // MARK: Panel
  func makingPanel(_ n: Node) {
    guard let g = engine, !n.insideInstance else { return }
    let set = n.p.type == "FRAME" && g.sync { g.scene.isVariantSet(n) }; if set { kind.stringValue = "Component set" }
    if set || n.p.type == "SYMBOL" { inspector.add(mainGroup(n, set, g)); if let a = aboutGroup(n) { inspector.add(a) }; return }
    follows(n, g.sync { g.scene.linkFields(n) }, g); if let x = exposeGroup(n) { inspector.add(x) }
  }
  private func wide(_ v: NSView, _ w: CGFloat) -> NSView { v.widthAnchor.constraint(equalToConstant: w).isActive = true; return v }
  private func row(_ l: [NSView]) -> NSStackView { let r = NSStackView(views: l); r.spacing = 6; return r }
  private func caption(_ s: String) -> NSTextField { let t = label(s, 12); t.lineBreakMode = .byTruncatingTail; t.toolTip = s; t.setContentCompressionResistancePriority(.init(1), for: .horizontal); return t }
  private func line(_ s: String, help: String, _ done: @escaping (String) -> Void) -> Field { let f = Field(numeric: false, help: help); f.value = s; f.commit = { t in if t != s { done(t) } }; return f }

  /// What one copy is set to: its variant and its properties.
  func settings(_ n: Node, _ g: Engine, deep: Bool = true) -> [NSView] {
    let (part, axes, props) = g.sync { (g.scene.component(of: n), g.scene.variantAxes(n), g.scene.properties(n)) }
    var out = settings(axes, props, part, g, link: variantTies(n, axes, g), slot: { [weak self] in self?.slotRow(n, $0, g) }, turn: { [weak self] in self?.turn(n, $0, $1) }) { [weak self] id, v in self?.act { [weak self] g in (try self?.multi.set(n, id, v, g) ?? Step(), nil) } }
    // Copies inside that show their properties here, each under its own name.
    if deep { for k in g.sync({ g.scene.exposed(n) }) { let r = settings(k, g, deep: false); if !r.isEmpty { let t = label(k.p.name ?? "", 12, UI.part, .medium); t.lineBreakMode = .byTruncatingTail; out.append(t); out += r } } }
    return out
  }
  /// "Hover over the slot property name … Add instances": https://help.figma.com/hc/en-us/articles/38231200344599. What is in the slot stays, whatever is added.
  private func slotRow(_ n: Node, _ p: ComponentProperty, _ g: Engine) -> NSView? {
    guard let k = g.sync({ g.scene.slots(of: n).first { g.scene.slotSource($0)?.def == p.id } }) else { return nil }
    let at = Spot(), name = caption(p.name), add = Button("", icon: "plus", .ghost, size: .compact, help: "Add instances") { [weak self] in if let v = at.view { self?.offerInstances(for: k, from: v.bounds, in: v) { _ in } } }; at.view = add
    let r = row([name, NSView()] + (k.isFilled ? [label("[Modified]", 11)] : []) + [add]); r.distribution = .fill; return r }
  /// The same rows for a copy on the page and for one that is only tried. `part`: the component it shows.
  func settings(_ axes: [VariantAxis], _ props: [ComponentProperty], _ part: Int?, _ g: Engine, link: (String) -> VariantTie? = { _ in nil }, slot: (ComponentProperty) -> NSView? = { _ in nil }, turn: @escaping (String, String) -> Void, set: @escaping (GUID, Scene.Value) -> Void) -> [NSView] {
    var out: [NSView] = []
    // A switch carries its own name, so long names get the whole row.
    for a in axes { let tie = link(a.name)
      let yes = Set(a.values.map { $0.lowercased() }); let v: NSView
      if tie?.name == nil, a.values.count == 2, let on = ["true", "yes", "on"].first(where: yes.contains), yes.contains(["true": "false", "yes": "no", "on": "off"][on]!) {
        let t = Toggle(a.name, isOn: a.now.lowercased() == on, help: a.name); t.changed = { x in turn(a.name, a.values.first { ($0.lowercased() == on) == x } ?? "") }; out.append(tie.map { HoverRow(t, $0.button(a.name)) } ?? t); continue
      } else { let d = Dropdown(help: a.name); d.items = a.values; d.index = a.values.firstIndex(of: a.now) ?? 0; d.pick = { turn(a.name, a.values[$0]) }; if let k = tie { d.follows = k.name; d.says = k.name.map(FieldVariable.short); d.ahead = { [weak d] in k.entries { d } } }; v = d }
      let r = row([wide(caption(a.name), 84), v]); out.append(tie.map { HoverRow(r, $0.button(a.name)) } ?? r) }
    for p in props { if p.kind == .slot { if let r = slot(p) { out.append(r) }; continue }; switch p.value {
      case .bool(let b): let t = Toggle(p.name, isOn: b, help: p.name); t.changed = { set(p.id, .bool($0)) }; out.append(t)
      case .text(let s): out.append(row([wide(caption(p.name), 84), line(s, help: p.name) { set(p.id, .text($0)) }]))
      case .component(let i): out.append(row([wide(caption(p.name), 84), chooser(i, p.name, g, for: part.map { ($0, p.id) }) { set(p.id, .component($0)) }]))
      case nil: if p.kind == .component { out.append(row([wide(caption(p.name), 84), chooser(nil, p.name, g, for: part.map { ($0, p.id) }) { set(p.id, .component($0)) }])) } } }
    return out
  }
  private func turn(_ n: Node, _ axis: String, _ value: String) { let l = multi.mates(n); act { g in guard let i = g.scene.variant(n, axis, value) else { throw Refusal("No variant has \(axis) set to \(value)") }; return (try g.scene.swap(l.filter { $0.p.type == "INSTANCE" }, to: i), nil) } }
  /// A button with a component's name, which opens a list of all components.
  private func chooser(_ now: Int?, _ help: String, _ g: Engine, for part: (part: Int, def: GUID)? = nil, _ pick: @escaping (Int) -> Void) -> NSView {
    let name = now.map { i in g.sync { g.scene.componentName(i) } } ?? "None"; var b: Button!
    b = Button(name, icon: "square.on.square.dashed", .secondary, help: help) { [weak self] in guard let self else { return }
      self.browser.parts(for: part) { [weak b] l, first in guard let b, b.window != nil else { return }; let home = now.map { i in g.sync { g.scene.parent(i) } }
        func one(_ c: Library.Component) -> MenuEntry { MenuEntry(c.name, checked: c.node == now || c.node == home) { let i = c.variants > 0 ? g.sync { g.scene.counterpart(now, in: c.node) } : c.node; if c.node != now, i != now { pick(i) } } }
        // The ones the component's maker chose come first.
        let few = first.compactMap { i -> MenuEntry? in if let c = l.first(where: { $0.node == i }) { return one(c) }; let name = g.sync { g.scene.title(i) }; return MenuEntry(name, checked: i == now) { if i != now { pick(i) } } }
        MenuList.show(few.isEmpty ? l.map(one) : [.header("Preferred")] + few + [.header("All components")] + l.map(one), from: b.bounds, in: b, search: true) } }
    b.setContentCompressionResistancePriority(.init(1), for: .horizontal); b.setContentHuggingPriority(.init(1), for: .horizontal); return b
  }

  /// The properties of a main component, or of a set.
  private func mainGroup(_ n: Node, _ set: Bool, _ g: Engine) -> Group {
    let (axes, props) = g.sync { (g.scene.variantGrid(n), g.scene.mainProperties(n)) }; var out: [NSView] = []
    func step(_ f: @escaping (Scene) throws -> Step) -> () -> Void { { [weak self] in self?.act { g in (try f(g.scene), nil) } } }
    for a in axes {
      if set {
        out.append(row([line(a.name, help: "Name of this variant property") { [weak self] t in self?.act { g in (try g.scene.renameAxis(n, a.name, to: t), nil) } }, rowMenu(a.name, first: a.name == axes.first?.name, last: a.name == axes.last?.name, up: step { try $0.moveAxis(n, a.name, by: -1) }, down: step { try $0.moveAxis(n, a.name, by: 1) }, gone: step { try $0.removeAxis(n, a.name) })]))
        for v in a.values.prefix(12) { let gap = wide(NSView(), 10); out.append(row([gap, line(v, help: "Value of \(a.name)") { [weak self] t in self?.act { g in (try g.scene.renameValue(n, a.name, v, to: t), nil) } }, rowMenu(v, first: v == a.values.first, last: v == a.values.last, up: step { try $0.moveValue(n, a.name, v, by: -1) }, down: step { try $0.moveValue(n, a.name, v, by: 1) }, gone: nil)])) }
        if a.values.count > 12 { out.append(label("And \(a.values.count - 12) more values", 12)) }
      } else {
        let f = line(a.now, help: a.name) { [weak self] t in self?.act { g in (try g.scene.setValue(n, a.name, t), nil) } }
        f.options = { a.values.map { v in MenuEntry(v, checked: v == a.now) { [weak self] in if v != a.now { self?.act { g in (try g.scene.setValue(n, a.name, v), nil) } } } } }; out.append(row([wide(caption(a.name), 84), f])) } }
    for p in props {
      let name = line(p.name, help: "Name of this property") { [weak self] t in self?.act { g in (try g.scene.renameProperty(n, p.id, to: t), nil) } }, v: NSView
      let store: (Scene.Value) -> Void = { [weak self] x in self?.act { g in (try g.scene.setStandard(n, p.id, x), nil) } }
      switch p.value {
      case .bool(let b): let t = Toggle("", isOn: b, help: "What instances show unless they say otherwise"); t.changed = { store(.bool($0)) }; v = t
      case .text(let s): v = line(s, help: "What instances say unless they say otherwise") { store(.text($0)) }
      case .component(let i): v = chooser(i, "What instances show unless they say otherwise", g) { store(.component($0)) }
      case nil: v = label(p.kind == .slot ? "Slot" : "Missing", 12) }
      let r = row([v is Toggle || v is NSTextField ? name : wide(name, 92), v] + (p.kind == .slot || p.kind == .component ? [slotOpener(n, p)] : []) + [rowMenu(p.name, first: p.id == props.first?.id, last: p.id == props.last?.id, up: step { try $0.moveProperty(n, p.id, by: -1) }, down: step { try $0.moveProperty(n, p.id, by: 1) }, gone: step { try $0.deleteProperty(n, p.id) })]); if p.links == 0 { name.toolTip = "\(p.name). No layer follows it yet" }; out.append(r) }
    if out.isEmpty { let t = label("Properties let each instance show other words, hide a part or swap one.", 12); t.lineBreakMode = .byWordWrapping; t.maximumNumberOfLines = 0; t.preferredMaxLayoutWidth = 200; t.setContentCompressionResistancePriority(.init(1), for: .horizontal); out.append(t) }
    out.append(Button("Add variant", icon: "plus", .secondary, help: "Another version of this component") { [weak self] in self?.addVariant() })
    var plus: Button!; plus = Button("", icon: "plus", .ghost, help: "Add a property") { [weak self] in guard let self else { return }
      func add(_ name: String, _ v: Scene.Value) { self.act { g in (try g.scene.addProperty(n, name, v).0, nil) } }
      var l = [MenuEntry("Boolean", icon: "switch.2") { add("Show", .bool(true)) }, MenuEntry("Text", icon: "character") { add("Text", .text("Text")) }, MenuEntry("Instance swap", icon: "square.on.square.dashed") { [weak self] in guard let self else { return }; self.browser.parts { l in guard let v = self.root else { return }
        MenuList.show(l.map { c in MenuEntry(c.name) { add("Component", .component(c.variants > 0 ? c.picture : c.node)) } }, from: v.convert(plus.bounds, from: plus), in: v, search: true) } }]
      if g.sync({ g.scene.canHaveSlots }) { l.append(MenuEntry("Slot", icon: "square.dashed") { [weak self] in self?.act { g in (try g.scene.addProperty(n, "Slot", nil, slot: true).0, nil) } }) }
      do { l += [.separator, MenuEntry("Variant", icon: "square.grid.2x2") { [weak self] in self?.act { g in (try g.scene.addAxis(n), nil) } }] }
      MenuList.show(l, from: plus.bounds, in: plus) }
    return Group("Properties", out, accessory: plus)
  }
  /// A button at each setting that a property of the component around the layer can decide.
  private func follows(_ n: Node, _ l: [(field: LinkField, now: GUID?)], _ g: Engine) {
    guard !l.isEmpty else { return }; let props = g.sync { g.scene.mainProperties(n) }
    for x in l { let fit = props.filter { $0.kind == x.field.kind }, set = { [weak self] (p: GUID?) in self?.act { g in (try g.scene.connect(n, x.field, p), nil) }; return () }
      inspector.property(x.field, fit.first { $0.id == x.now }?.name) { [weak self] in
        (fit.isEmpty ? [] : [.header("Apply property")] + fit.map { p in MenuEntry(p.name, checked: p.id == x.now) { set(p.id) } } + [.separator]) + (x.now == nil ? [] : [MenuEntry("Detach property") { set(nil) }])
          + [MenuEntry("Create property") { self?.act { g in (try g.scene.makeProperty(n, x.field).0, nil) } }] } } }

  // MARK: Copies from the list
  /// Puts a copy of a component in the middle of the view, or where it was dropped.
  func place(_ c: Int, at p: CGPoint? = nil) { place(PartTrial(c), at: p) }
  func place(_ c: PartTrial, at p: CGPoint? = nil) {
    guard let page = canvas.page, engine != nil else { return }; var into = page, at = p ?? CGPoint(x: canvas.visiblePage.midX, y: canvas.visiblePage.midY)
    if let p { guard let n = canvas.taker(p) else { return }; into = n } else { at.x.round(); at.y.round() }
    let q = at; land(in: into, at: q) { g in let (s, n) = try g.scene.place(c, in: into, at: q); return (s, [n]) }
    window.makeFirstResponder(canvas)
  }
}

extension LibraryView {
  /// Follows a press on a component: a click tells more about it, a drag onto the page puts a copy there.
  func press(_ e: NSEvent, _ c: Library.Component, _ i: Int, _ list: QuickList, _ go: () -> Void) {
    guard let w = window, let host = w.stage, let drop else { return }; let from = e.locationInWindow; var held: NSImageView?; Tooltip.hide()
    while let q = w.nextEvent(matching: [.leftMouseDragged, .leftMouseUp, .keyDown]) {
      if q.type == .keyDown { if q.keyCode == 53 { held?.removeFromSuperview(); return }; continue }
      let p = q.locationInWindow
      if held == nil, q.type == .leftMouseDragged, hypot(p.x - from.x, p.y - from.y) > 4 { let v = NSImageView(frame: NSRect(x: 0, y: 0, width: 72, height: 72)); v.imageScaling = .scaleProportionallyUpOrDown; v.alphaValue = 0.85
        v.image = data?.thumbs?.picture(c.picture).map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) } ?? UI.symbol("square.on.square.dashed", 24, UI.accent); host.addSubview(v); held = v }
      if let v = held { let o = host.convert(p, from: nil); v.setFrameOrigin(NSPoint(x: o.x - 36, y: o.y - 36)) }
      if q.type == .leftMouseUp { if held != nil { held?.removeFromSuperview(); drop(c.node, p) } else if list.bounds.contains(list.convert(p, from: nil)) { go() }; return } }
  }
}
extension Browser {
  /// All components of the open file, for a list to choose from.
  func parts(_ then: @escaping ([Library.Component]) -> Void) {
    guard let s = session, let g = editor.engine else { return }; if let d = s.library, d.named, d.revision == editor.revision { then(d.components); return }
    let (f, prep) = fileSearch(s, g); s.queue.async { prep(); let l = g.scene.components(f); DispatchQueue.main.async { [weak self] in if self?.session === s { then(l) } } } }
  func wireParts() {
    library.drop = { [weak self] c, p in guard let e = self?.editor else { return }; let v = e.canvas, q = v.convert(p, from: nil); guard v.bounds.contains(q), v.window?.contentView?.hitTest(p).map({ $0 === v || $0.isDescendant(of: v) }) != false else { return }; self?.library.used(c)
      if NSEvent.modifierFlags.contains(.option) { e.swapUnder(CGPoint(x: v.origin.x + q.x / v.zoom, y: v.origin.y + q.y / v.zoom), c); return }; e.place(c, at: CGPoint(x: v.origin.x + q.x / v.zoom, y: v.origin.y + q.y / v.zoom)) }
    library.open = { [weak self] c, v, r in self?.editor.tell(part: c, from: v, spot: r) }
    library.insert = { [weak self] in self?.library.used($0); self?.editor.place($0) }
  }
}
