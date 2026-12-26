import AppKit
import FigCodec

/// More that can be done with components in the window: several at once, the way back from a main component, pushing changes, replacing every use.
extension Editor {
  private static var ways: UInt8 = 0
  /// Where somebody came from when they went to a main component: the copy, by the file it is in.
  private var ways: NSMapTable<Engine, NSNumber> {
    if let t = objc_getAssociatedObject(self, &Self.ways) as? NSMapTable<Engine, NSNumber> { return t }; let t = NSMapTable<Engine, NSNumber>.weakToStrongObjects(); objc_setAssociatedObject(self, &Self.ways, t, .OBJC_ASSOCIATION_RETAIN); return t }
  func leave(copy n: Node) { if let g = engine { ways.setObject((n.outer ?? n).index as NSNumber, forKey: g) } }
  private var cameFrom: Int? { guard let g = engine, let i = ways.object(forKey: g)?.intValue, i < g.scene.total(), !g.scene.isGone(i) else { return nil }; return i }
  @objc func backToCopy() { if let i = cameFrom { browser.visit(i) } else { say(Refusal("Go to a main component from an instance first")) } }

  @objc func makeComponents() { if multi.stops() { return }; let l = picked; act { g in try g.scene.makeComponents(l) } }
  @objc func pushToMain() { guard let n = canvas.selected else { say(Refusal("Select an instance first")); return }; act { g in (try g.scene.push(n), nil) } }
  @objc func selectMatching() {
    guard let g = engine, !picked.isEmpty else { return }; let l = g.sync { g.scene.matching(picked) }; guard l.count > picked.count else { say(Refusal("No other frame has a layer like this")); return }
    canvas.select(l); l.forEach(reveal) }
  /// Looks for matching layers beside the window. They get a button in the panel, light blue outlines while Shift is held, and Shift with a click or a box takes only them.
  func seekTwins(_ l: [Node]) {
    Self.seeks += 1; let ticket = Self.seeks, c = canvas, known = c.twins + c.twinsOf; guard let g = engine, l.count <= 50, !l.isEmpty, l.allSatisfy({ $0.parent.map { !["CANVAS", "SECTION"].contains($0.p.type ?? "") } ?? false }) else { c.setTwins([], of: []); return }
    // More of the same: what is known stays until the new answer is there.
    if l.allSatisfy({ n in known.contains { $0 === n } }) { c.setTwins(known.filter { k in !l.contains { $0 === k } }, of: l) } else { c.setTwins([], of: []) }
    Self.seeker.asyncAfter(deadline: .now() + 0.12) { [weak self] in guard Self.seeks == ticket else { return }
      let all = g.shared { pause in g.scene.matching(l) { _ = pause() } }
      DispatchQueue.main.async { guard let self, Self.seeks == ticket, self.engine === g, self.canvas === c else { return }; let t = Array(all.dropFirst(l.count)); c.setTwins(t, of: l); guard !t.isEmpty else { return }
        let b = Button("", icon: "tern.matching", .ghost, help: "Select matching layers (⌥⌘A)") { [weak self] in self?.selectMatching() }; b.identifier = .init("matching"); self.inspector.addAct(b) } } }
  private static var seeks = 0
  private static let seeker = DispatchQueue(label: "fugma.matching", qos: .utility)
  @objc func replaceEveryUse() {
    guard let g = engine, let n = canvas.selected else { return }; let from: Int? = g.sync { if n.p.type == "SYMBOL" || g.scene.isVariantSet(n) { return n.index }; return g.scene.component(of: n).map { i in g.scene.parent(i).flatMap { g.scene.isVariants($0) ? $0 : nil } ?? i } }
    guard let from else { say(Refusal("Select a component or an instance first")); return }; replaceUses(of: from) }
  /// Asks for the other component, then switches every copy. One step to undo.
  func replaceUses(of from: Int) {
    guard let v = root else { return }; let c = canvas.convert(canvas.bounds, to: v)
    browser.parts { [weak self] l in MenuList.show(l.filter { $0.node != from }.map { p in MenuEntry(p.name) { self?.replaceUses(of: from, with: p.node) } }, from: NSRect(x: c.midX - 120, y: c.midY + (v.isFlipped ? -160 : 160), width: 240, height: 1), in: v, search: true) } }
  func replaceUses(of from: Int, with to: Int) {
    if looksOnly() { return }
    guard let g = engine, let root else { return }; endTrial(); let start = Date(); var next = start.addingTimeInterval(0.35), wait: Waiting?; defer { wait?.removeFromSuperview() }
    let back: (title: String, run: () -> Void) = ("Undo", { [weak self] in self?.undoEdit() })
    do {
      let r = try g.sync { let total = g.scene.copyRecords(of: from).count; return try g.scene.replaceUses(of: from, with: to) { n in guard Date() > next else { return true }; next = Date().addingTimeInterval(0.06); if wait == nil { wait = Waiting(total) }; return wait!.show(n, over: root) } }
      if !r.step.isEmpty { remember(r.step, "Replace Every Use"); agents.edits.forget(); land(r.step) }
      Toast.show("Replaced \(r.done.formatted()) \(r.done == 1 ? "copy" : "copies")" + (r.left > 0 ? ". \(r.left.formatted()) couldn't change" : ""), r.left > 0 ? .info : .done, in: root, stay: 12, action: r.step.isEmpty ? nil : back)
    } catch is CancellationError { Toast.show("Stopped. Nothing was changed.", .info, in: root) } catch { say(error as? Refusal ?? Refusal("This couldn't be replaced")) } }

