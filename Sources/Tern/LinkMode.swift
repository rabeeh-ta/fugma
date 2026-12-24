import AppKit
import FigCodec

/// Making prototypes: the third use of the right panel. Links are arrows over the canvas, and are changed in the panel.
/// Nothing here runs, and nothing is read, while the panel is for editing or inspecting.
final class LinkMode {
  struct Row { weak var node: Node?; let items: [LinkItem], aims: [Int: Node] }
  unowned let editor: Editor; private(set) var on = false; let arrows: LinkArrows
  /// Links by the screen they are on.
  private var read: [ObjectIdentifier: (top: Node, rows: [Row])] = [:], reading: ObjectIdentifier?, stale = Set<ObjectIdentifier>(), turn = 0
  /// The link shown in the panel.
  private(set) var chosen: Data?
  /// The layer whose link was clicked. Only then does the delete key mean the link and not the layer.
  private weak var clicked: Node?
  /// How the last link moved. The next one does the same.
  private var last = Link.Action(kind: .go)
  /// For tests: milliseconds for one reading step, and to fill the panel.
  private(set) var steps: [Double] = [], filled = 0.0
  init(_ e: Editor) { editor = e; arrows = LinkArrows(e.canvas); arrows.mode = self }

  func set(_ v: Bool) {
    guard v != on else { return }; on = v; let c = editor.canvas
    if v { arrows.frame = c.bounds; c.addSubview(arrows); c.arrows = arrows; arrows.place() } else { turn += 1; c.arrows = nil; arrows.removeFromSuperview(); read = [:]; reading = nil; stale = []; chosen = nil; keyWait = nil } }

  /// The page is left, and with it the screens that were read.
  func forget() { turn += 1; read = [:]; reading = nil; stale = [] }

  // MARK: Reading the links in view
  /// Screens of the page, also those in sections, without building anything.
  func tops() -> [Node] { var out: [Node] = []; func add(_ l: [Node], _ deep: Int) { for n in l where n.p.visible != false { switch n.p.type { case "SECTION" where deep < 4: add(n.ready ?? [], deep + 1); case "FRAME", "SYMBOL", "INSTANCE": out.append(n); default: break } } }; add(editor.canvas.page?.ready ?? [], 0); return out }
  func top(_ n: Node) -> Node { var k = n; while let p = k.parent, p.p.type != "CANVAS", p.p.type != "SECTION" { k = p }; return k }
  private var near: [Node] { let c = editor.canvas, v = c.visiblePage; return tops().filter { let f = $0.pageFrame; return max(f.width, f.height) * c.zoom >= 40 && f.intersects(v) } }
  /// Reads the screens in view, one after another, a few milliseconds at a time.
  func look() {
    guard on, reading == nil, editor.ready, let g = editor.engine, let page = editor.canvas.page else { return }
    let mid = editor.canvas.visiblePage, l = near.filter { read[ObjectIdentifier($0)]?.top !== $0 || stale.contains(ObjectIdentifier($0)) }
    guard let n = l.min(by: { hypot($0.pageFrame.midX - mid.midX, $0.pageFrame.midY - mid.midY) < hypot($1.pageFrame.midX - mid.midX, $1.pageFrame.midY - mid.midY) }) else { return }
    let id = ObjectIdentifier(n), t = turn; reading = id; stale.remove(id); var todo = [n], out: [Row] = [], left = 5000; let memory = Scene.LinkMemory()
    func some() { g.run(urgent: false, keep: true) { [weak self] in
      let from = Date(), end = from.addingTimeInterval(0.005); while Date() < end, left > 0, let k = todo.popLast() { left -= 1; guard k.p.visible != false else { continue }
        let i = g.scene.linkItems(k, memory); if !i.isEmpty { out.append(Row(node: k, items: i, aims: Self.aims(k, i, g.scene, page))) }; if k.hasChildren, k.p.type != "BOOLEAN_OPERATION" { todo += k.children } }
      let took = Date().timeIntervalSince(from) * 1000, more = !todo.isEmpty && left > 0
      DispatchQueue.main.async { guard let self, self.on, self.turn == t, self.editor.canvas.page === page else { return }; self.steps.append(took); if more { some(); return }
        self.reading = nil; let had = self.read[id]?.rows.count ?? 0; self.read[id] = (n, out); if self.read.count > 300 { self.read = self.read.filter { var k: Node? = $0.value.top; while let q = k, q !== page { k = q.parent }; return k != nil } }; self.arrows.place(); if self.editor.picked.count == 1, self.editor.canvas.selected === n, out.count != had { self.refill() }; self.look() } } }
    some() }
  /// Where links lead that end on the canvas itself: another state of the component they are in, or a layer to scroll to.
  private static func aims(_ n: Node, _ l: [LinkItem], _ s: Scene, _ page: Node) -> [Int: Node] {
    var out: [Int: Node] = [:]; for i in l { for case .does(let a) in i.steps { guard let t = a.target else { continue }
      switch a.kind { case .state: if !n.insideInstance, n.p.type != "INSTANCE" { out[t] = place(t, s, page) }; case .scroll: out[t] = place(t, s, page); default: break } } }; return out }
  private static func place(_ i: Int, _ s: Scene, _ page: Node) -> Node? { var way = [i], k = i; while way.count < 200, let p = s.parent(k), p != page.index { way.insert(p, at: 0); k = p }; var n = page; for w in way { guard n.loaded, let c = n.children.first(where: { $0.index == w }) else { return nil }; n = c }; return n }
  var rows: [Row] { near.flatMap { read[ObjectIdentifier($0)]?.rows ?? [] } }
  func rows(on n: Node) -> [Row] { read[ObjectIdentifier(top(n))]?.rows ?? [] }

