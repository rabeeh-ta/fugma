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
    if set || n.p.type == "SYMBOL" { if let c = configuration(n) { inspector.add(c) }; inspector.add(mainGroup(n, set, g)); if let a = aboutGroup(n) { inspector.add(a) }; return }
    follows(n, g.sync { g.scene.linkFields(n) }, g)
  }
  private func wide(_ v: NSView, _ w: CGFloat) -> NSView { v.widthAnchor.constraint(equalToConstant: w).isActive = true; return v }
  private func row(_ l: [NSView]) -> NSStackView { let r = NSStackView(views: l); r.spacing = 6; return r }
  private func caption(_ s: String) -> NSTextField { let t = label(s, 12); t.lineBreakMode = .byTruncatingTail; t.toolTip = s; t.setContentCompressionResistancePriority(.init(1), for: .horizontal); return t }
  private func line(_ s: String, help: String, _ done: @escaping (String) -> Void) -> Field { let f = Field(numeric: false, help: help); f.value = s; f.commit = { t in if t != s { done(t) } }; return f }

  /// What one copy is set to: its variant and its properties.
  func settings(_ n: Node, _ g: Engine, deep: Bool = true) -> [NSView] {
    let (part, axes, props) = g.sync { (g.scene.component(of: n), g.scene.variantAxes(n), g.scene.properties(n)) }
    var out = settings(axes, props, part, g, link: variantTies(n, axes, g), over: { [weak self] id, on in self?.glow(n, id, on) }, slot: { [weak self] in self?.slotRow(n, $0, g) }, turn: { [weak self] in self?.turn(n, $0, $1) }) { [weak self] id, v in self?.act { [weak self] g in (try self?.multi.set(n, id, v, g) ?? Step(), nil) } }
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
  func settings(_ axes: [VariantAxis], _ props: [ComponentProperty], _ part: Int?, _ g: Engine, link: (String) -> VariantTie? = { _ in nil }, over: ((GUID?, Bool) -> Void)? = nil, slot: (ComponentProperty) -> NSView? = { _ in nil }, turn: @escaping (String, String) -> Void, set: @escaping (GUID, Scene.Value) -> Void) -> [NSView] {
    var out: [NSView] = []
    // The layers a row is about light up while the pointer is on it.
    func put(_ v: NSView, _ id: GUID?) { out.append(over.map { f in PointedRow(v) { f(id, $0) } } ?? v) }
    // A switch carries its own name, so long names get the whole row.
    for a in axes { let tie = link(a.name)
      let yes = Set(a.values.map { $0.lowercased() }); let v: NSView
      if tie?.name == nil, a.values.count == 2, let on = ["true", "yes", "on"].first(where: yes.contains), yes.contains(["true": "false", "yes": "no", "on": "off"][on]!) {
        let t = Toggle(a.name, isOn: a.now.lowercased() == on, help: a.name); t.changed = { x in turn(a.name, a.values.first { ($0.lowercased() == on) == x } ?? "") }; put(tie.map { HoverRow(t, $0.button(a.name)) } ?? t, nil); continue
      } else { let d = Dropdown(help: a.name); d.items = a.values; d.index = a.values.firstIndex(of: a.now) ?? 0; d.pick = { turn(a.name, a.values[$0]) }; if let k = tie { d.follows = k.name; d.says = k.name.map(FieldVariable.short); d.ahead = { [weak d] in k.entries { d } } }; v = d }
      let r = row([wide(caption(a.name), 84), v]); put(tie.map { HoverRow(r, $0.button(a.name)) } ?? r, nil) }
    for p in props { if p.kind == .slot { if let r = slot(p) { put(r, p.id) }; continue }; switch p.value {
      case .bool(let b): let t = Toggle(p.name, isOn: b, help: p.name); t.changed = { set(p.id, .bool($0)) }; put(t, p.id)
      case .text(let s): put(row([wide(caption(p.name), 84), line(s, help: p.name) { set(p.id, .text($0)) }]), p.id)
      case .component(let i): put(row([wide(caption(p.name), 84), chooser(i, p.name, g, for: part.map { ($0, p.id) }) { set(p.id, .component($0)) }]), p.id)
      case nil: if p.kind == .component { put(row([wide(caption(p.name), 84), chooser(nil, p.name, g, for: part.map { ($0, p.id) }) { set(p.id, .component($0)) }]), p.id) } } }
    return out
  }
  private func turn(_ n: Node, _ axis: String, _ value: String) { let l = multi.mates(n); act { g in guard let i = g.scene.variant(n, axis, value) else { throw Refusal("No variant has \(axis) set to \(value)") }; return (try g.scene.swap(l.filter { $0.p.type == "INSTANCE" }, to: i), nil) } }
  /// A button with a component's name, which opens the Instance menu. The ones the component's maker chose come first there.
  private func chooser(_ now: Int?, _ help: String, _ g: Engine, for part: (part: Int, def: GUID)? = nil, _ pick: @escaping (Int) -> Void) -> NSView {
    let name = now.map { i in g.sync { g.scene.componentName(i) } } ?? "None", key = "swap \(help)", b = Button(name, icon: "square.on.square.dashed", .secondary, help: help) { [weak self] in guard let self, let a = asides[key] else { return }; SideWindow.toggle(a, self) }
    b.chosen = SideWindow.current?.aside.key == key; offer(instanceMenu(key, now: now, near: part == nil ? now : nil, at: part, from: b, pick: pick))
    b.setContentCompressionResistancePriority(.init(1), for: .horizontal); b.setContentHuggingPriority(.init(1), for: .horizontal); return b
  }

  /// The properties of a main component, or of a set.
  private func mainGroup(_ n: Node, _ set: Bool, _ g: Engine) -> Group {
    let (axes, props) = g.sync { (g.scene.variantGrid(n), g.scene.mainProperties(n)) }; var out: [NSView] = []
    func step(_ f: @escaping (Scene) throws -> Step) -> () -> Void { { [weak self] in self?.act { g in (try f(g.scene), nil) } } }
    // Variant properties always stand above the others, and each kind changes places among its own.
    var ways: [PropertyRow] = [], rest: [PropertyRow] = []
    func open(_ r: PropertyRow, _ key: String, _ rows: @escaping () -> [NSView]) { r.opened(SideWindow.current?.aside.key == key) { b in var a = Aside(key, "Edit property", from: b, rows: rows); a.wide = 296; offer(a) } }
    func toggle(_ key: String) -> () -> Void { { [weak self] in guard let self, let a = asides[key] else { return }; SideWindow.toggle(a, self) } }
    for a in axes {
      if set {
        let key = "axis \(a.name)", r = PropertyRow(a.name, a.values.joined(separator: ", "), icon: "square.grid.2x2", edit: toggle(key), rename: { [weak self] t in self?.act { g in (try g.scene.renameAxis(n, a.name, to: t), nil) } },
          move: axes.count > 1 ? { [weak self] to in self?.act { g in (try g.scene.moveAxis(n, a.name, to: to), nil) } } : nil, erase: step { try $0.removeAxis(n, a.name) })
        open(r, key) { [weak self] in self?.axisSheet(n, a.name) ?? [] }; ways.append(r); out.append(r)
      } else {
        let f = line(a.now, help: a.name) { [weak self] t in self?.act { g in (try g.scene.setValue(n, a.name, t), nil) } }
        f.options = { a.values.map { v in MenuEntry(v, checked: v == a.now) { [weak self] in if v != a.now { self?.act { g in (try g.scene.setValue(n, a.name, v), nil) } } } } }; out.append(row([wide(n.parent.map { k in g.sync { g.scene.isVariantSet(k) } } == true ? AxisName(a.name) { [weak self] t in self?.act { g in (try g.scene.renameAxis(n, a.name, to: t), nil) } } : caption(a.name), 84), f])) } }
    for p in props {
      let now: String; switch p.value { case .bool(let b): now = b ? "True" : "False"; case .text(let s): now = s; case .component(let i): now = g.sync { g.scene.componentName(i) }; case nil: now = p.kind == .slot ? "" : "Missing" }
      let key = "slot \(Scene.name(p.id))", r = PropertyRow(p.name, now, icon: [.text: "character", .bool: "switch.2", .component: "square.on.square.dashed", .slot: "square.dashed"][p.kind] ?? "diamond", edit: toggle(key), rename: { [weak self] t in self?.act { g in (try g.scene.renameProperty(n, p.id, to: t), nil) } },
        move: props.count > 1 ? { [weak self] to in self?.act { g in (try g.scene.moveProperty(n, p.id, to: to), nil) } } : nil, erase: step { try $0.deleteProperty(n, p.id) })
      if p.links == 0 { r.toolTip = "\(p.name). No layer follows it yet" }; open(r, key) { [weak self] in self?.propertySheet(n, p) ?? [] }; rest.append(r); out.append(r) }
    for r in ways { r.peers = { ways } }; for r in rest { r.peers = { rest } }
    let nested = exposedRows(n); if out.isEmpty, nested.isEmpty { let t = label("Properties let each instance show other words, hide a part or swap one.", 12); t.lineBreakMode = .byWordWrapping; t.maximumNumberOfLines = 0; t.preferredMaxLayoutWidth = 200; t.setContentCompressionResistancePriority(.init(1), for: .horizontal); out.append(t) }
    out += nested
    let at = Spot(), plus = Button("", icon: "plus", .ghost, help: "Create component property") { [weak self] in guard let self, let v = at.view else { return }
      func make(_ k: NewProperty) -> () -> Void { { [weak self] in DispatchQueue.main.async { self?.newProperty(k, for: n, beside: v) } } }
      var l = [MenuEntry("Variant", icon: "square.grid.2x2", run: make(.variant)), MenuEntry("Text", icon: "character", run: make(.plain(.text("Text")))), MenuEntry("Boolean", icon: "switch.2", run: make(.plain(.bool(true)))), MenuEntry("Instance swap", icon: "square.on.square.dashed") { [weak self] in
        // It starts with a component of this file; without one there is nothing to swap to.
        self?.browser.parts { [weak self] l in guard let c = l.first(where: { $0.node != n.index }) else { self?.say(Refusal("There are no other components in this file yet")); return }; self?.newProperty(.plain(.component(c.variants > 0 ? c.picture : c.node)), for: n, beside: v) } }]
      if g.sync({ g.scene.canHaveSlots }) { l.append(MenuEntry("Slot", icon: "square.dashed", run: make(.slot))) }
      if g.sync({ !g.scene.nestedParts(n).isEmpty }) { l += [.header("Expose properties from"), MenuEntry("Nested instances", icon: "square.on.square") { [weak self] in DispatchQueue.main.async { guard let self, let a = self.asides["expose"] else { return }; SideWindow.toggle(a, self) } }] }
      MenuList.show(l, from: v.bounds, in: v) }; at.view = plus; offer(exposeAside(n, from: plus))
    return Group(!set && !axes.isEmpty ? "Current variant" : "Properties", out, accessory: plus)     // the name of the section with one variant selected: 39989625366423
  }
  /// A button at each setting that a property of the component around the layer can decide.
  private func follows(_ n: Node, _ l: [(field: LinkField, now: GUID?)], _ g: Engine) {
    guard !l.isEmpty else { return }; let props = g.sync { g.scene.mainProperties(n) }
    for x in l { let fit = props.filter { $0.kind == x.field.kind }, set = { [weak self] (p: GUID?) in self?.act { g in (try g.scene.connect(n, x.field, p), nil) }; return () }
      inspector.property(x.field, fit.first { $0.id == x.now }?.name, detach: { set(nil) }) { [weak self] v in
        (fit.isEmpty ? [] : [.header("Apply property")] + fit.map { p in MenuEntry(p.name, checked: p.id == x.now) { set(p.id) } } + [.separator]) + (x.now == nil ? [] : [MenuEntry("Detach property") { set(nil) }])
          + [MenuEntry("Create property…") { DispatchQueue.main.async { self?.newProperty(.from(x.field), for: n, beside: v) } }] } } }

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
      let keys = Driver.held ?? NSEvent.modifierFlags; if keys.contains(.option) { e.swapUnder(CGPoint(x: v.origin.x + q.x / v.zoom, y: v.origin.y + q.y / v.zoom), c, deep: keys.contains(.command)); return }; e.place(c, at: CGPoint(x: v.origin.x + q.x / v.zoom, y: v.origin.y + q.y / v.zoom)) }
    library.open = { [weak self] c, v, r in self?.editor.tell(part: c, from: v, spot: r) }
    library.insert = { [weak self] in self?.library.used($0); self?.editor.place($0) }
  }
}