  /// Menu items that belong here, for the right-click menu.
  func workMenu(_ n: Node, _ item: (String, Selector, String, NSEvent.ModifierFlags, Bool) -> Void) {
    guard let g = engine else { return }; let all = picked, mains = all.allSatisfy { $0.p.type == "SYMBOL" }, set = g.sync { g.scene.isVariantSet(n) }
    if n.isLoose, all.count > 1, !mains, all.allSatisfy({ $0.isLoose && $0.p.type != "SECTION" }) { item("Create multiple components", #selector(makeComponents), "", .command, true); item("Combine as variants", #selector(combineVariants), "", .command, true) }
    if g.sync({ g.scene.canMatch(all) }) { item("Select matching layers", #selector(selectMatching), "", .command, true) }
    if n.p.type == "SYMBOL" || set || n.p.type == "INSTANCE" && n.isLoose { item("Replace every use…", #selector(replaceEveryUse), "", .command, true) }
    if n.p.type == "INSTANCE", n.isLoose { item("Push changes to main component", #selector(pushToMain), "", .command, true) }
    if n.p.type == "SYMBOL" || set, cameFrom != nil { item("Return to instance", #selector(backToCopy), "", .command, true) } }

  // MARK: Panel
  /// The note and link of a component, and variants nobody can reach.
  func aboutGroup(_ n: Node) -> Group? {
    guard let g = engine, let a = g.sync({ g.scene.about(n) }) else { return nil }; let twice = g.sync { g.scene.conflicts(n) }, note = NoteField(a.note), link = Field(icon: "link", numeric: false, help: "Where to read more"); var rows: [NSView] = []
    note.setAccessibilityLabel("What this component is for"); note.commit = { [weak self] t in self?.act { g in (try g.scene.describe(n, note: t), nil) } }
    link.value = a.link; link.placeholder = "Link to more about it"; link.commit = { [weak self] t in let s = t.trimmingCharacters(in: .whitespaces); if s != a.link { self?.act { g in (try g.scene.describe(n, link: s.isEmpty || s.contains(":") ? s : "https://" + s), nil) } } }
    if !twice.isEmpty { let t = label("\(twice.count) variants have the same values, so instances can only show one of them.", 12, UI.danger); t.lineBreakMode = .byWordWrapping; t.maximumNumberOfLines = 0; t.preferredMaxLayoutWidth = 230; rows += [t, Button("Show Them", .secondary, help: "Select these variants") { [weak self] in self?.canvas.select(twice) }] }
    rows += [note, link]; if cameFrom != nil { rows.append(Button("Return to instance", icon: "arrow.uturn.backward", .secondary, help: "Return to the instance you came from") { [weak self] in self?.backToCopy() }) }
    return Group("About", rows) }
  /// Switch for a copy inside a main component: its properties can be set on the copies of that component.
  func exposeGroup(_ n: Node) -> Group? {
    guard let g = engine, let on = g.sync({ g.scene.exposure(n) }) else { return nil }
    let t = Toggle("Show its properties outside", isOn: on, help: "Instances of this component can set the properties of this part"); t.changed = { [weak self] x in self?.act { g in (try g.scene.expose(n, x), nil) } }; return Group("Inside a component", [t]) }
  /// A small menu for one row of a main component's properties.
  func rowMenu(_ what: String, first: Bool, last: Bool, up: @escaping () -> Void, down: @escaping () -> Void, gone: (() -> Void)?) -> Button {
    let at = Spot(), b = Button("", icon: "ellipsis", .ghost, size: .compact, help: "Move or delete \(what)") { guard let b = at.view else { return }
      MenuList.show([MenuEntry("Move Up", icon: "arrow.up", enabled: !first, run: up), MenuEntry("Move Down", icon: "arrow.down", enabled: !last, run: down)] + (gone.map { [.separator, MenuEntry("Delete", icon: "minus.circle", destructive: true, run: $0)] } ?? []), from: b.bounds, in: b) }
    at.view = b; return b }
}

/// Lets what a button does find the button: while it is being made there is nothing yet to hold on to, and a weak capture stays empty.
final class Spot { weak var view: NSView? }

extension Editor {
}

extension Browser {
  /// All components, and which of them a property offers first.
  func parts(for p: (part: Int, def: GUID)?, _ then: @escaping ([Library.Component], [Int]) -> Void) {
    parts { [weak self] l in guard let self, let p, let s = session, let g = editor.engine else { then(l, []); return }
      s.queue.async { let first = g.shared { _ in g.scene.preferred(p.part, p.def) }; DispatchQueue.main.async { [weak self] in if self?.session === s { then(l, first) } } } } }
}

/// The components of a file as a list with folders. A name like "Forms/Input/Text" lies in two folders.
struct PartShelf {
  enum Line { case folder(path: String, name: String, count: Int, deep: Int, open: Bool), part(Library.Component, name: String, deep: Int) }
  static func lines(_ l: [Library.Component], page: Int, open: Set<String>) -> [Line] {
    let split = l.map { ($0, $0.name.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }) }; var out: [Line] = []
    func go(_ l: ArraySlice<(Library.Component, [String])>, _ deep: Int, _ way: String) {
      var order: [String] = [], by: [String: [(Library.Component, [String])]] = [:], own: [(Library.Component, [String])] = []
      for x in l { if x.1.count > deep + 1 { if by[x.1[deep]] == nil { order.append(x.1[deep]) }; by[x.1[deep], default: []].append(x) } else { own.append(x) } }
      for f in order { let k = by[f]!, path = way + "/" + f, on = open.contains(path); out.append(.folder(path: path, name: f, count: k.count, deep: deep, open: on)); if on { go(k[...], deep + 1, path) } }
      out += own.map { .part($0.0, name: $0.1.last ?? $0.0.name, deep: deep) } }
    go(split[...], 0, "\(page)"); return out }
}

extension Editor {
  /// Shows another component in the copy under a point of the page.
  func swapUnder(_ p: CGPoint, _ c: Int) {
    var k = canvas.hit(p, deep: false); while let n = k, n.p.type != "INSTANCE" { k = n.parent }; guard let n = k else { say(Refusal("Drop it on an instance to swap it")); return }
    canvas.select([n]); swapPicked(c) }
  func swapPicked(_ c: Int) {
    let l = picked.filter { $0.p.type == "INSTANCE" }; guard !l.isEmpty else { say(Refusal("Select an instance first")); return }
    act { g in (try g.scene.swap(l, to: c), nil) } }
}