  // MARK: Choosing and changing
  func choose(_ n: Node, _ id: Data) { chosen = id; let e = editor; if e.canvas.selected !== n || e.picked.count != 1 { e.canvas.select([n]); e.reveal(n) }; e.fill(n); clicked = n; arrows.place() }
  /// Runs a change as one undo step and shows it at once.
  private func change(_ n: Node, _ id: Data?, _ c: LinkChange) {
    var new = id; editor.act { g in let r = try g.scene.changeLink(n, id, c); new = r.id; return (r.step, [n]) }
    if case .remove = c { chosen = nil } else { chosen = new }; again(n); editor.fill(editor.canvas.selected) }
  private func again(_ n: Node) {
    guard let g = editor.engine, let page = editor.canvas.page else { return }; let id = ObjectIdentifier(top(n)); stale.insert(id)
    let i = g.sync { g.scene.linkItems(n) }; if var r = read[id] { r.rows.removeAll { $0.node === n || $0.node == nil }; if !i.isEmpty { r.rows.append(Row(node: n, items: i, aims: g.sync { Self.aims(n, i, g.scene, page) })) }; read[id] = r }
    arrows.place(); look() }
  /// A new link from a layer to where the drag ended.
  func connect(_ n: Node, to p: CGPoint) {
    guard let g = editor.engine, let (to, kind) = aim(n, p) else { return }; var a = Link.Action(kind: kind, target: to.index)
    switch kind { case .state: a.move = "SMART_ANIMATE"; a.time = 0.3; a.bezier = Pace.curves["OUT_CUBIC"]!; if PlayMotion.smart.contains(last.move) { a.time = last.time; a.curve = last.curve; a.bezier = last.bezier }
    case .scroll: a.move = "SCROLL_ANIMATE"; a.time = 0.3; a.bezier = Pace.curves["OUT_CUBIC"]!
    default: a.move = last.move == "SCROLL_ANIMATE" ? a.move : last.move; a.time = last.time; a.curve = last.curve; a.bezier = last.bezier }
    _ = g; change(n, nil, .add(a)) }
  /// What a drag would lead to: another screen, another state of the same component, or a layer on the same screen.
  func aim(_ n: Node, _ p: CGPoint) -> (Node, Link.Kind)? {
    let mine = top(n); guard let t = tops().last(where: { $0.pageFrame.contains(p) }) else { return nil }
    if t !== mine { return isSet(t) ? editor.engine?.peek { kids in kids(t).last { $0.pageFrame.contains(p) } }.map { ($0, .go) } : (t, .go) }
    if isSet(t) { var own: Node? = n; while let k = own, k.p.type != "SYMBOL" { own = k.parent }; return editor.engine?.peek { kids in kids(t).last { $0.p.type == "SYMBOL" && $0.pageFrame.contains(p) } }.flatMap { $0 === own ? nil : ($0, .state) } }
    guard let k = editor.canvas.hit(p, deep: true), k !== t, k !== n else { return nil }; var up: Node? = k; while let q = up { if q === n { return nil }; up = q.parent }; up = n; while let q = up { if q === k { return nil }; up = q.parent }
    return k.insideInstance ? nil : (k, .scroll) }
  private func isSet(_ n: Node) -> Bool { n.p.type == "FRAME" && n.ready?.first?.p.type == "SYMBOL" }
  func removeChosen() -> Bool { guard on, let id = chosen, let n = editor.canvas.selected, clicked === n else { return false }; change(n, id, .remove); return true }

