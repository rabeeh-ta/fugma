import AppKit
import FigCodec

/// The variable behind a number in the panel: its name, and how to choose another or let go.
struct FieldVariable { var name: String?, about: Modes.About? = nil, choose: (NSView) -> Void, drop: () -> Void
  /// Everything there is to choose here, where that is more than a variable.
  var list: (() -> [MenuEntry])? = nil
  func entries(_ from: @escaping () -> NSView?) -> [MenuEntry] {
    if let list { return list() }; return [MenuEntry("Apply variable…", icon: "hexagon") { if let v = from() { DispatchQueue.main.async { choose(v) } } }] + (name.map { _ in [.detach(drop)] } ?? []) }
  /// The last part of a name like "space/large".
  static func short(_ s: String) -> String { s.split(separator: "/").last.map { $0.trimmingCharacters(in: .whitespaces) } ?? s }
}

extension MenuEntry {
  static func detach(_ f: @escaping () -> Void) -> MenuEntry { var m = MenuEntry("Detach variable", icon: "xmark", shortcut: "⌫", run: f); m.erases = true; return m } }

/// The list of variables that can go in one place, read away from the main thread when it is opened.
enum VariablePicker {
  /// `use`: the place it is for, as `Modes.offered` knows it. Variables kept for other places are left out, except the one that is there `now`.
  static func show(_ e: Editor, colors: Bool, kinds: [Modes.Kind]? = nil, at n: Node, now: GUID?, from v: NSView, color: [CGFloat]? = nil, use: String? = nil, _ pick: @escaping (GUID) -> Void) {
    guard let g = e.engine, v.window != nil else { return }
    let t = Thread {
      let all = g.shared { pause in g.scene.modes.choices(kinds ?? [colors ? .color : .number], at: n) { _ = pause() } }, l = Modes.fitting(all, for: use, keep: now)
      DispatchQueue.main.async { [weak v, weak e] in
        guard let v, let e, v.window != nil, e.engine === g else { return }
        guard !l.isEmpty || color != nil else { let place = Modes.places.first { $0.code == use }?.title ?? ""; e.say(Refusal(all.isEmpty ? (colors ? "This file has no color variables" : kinds != nil ? "This file has no string, number or boolean variables" : "This file has no number variables") : "No variable is offered for “\(place)”. A variable’s details say where it is")); return }
        var list: [MenuEntry] = color.map { c in [MenuEntry("Create variable", icon: "plus") { [weak e] in e?.makeVariable(nil, c, { _ in [] }, then: pick) }] + (l.isEmpty ? [] : [.separator]) } ?? [], home: GUID??
        for i in l { let a = i.about; if home != .some(a.set) { home = .some(a.set); list.append(.header(a.home)) }
          var m = MenuEntry(a.name, shortcut: a.brief, checked: i.id == now) { pick(i.id) }; m.help = a.told; if case .color(let c)? = a.value { m.swatch = NSColor(c).seen(in: Desk.profile) }; list.append(m) }
        if all.count > l.count { list += [.separator, MenuEntry("\(all.count - l.count) more \(all.count - l.count == 1 ? "is" : "are") for other places", enabled: false)] }
        let open = MenuList.show(list, from: v.bounds, in: v, search: l.count > 8) { [weak v] in (v as? Control)?.openMenu = nil; v?.needsDisplay = true }; (v as? Control)?.openMenu = open; v.needsDisplay = true } }
    t.stackSize = 4 << 20; t.qualityOfService = .userInitiated; t.start() }
}

extension Editor {
  /// Which numbers of the format the fields at the top of the panel stand for.
  private static let top = ["Width": Bound.width, "Height": Bound.height, "Opacity": Bound.opacity, "Radius": Bound.radius]
  /// Shows which numbers in the panel follow a variable. Called once the panel is there.
  func wireVariables(_ l: [Node]) {
    wireSizes(l)
    for (k, c) in Self.top { fields[k]?.codes = c }
    if l.contains(where: { !$0.isLoose }) { for k in ["Width", "Height"] { fields[k]?.codes = [] } }     // the size of a layer in a copy can't follow a variable yet
    var all = Array(fields.values); let own = Set(all.map(ObjectIdentifier.init))
    func look(_ v: NSView) { if let f = v as? Field { if f.codes.first ?? 0 < 1000, !own.contains(ObjectIdentifier(f)) { all.append(f) } } else { v.subviews.forEach(look) } }; for v in [inspector.layout, inspector.appearance, extra] as [NSView] { look(v) }
    wire(all, l) }
  /// Lets these fields follow variables, wherever they are: in the panel, or in a window beside it.
  func wire(_ all: [Field], _ l: [Node]) {
    guard let g = engine, let n = l.first, texting == nil, g.sync({ g.scene.modes.any }) else { for f in all { f.variable = nil }; return }
    let links: [Int: GUID] = l.count > 40 ? [:] : g.sync { var o = g.scene.bindings(n); for k in l.dropFirst() where !o.isEmpty { let q = g.scene.bindings(k); o = o.filter { q[$0.key] == $0.value } }; return o }
    for f in all { guard !f.codes.isEmpty, f.isEnabled else { f.variable = nil; continue }; let codes = f.codes, now = links[codes[0]]
      let about = now.flatMap { id in g.sync { g.scene.modes.about(id, at: n) } }
      f.variable = FieldVariable(name: now.map { _ in about?.name ?? "Missing variable" }, about: about, choose: { [weak self] v in guard let self else { return }; VariablePicker.show(self, colors: false, at: n, now: now, from: v, use: Bound.use(codes)) { id in self.act { g in (try g.scene.bind(self.picked, codes, to: id), nil) } } },
        drop: { [weak self] in self?.act { g in (try g.scene.bind(self?.picked ?? [], codes, to: nil), nil) } }) } }

  func stacked(_ v: [NSView]) -> NSStackView { let s = NSStackView(views: v); s.orientation = .vertical; s.alignment = .leading; s.spacing = 6; for x in v { x.widthAnchor.constraint(equalTo: s.widthAnchor).isActive = true }; return s }
}
