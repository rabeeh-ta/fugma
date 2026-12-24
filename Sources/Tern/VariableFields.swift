import AppKit
import FigCodec

/// The variable behind a number in the panel: its name, and how to choose another or let go.
struct FieldVariable { var name: String?, choose: (NSView) -> Void, drop: () -> Void
  func entries(_ from: @escaping () -> NSView?) -> [MenuEntry] {
    [MenuEntry(name == nil ? "Use a Variable…" : "Use Another Variable…", icon: "hexagon") { if let v = from() { DispatchQueue.main.async { choose(v) } } }] + (name.map { n in [MenuEntry("Let Go of “\(Self.short(n))”", icon: "xmark", run: drop)] } ?? []) }
  /// The last part of a name like "space/large".
  static func short(_ s: String) -> String { s.split(separator: "/").last.map { $0.trimmingCharacters(in: .whitespaces) } ?? s }
}

/// The list of variables that can go in one place, read away from the main thread when it is opened.
enum VariablePicker {
  static func show(_ e: Editor, colors: Bool, at n: Node, now: GUID?, from v: NSView, color: [CGFloat]? = nil, _ pick: @escaping (GUID) -> Void) {
    guard let g = e.engine, v.window != nil else { return }
    let t = Thread {
      let l = g.shared { pause -> [(set: String, id: GUID, name: String, value: Modes.Value?)] in
        let m = g.scene.modes; var out: [(set: String, id: GUID, name: String, value: Modes.Value?)] = [], k = 0
        for s in m.groups(items: true, { _ = pause() }) { for i in s.items where i.kind == (colors ? .color : .number) { k += 1; if k % 64 == 0 { _ = pause() }; out.append((s.name, i.id, i.name, m.worth(i.id, at: n))) } }
        return out }
      DispatchQueue.main.async { [weak v, weak e] in
        guard let v, let e, v.window != nil, e.engine === g else { return }
        guard !l.isEmpty || color != nil else { e.say(Refusal(colors ? "This file has no colour variables" : "This file has no number variables")); return }
        var list: [MenuEntry] = color.map { c in [MenuEntry("New Variable from This Colour", icon: "plus") { [weak e] in e?.newVariable(c, pick) }] + (l.isEmpty ? [] : [.separator]) } ?? [], set: String?
        for i in l { if i.set != set { set = i.set; list.append(.header(i.set)) }
          var m = MenuEntry(i.name, checked: i.id == now) { pick(i.id) }
          switch i.value { case .number(let d)?: m.shortcut = Field.text(d); case .color(let c)?: m.swatch = NSColor(c); m.shortcut = "#" + ColorField.hex(NSColor(c)); default: break }
          list.append(m) }
        MenuList.show(list, from: v.bounds, in: v, search: l.count > 8) } }
    t.stackSize = 4 << 20; t.qualityOfService = .userInitiated; t.start() }
}

extension Editor {
  /// Which numbers of the format the fields at the top of the panel stand for.
  private static let top = ["Width": Bound.width, "Height": Bound.height, "Opacity": Bound.opacity, "Radius": Bound.radius]
  /// Shows which numbers in the panel follow a variable. Called once the panel is there.
  func wireVariables(_ l: [Node]) {
    wireSizes(l)
    for (k, c) in Self.top { fields[k]?.codes = c }; var all = Array(fields.values)
    func look(_ v: NSView) { if let f = v as? Field { all.append(f) } else { v.subviews.forEach(look) } }; look(extra)
    guard let g = engine, let n = l.first, texting == nil, g.sync({ g.scene.modes.any }) else { for f in all { f.variable = nil }; return }
    let links: [Int: GUID] = l.count > 40 ? [:] : g.sync { var o = g.scene.bindings(n); for k in l.dropFirst() where !o.isEmpty { let q = g.scene.bindings(k); o = o.filter { q[$0.key] == $0.value } }; return o }
    for f in all { guard !f.codes.isEmpty, f.isEnabled else { f.variable = nil; continue }; let codes = f.codes, now = links[codes[0]]
      f.variable = FieldVariable(name: now.map { id in g.sync { g.scene.modes.name(id) } ?? "Variable" }, choose: { [weak self] v in guard let self else { return }; VariablePicker.show(self, colors: false, at: n, now: now, from: v) { id in self.act { g in (try g.scene.bind(self.picked, codes, to: id), nil) } } },
        drop: { [weak self] in self?.act { g in (try g.scene.bind(self?.picked ?? [], codes, to: nil), nil) } }) } }

  /// Under a colour: the variable it follows, with a way out. `set` gets nil to let go.
  func colourLink(_ n: Node, _ now: GUID?, color: [CGFloat]? = nil, _ set: @escaping (GUID?) -> Void) -> NSView? {
    guard let g = engine, now != nil || g.sync({ g.scene.modes.any }) else { return nil }
    let name = now.map { id in g.sync { g.scene.modes.name(id) } ?? "Variable" }; var b: Button!
    b = Button(name.map(FieldVariable.short) ?? "Use a Variable…", icon: now == nil ? "hexagon" : "hexagon.fill", .secondary, size: .compact, help: name.map { "Follows \($0). Click to use another variable" } ?? "Let a colour variable decide this colour") { [weak self] in if let self { VariablePicker.show(self, colors: true, at: n, now: now, from: b, color: color) { set($0) } } }
    b.setContentCompressionResistancePriority(.init(1), for: .horizontal); guard now != nil else { return b }
    b.setContentHuggingPriority(.init(1), for: .horizontal); let x = Button("", icon: "xmark", .ghost, size: .compact, help: "Let go of the variable") { set(nil) }; let s = NSStackView(views: [b, x]); s.spacing = 2; s.distribution = .fill; return s }
  /// Makes a variable of a colour and hands it over to be used, both in one undo step.
  func newVariable(_ c: [CGFloat], _ use: (GUID) -> Void) {
    var made: GUID?, name = ""
    act { g in let m = g.scene.modes; let s = try g.scene.recorded { let home = try m.home(for: .color) ?? m.addSet("Variables").1; name = m.freeName("Colour", in: home); made = try m.add([.init(name, .color, [.color(c.count > 3 ? c : c + [1])])], to: home).1[0] }; return (s, nil) }
    guard let made else { return }; use(made); if let r = root { Toast.show("Made the variable “\(name)”", .done, in: r, action: ("Rename", { [weak self] in self?.modes.show(variable: made) })) } }
  func stacked(_ v: [NSView]) -> NSStackView { let s = NSStackView(views: v); s.orientation = .vertical; s.alignment = .leading; s.spacing = 6; for x in v { x.widthAnchor.constraint(equalTo: s.widthAnchor).isActive = true }; return s }
}