  // MARK: The panel
  func fill() {
    clicked = nil
    let l = editor.picked; for n in l { stale.insert(ObjectIdentifier(top(n))) }; look(); refill() }
  /// Also when the links inside the selected screen have been read, which is a moment after it was selected.
  private func refill() {
    Later.run("links") { [weak self] in self?.editor.steady("links") { guard let self, self.on, self.editor.ready else { return }; let p = self.editor.handover.panel, at = self.editor.focused(in: p); self.show(); self.editor.focus(at, in: p) } } }
  private func add(_ v: NSView) { editor.handover.add(v) }
  private func words(_ s: String) -> NSTextField { let t = label(s, 12); t.lineBreakMode = .byWordWrapping; t.maximumNumberOfLines = 0; t.preferredMaxLayoutWidth = 230; return t }
  func show() {
    let t0 = CACurrentMediaTime(); defer { filled = (CACurrentMediaTime() - t0) * 1000 }; editor.handover.clear(); keyWait = nil
    guard let g = editor.engine else { return }
    guard editor.picked.count == 1, let n = editor.canvas.selected else { page(g); return }
    let (items, traits, closed) = g.sync { (g.scene.linkItems(n), g.scene.playTraits(n), g.scene.closed(n, text: false)) }
    if chosen == nil || !items.contains(where: { $0.id == chosen }) { chosen = items.first?.id }
    let plus = Button("", icon: "plus", .ghost, help: "Add a link") { [weak self] in self?.offer(n) }; plus.isEnabled = closed == nil
    var rows: [NSView] = items.map { i in LinkRow(Self.when(i.link), self.goal(i, g), on: i.id == chosen && items.count > 1, icon: Self.icon(i)) { [weak self] in self?.choose(n, i.id) } }
    if let closed { rows.append(words(closed)) } else if items.isEmpty { rows.append(words("Drag the round handle beside the layer to a screen, or press +.")) }
    add(Group("Links", rows, accessory: plus))
    if let i = items.first(where: { $0.id == chosen }), closed == nil { details(n, i, g) }
    if closed == nil { frame(n, traits) }
    if n === top(n) { let inner = self.rows(on: n).filter { $0.node !== n }; let l = inner.flatMap { r in r.items.map { (r, $0) } }, gone = l.filter { $0.1.link.lost == .gone }.count
      if !l.isEmpty { var v: [NSView] = l.prefix(14).map { r, i in LinkRow(r.node?.p.name ?? "", self.goal(i, g), on: false, icon: Self.icon(i)) { [weak self, weak node = r.node] in if let node { self?.choose(node, i.id) } } }; if l.count > 14 { v.append(label("And \(l.count - 14) more", 12)) }; if gone > 0 { v.append(words(gone == 1 ? "One of these leads to a screen that isn't in this file." : "\(gone) of these lead to screens that aren't in this file.")) }; add(Group("On this screen", v)) } }
  }
  /// Nothing selected: where the prototypes of this page start.
  private func page(_ g: Engine) {
    if editor.picked.count > 1 { add(Group("Links", [words("Select one layer to link it.")])); return }
    let s = g.sync { g.scene.flows(editor.pageIndex) }
    add(Group("Starting points", s.isEmpty ? [words("Select a screen to let a prototype start there.")] : s.map { f in LinkRow(f.name, "", on: false, icon: "flag") { [weak self] in _ = self?.editor.seek(f.screen) } }))
    add(Group("Links", [words("Select a layer, then drag the round handle beside it to another screen.\n\nClick an arrow to change what it does.")])) }

  static let whens: [(String, Link.Event)] = [("Click", .click), ("Hover", .hover), ("Press", .press), ("Key", .key), ("After a delay", .wait), ("Mouse enters", .enter), ("Mouse leaves", .leave), ("Mouse down", .down), ("Mouse up", .up), ("Drag", .drag)]
  static func when(_ l: Link) -> String { let n = whens.first { $0.1 == l.event }?.0 ?? (l.event == .mouseIn ? "Mouse enters" : "Mouse leaves"); return l.event == .key ? keyName(l.keys) : l.event == .wait ? "After \(Field.text(l.wait * 1000)) ms" : n }
  static func keyName(_ k: [Int]) -> String { let names = [13: "Return", 27: "Esc", 32: "Space", 9: "Tab", 8: "Delete", 46: "Forward delete", 37: "←", 38: "↑", 39: "→", 40: "↓", 16: "⇧", 17: "⌃", 18: "⌥", 91: "⌘"]; return k.isEmpty ? "Key" : k.map { names[$0] ?? (UnicodeScalar($0).map { String(Character($0)) } ?? "\($0)") }.joined(separator: " ") }
  static func icon(_ i: LinkItem) -> String { if i.link.lost == .gone, case .nowhere? = i.steps.first { return "exclamationmark.triangle" }; guard case .does(let a)? = i.steps.first else { return "arrow.right" }; switch a.kind { case .go: return "arrow.right"; case .over, .swap: return "square.on.square"; case .state: return "diamond"; case .scroll: return "arrow.down"; case .back: return "chevron.left"; case .close: return "xmark"; case .url: return "link" } }
  private func goal(_ i: LinkItem, _ g: Engine) -> String {
    guard let s = i.steps.first else { return "Nowhere" }; switch s { case .nowhere: return i.link.lost == .gone ? "Not in this file" : "Nowhere"; case .other: return "Something else"
    case .does(let a): switch a.kind { case .back: return "Back"; case .close: return "Close"; case .url(let u): return u; case .state: return a.target.map { Self.short(g.scene.title($0)) } ?? ""; default: return a.target.map { g.scene.title($0) } ?? "" } } }
  /// "Size=Small, State=Hover" as "Small, Hover".
  static func short(_ s: String) -> String { let p = s.split(separator: ","); return p.allSatisfy { $0.contains("=") } && !p.isEmpty ? p.map { $0.split(separator: "=", maxSplits: 1).last!.trimmingCharacters(in: .whitespaces) }.joined(separator: ", ") : s }

