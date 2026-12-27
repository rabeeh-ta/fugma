import AppKit
import FigCodec

/// The windows for making a property and for changing one: its name, and what instances show unless they say otherwise.
/// "From the Create component property modal, use the fields and dropdown menus to configure the property. Click Create property." https://help.figma.com/hc/en-us/articles/5579474826519
extension Editor {
  enum NewProperty { case plain(Scene.Value?), slot, variant, from(LinkField)
    var suggestion: String { switch self { case .plain(.bool?): return "Show"; case .plain(.text?): return "Text"; case .plain: return "Instance"; case .slot: return "Slot"; case .variant: return "Property 1"; case .from: return "" } } }
  private final class Draft { var name = "", value: Scene.Value?, word = "Default", preferred: [Scene.Preferred] = [] }

  /// `n` is a main component or a set, or a layer in one that will follow the new property.
  func newProperty(_ kind: NewProperty, for n: Node, beside v: NSView) {
    guard let g = engine else { return }; let d = Draft(); var start = kind.suggestion
    switch kind { case .plain(let x): d.value = x; case .slot: break; case .variant: start = g.sync { var k = 1; let used = Set(g.scene.mainProperties(n).map(\.name) + g.scene.variantGrid(n).map(\.name)); while used.contains("Property \(k)") { k += 1 }; return "Property \(k)" }
    case .from(let f): let title = n.p.name ?? ""; start = f == .visible ? "Show \(title)" : title.count > 40 || title.isEmpty ? "Text" : title
      switch f { case .visible: d.value = .bool(n.p.visible != false); case .text: d.value = .text(n.p.text ?? ""); case .component: d.value = g.sync { g.scene.component(of: n) }.map(Scene.Value.component); case .slot: break } }
    d.name = g.sync { g.scene.freePropertyName(n, start) }; weak var first: Field?
    let a = Aside("new property", "Create component property", from: v) { [weak self] in
      guard let self else { return [] }; let name = Field(numeric: false, help: "Name of the property"); name.value = d.name; name.typed = { d.name = $0 }; name.commit = { d.name = $0 }; name.entered = { [weak self] in self?.make(kind, n, d) }; first = name; var out: [NSView] = [Setting("Name", name, wide: 144)]
      if case .variant = kind { let w = Field(numeric: false, help: "Value of the variants there are"); w.value = d.word; w.typed = { d.word = $0 }; w.commit = { d.word = $0 }; out.append(Setting("Value", w, wide: 144)) }
      else if let x = d.value { out.append(Setting("Value", valueControl(x, help: "What instances show unless they say otherwise") { d.value = $0 }, wide: 144)) }
      let offers: Bool; switch kind { case .slot: offers = true; case .from(let f): offers = f == .component || f == .slot; case .plain(.component?): offers = true; default: offers = false }
      if offers { out += [SideLine(), PreferredList(self, start: d.preferred) { d.preferred = $0 }] }
      out.append(Button("Create property", .primary, help: "Create this property") { [weak self] in self?.window.makeFirstResponder(nil); self?.make(kind, n, d) }); return out }
    SideWindow.open(a, self); DispatchQueue.main.async { SideWindow.current?.makeKey(); first?.type() } }
  private func make(_ kind: NewProperty, _ n: Node, _ d: Draft) {
    let was = Editor.refusals
    act { g in let s = g.scene
      func liked(_ f: () throws -> GUID?) throws -> Step { try s.recorded { if let id = try f(), !d.preferred.isEmpty { _ = try s.setPreferred(n, id, d.preferred) } } }
      switch kind { case .plain: return (try liked { try s.addProperty(n, d.name, d.value).1 }, nil); case .slot: return (try liked { try s.addProperty(n, d.name, nil, slot: true).1 }, nil); case .variant: let one = n.p.type == "SYMBOL", st = try s.addAxis(n, d.name, value: d.word); return (st, one ? n.parent.map { [$0] } : nil)     // a component that became a set: that is what has the property
      case .from(let f): return (try liked { let had = Set(s.mainProperties(n).map(\.id)); _ = try s.makeProperty(n, f, name: d.name, value: d.value); return s.mainProperties(n).first { !had.contains($0.id) }?.id }, nil) } }
    if Editor.refusals == was, SideWindow.current?.aside.key == "new property" { SideWindow.current?.close() } }

  /// The control for a value of one kind.
  func valueControl(_ v: Scene.Value, help: String, _ set: @escaping (Scene.Value) -> Void) -> NSView {
    switch v {
    case .bool(let b): let d = Dropdown(help: help); d.items = ["True", "False"]; d.index = b ? 0 : 1; d.pick = { set(.bool($0 == 0)) }; return d
    case .text(let s): let f = Field(numeric: false, help: help); f.value = s; f.typed = { set(.text($0)) }; return f
    case .component(let i): let name = engine.map { g in g.sync { g.scene.componentName(i) } } ?? "None"; var b: Button!; b = Button(name, icon: "square.on.square.dashed", .secondary, help: help) { [weak self] in
        self?.browser.parts { [weak b] l in guard let b, b.window != nil, let g = self?.engine else { return }
          MenuList.show(l.map { c in MenuEntry(c.name, checked: c.node == i) { let k = c.variants > 0 ? g.sync { g.scene.standard(c.node) } : c.node; b.title = c.name; set(.component(k)) } }, from: b.bounds, in: b, search: true) } }; return b } }

  /// The settings of a property of a component, or of a set.
  func propertySheet(_ n: Node, _ p: MainProperty) -> [NSView] {
    var out = slotSheet(n, p); guard let v = p.value else { return out }; var last = v
    let store: (Scene.Value) -> Void = { [weak self] x in guard x != last else { return }; last = x; self?.act { g in (try g.scene.setStandard(n, p.id, x), nil) } }, c = valueControl(v, help: "What instances show unless they say otherwise", store)
    // Words are taken over when they are done, not letter by letter.
    if let f = c as? Field { f.typed = nil; f.commit = { store(.text($0)) } }
    if p.kind != .component { out = Array(out.prefix(1)) }; out.insert(Setting("Value", c, wide: 144), at: min(1, out.count)); return out }
  /// The settings of a variant property: its name, and its values in their order.
  func axisSheet(_ n: Node, _ name: String) -> [NSView] {
    guard let g = engine, let a = g.sync({ g.scene.variantGrid(n) }).first(where: { $0.name == name }) else { return [] }
    let f = Field(numeric: false, help: "Name of this variant property"); f.value = name; f.commit = { [weak self] t in if t != name { self?.act { g in (try g.scene.renameAxis(n, name, to: t), nil) } } }; var rows: [PropertyRow] = []
    rows = a.values.map { v in PropertyRow(v, "", icon: "circle", what: "value", rename: { [weak self] t in self?.act { g in (try g.scene.renameValue(n, name, v, to: t), nil) } }, move: a.values.count > 1 ? { [weak self] to in self?.act { g in (try g.scene.moveValue(n, name, v, to: to), nil) } } : nil) }
    for r in rows { r.peers = { rows }; r.isField = true }; return [Setting("Name", f, wide: 144), SideLine(), Setting.head("Values")] + rows }
}
