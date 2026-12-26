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

  @objc func makeComponents() { if multi.stops() { return }; let l = picked; act { g in let r = try g.scene.makeComponents(l); if r.0.isEmpty { throw Refusal(l.count == 1 ? "This is a component already" : "These are components already") }; return r } }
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
  /// Variants nobody can reach, and the way back to the instance somebody came from.
  func aboutGroup(_ n: Node) -> Group? {
    guard let g = engine else { return nil }; let twice = g.sync { g.scene.conflicts(n) }; var rows: [NSView] = []
    if !twice.isEmpty { let t = label("\(twice.count) variants have the same values, so instances can only show one of them.", 12, UI.danger); t.lineBreakMode = .byWordWrapping; t.maximumNumberOfLines = 0; t.preferredMaxLayoutWidth = 230; rows += [t, Button("Show Them", .secondary, help: "Select these variants") { [weak self] in self?.canvas.select(twice) }] }
    if cameFrom != nil { rows.append(Button("Return to instance", icon: "arrow.uturn.backward", .secondary, help: "Return to the instance you came from") { [weak self] in self?.backToCopy() }) }
    return rows.isEmpty ? nil : Group("Component", rows) }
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

/// The components of a page as a list with folders: its sections and the frames at the top, and in them a folder for each part of a name like "Forms/Input/Text".
/// https://help.figma.com/hc/en-us/articles/360038663994
struct PartShelf {
  enum Line { case folder(path: String, name: String, count: Int, deep: Int, open: Bool), part(Library.Component, name: String, deep: Int) }
  /// Without `folders` everything stands in one row, under its whole name.
  static func lines(_ l: [Library.Component], page: Int, open: Set<String>, folders: Bool = true) -> [Line] {
    if !folders { return l.map { .part($0, name: $0.name, deep: 0) } }
    typealias Way = [(key: String, name: String)]; var out: [Line] = []
    let split = l.map { c -> (Library.Component, Way) in let parts = c.name.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
      return (c, c.rooms.map { ("#\($0.node)", $0.name) } + (parts.isEmpty ? [("", c.name)] : parts.map { ($0, $0) })) }
    func go(_ l: [(Library.Component, Way)], _ deep: Int, _ way: String) {
      var names: [String: String] = [:], by: [String: [(Library.Component, Way)]] = [:], own: [(Library.Component, Way)] = []
      for x in l { if x.1.count > deep + 1 { let f = x.1[deep]; names[f.key] = f.name; by[f.key, default: []].append(x) } else { own.append(x) } }
      let order = names.keys.sorted { let c = names[$0]!.localizedStandardCompare(names[$1]!); return c == .orderedSame ? $0 < $1 : c == .orderedAscending }
      for f in order { let k = by[f]!, path = way + "/" + f, on = open.contains(path); out.append(.folder(path: path, name: names[f]!, count: k.count, deep: deep, open: on)); if on { go(k, deep + 1, path) } }
      out += own.map { .part($0.0, name: $0.1.last?.name ?? $0.0.name, deep: deep) } }
    go(split, 0, "\(page)"); return out }
}

extension Editor {
  /// Shows another component in the instance under a point of the page. `deep`: the innermost one, also inside frames and other instances. https://help.figma.com/hc/en-us/articles/360039150413
  func swapUnder(_ p: CGPoint, _ c: Int, deep: Bool = false) {
    var k = canvas.hit(p, deep: deep); while let n = k, n.p.type != "INSTANCE" { k = n.parent }
    guard let n = k else { say(Refusal(deep ? "Drop it on an instance to swap it" : "Drop it on an instance to swap it. Hold ⌘ too for one inside a frame")); return }
    canvas.select([n]); swapPicked(c) }
  func swapPicked(_ c: Int) {
    let l = picked.filter { $0.p.type == "INSTANCE" }; guard !l.isEmpty else { say(Refusal("Select an instance first")); return }
    act { g in (try g.scene.swap(l, to: c), nil) } }
}