  private func offer(_ n: Node) { guard let g = editor.engine else { return }; let states = g.sync { g.scene.statesNear(n) }
    if let s = screens(n, g).first { change(n, nil, .add(with(last, .go, s))) } else if let s = states.first(where: { $0 != own(n, g) }) { var a = with(last, .state, s); if !PlayMotion.smart.contains(a.move) { a.move = "SMART_ANIMATE"; a.time = 0.3 }; change(n, nil, .add(a)) } else { change(n, nil, .add(.init(kind: .back))) } }
  private func with(_ a: Link.Action, _ k: Link.Kind, _ t: Int?) -> Link.Action { var b = a; b.kind = k; b.target = t; b.offset = nil; if b.move == "SCROLL_ANIMATE" { b.move = "INSTANT_TRANSITION" }; return b }
  /// The nearest other screens first.
  private func screens(_ n: Node, _ g: Engine) -> [Int] { let t = top(n), f = t.pageFrame; return tops().filter { $0 !== t && !isSet($0) }.sorted { hypot($0.pageFrame.midX - f.midX, $0.pageFrame.midY - f.midY) < hypot($1.pageFrame.midX - f.midX, $1.pageFrame.midY - f.midY) }.map(\.index) }
  private func own(_ n: Node, _ g: Engine) -> Int? { var k: Node? = n; while let c = k { if c.p.type == "SYMBOL" { return c.index }; if let i = g.sync({ g.scene.component(of: c) }) { return i }; k = c.parent }; return nil }

  private var keyWait: Any? { didSet { if let o = oldValue { NSEvent.removeMonitor(o) } } }
  private static let kinds: [(String, Link.Kind)] = [("Go to", .go), ("Open over", .over), ("Swap with", .swap), ("Change state", .state), ("Scroll to", .scroll), ("Go back", .back), ("Close", .close), ("Open a web address", .url(""))]
  private static func number(_ k: Link.Kind) -> Int { switch k { case .go: return 0; case .over: return 1; case .swap: return 2; case .state: return 3; case .scroll: return 4; case .back: return 5; case .close: return 6; case .url: return 7 } }
  private func details(_ n: Node, _ i: LinkItem, _ g: Engine) {
    let id = i.id, when = Dropdown(help: "What starts it"); when.items = Self.whens.map(\.0); when.index = Self.whens.firstIndex { $0.1 == i.link.event } ?? (i.link.event == .mouseIn ? 5 : 6); when.searchAbove = 20
    when.pick = { [weak self] k in let e = Self.whens[k].1; self?.change(n, id, .when(e, wait: i.link.wait > 0 ? i.link.wait : 0.8, keys: i.link.keys.isEmpty ? [13] : i.link.keys)) }
    var first: [NSView] = [when]
    if i.link.event == .wait { let f = Field("", icon: "clock", suffix: "ms", range: 1...600_000, help: "How long to wait"); f.value = Field.text(i.link.wait * 1000); let put = { [weak self] (v: Double) in self?.change(n, id, .when(.wait, wait: v / 1000, keys: [])); return () }; f.commit = { if let v = Double($0) { put(v) } }; f.scrubbed = put; first.append(f) }
    if i.link.event == .key { var b: Button!; b = Button(Self.keyName(i.link.keys), icon: "keyboard", .secondary, help: "Choose another key") { [weak self] in b.title = "Press a key"
      self?.keyWait = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in self?.keyWait = nil; guard let c = Player.code(e) else { return nil }; self?.change(n, id, .when(.key, wait: 0, keys: [c])); return nil } }; first.append(b) }
    let gone = Button("", icon: "minus", .ghost, help: "Remove this link (⌫)") { [weak self] in self?.change(n, id, .remove) }
    add(Group("When", first, accessory: gone))
    for (k, s) in i.steps.enumerated() { step(n, i, k, s, g) }
    if case .does? = i.steps.last { let b = Button("Then something else", icon: "plus", .ghost, help: "Do another thing at the same time") { [weak self] in self?.change(n, id, .step(i.steps.count, .init(kind: .close))) }; let h = NSStackView(views: [b]); h.alignment = .top; h.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 10, right: 12); h.bottomAnchor.constraint(equalTo: b.bottomAnchor, constant: 10).isActive = true; add(h) }
  }
  private func step(_ n: Node, _ i: LinkItem, _ k: Int, _ s: LinkItem.Step, _ g: Engine) {
    let id = i.id, title = k == 0 ? "Then" : "And then", cut = i.steps.count > 1 ? Button("", icon: "minus", .ghost, help: "Remove this step") { [weak self] in self?.change(n, id, .removeStep(k)) } : nil
    if case .other = s { add(Group(title, [words("Fugma can't show this step. It stays in the file as it is.")], accessory: cut)); return }
    var a = Link.Action(kind: .go), nowhere = true; if case .does(let x) = s { a = x; nowhere = false }
    func put(_ f: (inout Link.Action) -> Void) { var b = a; f(&b); if b.move != "SCROLL_ANIMATE" { last = b }; change(n, id, .step(k, b)) }
    let near = screens(n, g), states = g.sync { g.scene.statesNear(n) }, mine = own(n, g), kinds = Dropdown(help: "What happens"); kinds.items = Self.kinds.map(\.0); kinds.index = Self.number(a.kind); kinds.isMixed = false; kinds.searchAbove = 20
    kinds.pick = { [weak self] v in guard let self else { return }; let kind = Self.kinds[v].1
      switch kind {
      case .go, .over, .swap: let keep = a.target.flatMap { near.contains($0) ? $0 : nil }; put { $0 = self.with($0, kind, keep ?? near.first) }
      case .state: put { $0 = self.with($0, kind, states.first { $0 != mine }); if !["SMART_ANIMATE", "DISSOLVE", "INSTANT_TRANSITION"].contains($0.move) { $0.move = "SMART_ANIMATE" } }
      case .scroll: if case .scroll = a.kind {} else { self.editor.say(Refusal("Drag the round handle to a layer on this screen to scroll there")); self.show() }
      case .url: self.address(n, id, k, kinds)
      default: put { $0 = Link.Action(kind: kind) } } }
    var rows: [NSView] = [kinds]
    switch a.kind {
    case .go, .over, .swap, .state:
      let isState: Bool = { if case .state = a.kind { return true }; return false }(), l = isState ? states : near, d = Dropdown(help: isState ? "The state to show" : "The screen to go to"); let known = a.target.flatMap { l.firstIndex(of: $0) }
      var names = l.map { isState ? Self.short(g.scene.title($0)) : g.scene.title($0) }; let extra = known == nil ? [nowhere ? "Choose a screen" : a.target.map { g.scene.title($0) } ?? "Nowhere"] : []; names = extra + names; d.items = names; d.index = known ?? 0
      d.pick = { v in let i = v - extra.count; if l.indices.contains(i) { put { $0.target = l[i] } } }; rows.append(d)
    case .scroll: rows.append(ValueRow("Layer", a.target.map { g.scene.title($0) } ?? ""))
    case .url(let u): let f = Field("", icon: "link", numeric: false, help: "Web address"); f.value = u; f.commit = { [weak self] t in if t.trimmingCharacters(in: .whitespaces).isEmpty { self?.show() } else { put { $0.kind = .url(Self.whole(t)) } } }; rows.append(f)
    default: break }
    if nowhere, i.link.lost == .gone { rows.append(words("The screen this led to isn't in this file. Choose another one.")) }
    add(Group(title, rows, accessory: cut))
    switch a.kind { case .back, .close, .url: return; default: break }; if nowhere { return }
    add(Group("How", how(a, put)))
  }
  static func whole(_ t: String) -> String { let t = t.trimmingCharacters(in: .whitespacesAndNewlines); return t.contains(":") ? t : "https://" + t }
  private func address(_ n: Node, _ id: Data, _ k: Int, _ from: NSView) {
    let f = Field("", icon: "link", numeric: false, help: "Web address"), box = NSView(frame: NSRect(x: 0, y: 0, width: 260, height: 52)); f.frame = NSRect(x: 12, y: 12, width: 236, height: UI.height); f.placeholder = "example.com"; box.addSubview(f); f.translatesAutoresizingMaskIntoConstraints = true
    f.commit = { [weak self] t in Popup.current?.close(); if !t.trimmingCharacters(in: .whitespaces).isEmpty { self?.change(n, id, .step(k, .init(kind: .url(Self.whole(t))))) } }
    Popup.show(TitledPanel("Web address", box), from: from.bounds, in: from, side: .left, focus: f) { [weak self] in self?.show() } }

  // MARK: How it moves
  private static let styles: [(String, String)] = [("Instant", "INSTANT_TRANSITION"), ("Fade", "DISSOLVE"), ("Smart", "SMART_ANIMATE"), ("Move in", "MOVE_FROM_"), ("Move out", "MOVE_OUT_TO_"), ("Push", "PUSH_FROM_"), ("Slide in", "SLIDE_FROM_"), ("Slide out", "SLIDE_OUT_TO_")]
  static let curves: [(String, String)] = [("Ease out", "OUT_CUBIC"), ("Ease in", "IN_CUBIC"), ("Ease in and out", "INOUT_CUBIC"), ("Steady", "LINEAR"), ("Pull back first", "IN_BACK_CUBIC"), ("Swing past", "OUT_BACK_CUBIC"), ("Pull back and swing", "INOUT_BACK_CUBIC"), ("Own curve", "CUSTOM_CUBIC"), ("", ""),
    ("Gentle spring", "GENTLE_SPRING"), ("Quick spring", "SPRING_PRESET_ONE"), ("Bouncy spring", "SPRING_PRESET_TWO"), ("Slow spring", "SPRING_PRESET_THREE"), ("Own spring", "CUSTOM_SPRING")]
  private func how(_ a: Link.Action, _ put: @escaping ((inout Link.Action) -> Void) -> Void) -> [NSView] {
    var l = Self.styles; switch a.kind { case .state: l = Array(l.prefix(3)); case .scroll: l = [l[0], ("Smooth", "SCROLL_ANIMATE")]; default: break }
    let ends = ["LEFT", "RIGHT", "TOP", "BOTTOM"], move = a.move == "FADE" ? "DISSOLVE" : a.move == "MAGIC_MOVE" ? "SMART_ANIMATE" : a.move, at = l.firstIndex { move == $0.1 || $0.1.hasSuffix("_") && move.hasPrefix($0.1) && !($0.1 == "MOVE_FROM_" && move.hasPrefix("MOVE_OUT")) } ?? 0, end = ends.first { move.hasSuffix("_" + $0) }
    let d = Dropdown(help: "How the change looks"); d.items = l.map(\.0); d.index = at; var out: [NSView] = [d]
    d.pick = { v in put { $0.move = l[v].1.hasSuffix("_") ? l[v].1 + (end ?? "RIGHT") : l[v].1; if $0.move != "INSTANT_TRANSITION", $0.time < 0.02 { $0.time = 0.3; if $0.bezier.isEmpty { $0.bezier = Pace.curves[$0.curve] ?? Pace.springs[$0.curve] ?? [] } } } }
    if l[at].1.hasSuffix("_") { let away = l[at].1.hasSuffix("OUT_TO_"), names = ["left", "right", "top", "bottom"], icons = away ? ["arrow.left", "arrow.right", "arrow.up", "arrow.down"] : ["arrow.right", "arrow.left", "arrow.down", "arrow.up"]
      let s = Segmented(zip(icons, names).map { .init(icon: $0, help: (away ? "To the " : "From the ") + $1) }, index: ends.firstIndex(of: end ?? "RIGHT"), help: "Which way"); s.pick = { v in put { $0.move = l[at].1 + ends[v] } }; out.append(s) }
    if at > 0 {
      let t = Field("", icon: "clock", suffix: "ms", range: 1...10_000, help: "How long it takes"), spring = Pace.isSpring(a.curve); t.value = Field.text((a.time * 1000).rounded())
      func time(_ v: Double) { put { b in let new = v / 1000; if spring, b.time > 0.001 { let p = Self.spring(b), k = CGFloat(b.time / new); b.bezier = [p[0], p[1] * k * k, p[2] * k, p[3]] }; b.time = new } }
      t.commit = { if let v = Double($0) { time(v) } }; t.scrubbed = time
      let c = Dropdown(help: "How it speeds up and slows down"); c.items = Self.curves.map(\.0); c.dividers = [8]; c.index = Self.curves.firstIndex { $0.1 == a.curve } ?? (spring ? 9 : a.curve == "EASE_IN" ? 1 : 0); c.searchAbove = 20
      c.pick = { v in put { b in let name = Self.curves[v].1, own = name == "CUSTOM_CUBIC" || name == "CUSTOM_SPRING", now = b; b.curve = name
        if name.contains("SPRING") { b.bezier = own ? Self.spring(now) : Pace.springs[name] ?? Pace.springs["GENTLE_SPRING"]!; b.time = Pace.rest(b.bezier[0], b.bezier[1], b.bezier[2]) } else { b.bezier = own ? (now.bezier.count == 4 && !Pace.isSpring(now.curve) ? now.bezier : Pace.curves[now.curve] ?? Pace.curves["INOUT_CUBIC"]!) : Pace.curves[name] ?? []; if spring { b.time = 0.3 } } } }
      out.append(Group.pair(t, c))
      if a.curve == "CUSTOM_CUBIC" { let f = Field("", icon: "point.topleft.down.curvedto.point.bottomright.up", numeric: false, help: "The curve as four numbers"), v = a.bezier.count == 4 ? a.bezier : Pace.curves["OUT_CUBIC"]!; f.value = v.map { Field.text(Double($0)) }.joined(separator: ", ")
        f.commit = { [weak self] s in let n = s.split(whereSeparator: { ", ;".contains($0) }).compactMap { Double($0) }; if n.count == 4 { put { $0.bezier = [min(max(n[0], 0), 1), n[1], min(max(n[2], 0), 1), n[3]].map { CGFloat($0) } } } else { NSSound.beep(); self?.show() } }; out.append(f) }
      if a.curve == "CUSTOM_SPRING" { let p = Self.spring(a); func one(_ i: Int, _ cap: String, _ help: String, _ r: ClosedRange<Double>) -> Field { let f = Field(cap, range: r, help: help); f.value = Field.text(Double(p[i])); let set = { (v: Double) in put { b in var q = p; q[i] = CGFloat(v); b.bezier = q; b.time = Pace.rest(q[0], q[1], q[2]) } }; f.commit = { if let v = Double($0) { set(v) } }; f.scrubbed = set; return f }
        out.append(Group.pair(one(1, "K", "Stiffness", 1...5000), one(2, "D", "Damping", 0.5...500))); out.append(Group.pair(one(0, "M", "Mass", 0.1...50), NSView())) }
      out.append(PaceView(Pace(a))) }
    if case .go = a.kind { let k = Toggle("Keep the scroll position", isOn: a.keepsPlace, help: "The next screen is scrolled as far as this one"); k.changed = { v in put { $0.keepsPlace = v } }; out.append(k) }
    return out }
  static func spring(_ a: Link.Action) -> [CGFloat] { let v = a.bezier; if Pace.isSpring(a.curve), v.count >= 3 { return v.count == 4 ? v : Array(v[0..<3]) + [0] }; if case .spring(let m, let k, let c) = Pace(a).curve { return [m, k, c, 0] }; return Pace.springs["GENTLE_SPRING"]! }

  // MARK: Frames
  private func apply(_ n: Node, _ c: PlayChange) { editor.act { g in (try g.scene.changePlay(n, c), [n]) }; editor.fill(editor.canvas.selected) }
  private func frame(_ n: Node, _ t: PlayTraits) {
    let frames = ["FRAME", "SYMBOL", "INSTANCE"].contains(n.p.type ?? "") && !n.isGroup, whole = n === top(n) && !n.insideInstance && !isSet(n)
    if whole, n.p.type != "SYMBOL" || n.parent?.p.type != "FRAME" {
      if let s = t.start { let f = Field("", icon: "flag", numeric: false, help: "Name of this starting point"); f.value = s; f.commit = { [weak self] v in self?.apply(n, .start(v)) }
        add(Group("Starting point", [f, Button("Play from here", icon: "play", .secondary, help: "Play the prototype from this screen") { [weak self] in self?.editor.browser.start(playing: n.index) }], accessory: Button("", icon: "minus", .ghost, help: "Don't start here") { [weak self] in self?.apply(n, .start(nil)) }))
      } else { add(Group("Starting point", [], accessory: Button("", icon: "plus", .ghost, help: "Let a prototype start here") { [weak self] in guard let self else { return }; let k = self.editor.engine.map { g in g.sync { g.scene.flows(self.editor.pageIndex).count } } ?? 0; self.apply(n, .start("Flow \(k + 1)")) })) } }
    var rows: [NSView] = []
    if frames { let d = Dropdown(help: "Which way the contents scroll"); d.items = ["Doesn't scroll", "Scrolls across", "Scrolls down", "Scrolls both ways"]; d.index = min(max(t.scrolls, 0), 3); d.pick = { [weak self] in self?.apply(n, .scrolls($0)) }; rows.append(d) }
    if !whole, n.parent.map({ ["FRAME", "SYMBOL", "INSTANCE"].contains($0.p.type ?? "") && !$0.isGroup && (t.stays == 1 || !$0.arranges || n.p.absolute == true) }) == true { let k = Toggle("Stay in place when scrolling", isOn: t.stays == 1, help: "This layer doesn't move when the frame around it scrolls. It comes in front of the ones that do."); k.changed = { [weak self] in self?.apply(n, .stays($0 ? 1 : 0)) }; rows.append(k)
      // On its own it does nothing: say so where it is switched on.
      if t.stays == 1, let up = n.parent, up !== top(up), let g = editor.engine, g.sync({ g.scene.playTraits(up).scrolls }) == 0 { rows.append(words("Works once the frame right around it, “\(up.p.name ?? "Frame")”, scrolls.")) } }
    if !rows.isEmpty { add(Group("Scrolling", rows)) }
    guard whole else { return }
    let p = Dropdown(help: "Where it opens over another screen"); p.items = ["In the middle", "Top left", "Top", "Top right", "Bottom left", "Bottom", "Bottom right", "Where the link says"]; p.index = min(max(t.place, 0), 7); p.pick = { [weak self] in self?.apply(n, .place($0)) }
    let c = Toggle("Close on a click outside", isOn: t.closesOutside, help: "A click beside it closes it"); c.changed = { [weak self] in self?.apply(n, .closesOutside($0)) }
    let v = Toggle("Colour behind it", isOn: t.veil != nil, help: "Covers the screen below with a colour"); v.changed = { [weak self] in self?.apply(n, .veil($0 ? [0, 0, 0, 0.25] : nil)) }
    var over: [NSView] = [p, c, v]
    if let q = t.veil { let f = ColorField(), now = NSColor(srgbRed: q[0], green: q[1], blue: q[2], alpha: 1); f.set(now, enabled: true); f.alpha.value = Field.text(Double((q[3] * 100).rounded())); func save(_ c: NSColor, _ a: CGFloat) { let s = c.usingColorSpace(.sRGB) ?? c; apply(n, .veil([s.redComponent, s.greenComponent, s.blueComponent, a])) }
      f.pick = { save($0, q[3]) }; f.alpha.commit = { if let x = Double($0) { save(now, CGFloat(min(max(x, 0), 100) / 100)) } }; f.commit = { save($0, $0.alphaComponent) }; over.append(f) }
    add(Group("When opened over a screen", over))
  }
}

/// One link in a list: when, and where to.
final class LinkRow: Control {
  let when: String, to: String, on: Bool, icon: String, run: () -> Void
  init(_ w: String, _ t: String, on: Bool, icon: String, _ f: @escaping () -> Void) { when = w; to = t; self.on = on; self.icon = icon; run = f; super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel(t.isEmpty ? w : "\(w), \(t)") }
  required init?(coder: NSCoder) { nil }
  override var acceptsFirstResponder: Bool { takesFocus }
  private var tone: NSColor { icon == "exclamationmark.triangle" ? UI.danger : UI.dim }
  override func draw(_ r: NSRect) {
    box(on ? UI.tint : pressed ? UI.fieldDown : hovering ? UI.fieldHover : UI.field, on ? UI.accent : hovering ? UI.lineHover : UI.line, focus: focused); let f = NSFont.systemFont(ofSize: 12, weight: .medium), w = min(width(when, f), bounds.width * 0.45)
    if to.isEmpty { symbol(icon, 11, tone)?.paint(in: NSRect(x: 8, y: 0, width: 14, height: bounds.height)); write(when, f, UI.ink, in: NSRect(x: 28, y: 0, width: bounds.width - 36, height: bounds.height)); return }
    write(when, f, UI.ink, in: NSRect(x: 10, y: 0, width: w + 2, height: bounds.height)); symbol(icon, 10, tone)?.paint(in: NSRect(x: w + 16, y: 0, width: 14, height: bounds.height)); write(to, .systemFont(ofSize: 12), UI.dim, in: NSRect(x: w + 36, y: 0, width: max(bounds.width - w - 44, 0), height: bounds.height)) }
  override func mouseDown(with e: NSEvent) { guard isEnabled else { return }; settle(); if press(in: bounds, { pressed = $0 }) { run() } }
  override func keyDown(with e: NSEvent) { if [36, 49].contains(e.keyCode) { run() } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { run(); return true }
}
/// A curve drawn from start to end.
final class PaceView: NSView {
  let pace: Pace; init(_ p: Pace) { pace = p; super.init(frame: .zero) }
  required init?(coder: NSCoder) { nil }
  override var isFlipped: Bool { true }
  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 64) }
  override func draw(_ r: NSRect) {
    UI.field.setFill(); let b = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6); b.fill(); UI.line.setStroke(); b.stroke()
    let q = bounds.insetBy(dx: 12, dy: 10), l = (0...100).map { pace.at(pace.time * Double($0) / 100) }, lo = min(l.min() ?? 0, 0), hi = max(l.max() ?? 1, 1); func y(_ v: CGFloat) -> CGFloat { q.maxY - (v - lo) / (hi - lo) * q.height }
    let one = NSBezierPath(); one.move(to: NSPoint(x: q.minX, y: y(1))); one.line(to: NSPoint(x: q.maxX, y: y(1))); one.setLineDash([2, 3], count: 2, phase: 0); UI.lineHover.setStroke(); one.stroke()
    let p = NSBezierPath(); for (i, v) in l.enumerated() { let s = NSPoint(x: q.minX + q.width * CGFloat(i) / 100, y: y(v)); i == 0 ? p.move(to: s) : p.line(to: s) }; p.lineWidth = 2; p.lineJoinStyle = .round; UI.accent.setStroke(); p.stroke() }
}
