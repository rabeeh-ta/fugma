import AppKit
import FigCodec

/// The settings of one interaction, in the window beside the panel: what starts it, what it does, and how that moves.
extension LinkMode {
  private static let wide: CGFloat = 136
  static let kinds: [(String, String, Link.Kind)] = [("Navigate to", "arrow.right", .go), ("Change to", "diamond", .state), ("Back", "chevron.left", .back), ("Scroll to", "arrow.down", .scroll), ("Open link", "link", .url("")), ("Open overlay", "square.on.square", .over), ("Swap overlay", "square.on.square", .swap), ("Close overlay", "xmark", .close)]
  static func number(_ k: Link.Kind) -> Int { switch k { case .go: return 0; case .state: return 1; case .back: return 2; case .scroll: return 3; case .url: return 4; case .over: return 5; case .swap: return 6; case .close: return 7; case .set, .mode, .when: return 0 } }
  private func row(_ s: String, _ v: NSView) -> Setting { Setting(s, v, wide: Self.wide) }

  /// The settings of what is chosen. With several, what differs is Mixed, and a change goes to each of them and leaves the rest of it alone.
  func window(_ from: NSView) -> Aside {
    var a = Aside(Self.windowKey, picks.count > 1 ? "\(picks.count) interactions" : "Interaction", from: from) { [weak self] in guard let self, let g = editor.engine else { return [] }; return details(live(g), g) + (matchButton().map { [SideLine(), $0] } ?? []) }
    a.more = { [weak self] in weak var me: Button?; let b = Button("", icon: "plus", .ghost, help: "Add action") { [weak self] in if let me { self?.offerAction(me) } }; me = b
      let l = self.flatMap { m in m.editor.engine.map { m.live($0) } } ?? []; b.isEnabled = !l.isEmpty && l.allSatisfy { if case .nowhere? = $0.item.steps.last { return false }; return true }; return b }
    a.closed = { [weak self] in self?.typing = nil; self?.light() }; a.shy = true; return a }
  typealias Live = (node: Node, item: LinkItem)
  /// The plus beside the title: every action there is, and the one that is picked comes last in the list. https://help.figma.com/hc/en-us/articles/15253220891799
  private func offerAction(_ v: NSView) {
    guard let g = editor.engine, case let l = live(g), !l.isEmpty else { return }; let can = kinds(for: l, g)
    MenuList.show(Self.kinds.indices.filter(can.contains).map { v in MenuEntry(Self.kinds[v].0, icon: Self.kinds[v].1) { [weak self] in self?.append(Self.kinds[v].2, g) } }, from: v.bounds, in: v) }
  private func append(_ k: Link.Kind, _ g: Engine) {
    if case .url = k { typing = live(g).first?.item.steps.count; refill(); return }
    change(picks) { [weak self] n, i in guard let self, let i, let a = fresh(k, n, g) else { return [] }; return [.step(i.steps.count, a)] } }
  /// An action of this kind for a layer, with the nearest goal. nil when there is none.
  private func fresh(_ k: Link.Kind, _ n: Node, _ g: Engine) -> Link.Action? {
    switch k {
    case .go, .over, .swap: return screens(n, g).first.map { styled(k, $0) }
    case .state: return g.scene.otherState(n).map { styled(k, $0) }
    case .scroll: return g.scene.scrollGoals(n).first.map { styled(k, $0.index) }
    default: return .init(kind: k) } }
  /// Which of `kinds` these layers can have: a variant is only there for what is part of a component with variants.
  private func kinds(for l: [Live], _ g: Engine) -> [Int] { let some = g.sync { l.allSatisfy { !g.scene.statesNear($0.node).isEmpty } }; return Self.kinds.indices.filter { some || $0 != 1 } }
  /// The chosen links as they are now.
  func live(_ g: Engine) -> [Live] { g.sync { let memory = Scene.LinkMemory(); return picks.compactMap { p in p.node.flatMap { n in g.scene.linkItems(n, memory).first { $0.id == p.id }.map { (node: n, item: $0) } } } } }

  private func details(_ l: [Live], _ g: Engine) -> [NSView] {
    guard let i = l.first?.item else { return [] }; func same<T: Equatable>(_ f: (Link) -> T) -> Bool { l.allSatisfy { f($0.item.link) == f(i.link) } }
    // Triggers from before are there only where a file has them, so that they can be changed to one of today.
    let whens = Self.whens + Self.older.filter { o in l.contains { $0.item.link.event == o.1 } }; func place(_ e: Link.Event) -> Int { whens.firstIndex { $0.1 == e } ?? 0 }
    let kind = place(i.link.event), alike = same { place($0.event) }, when = Dropdown(help: "Trigger"); when.items = whens.map(\.0); when.index = kind; when.isMixed = !alike; when.searchAbove = 20
    let pick = { [weak self] (k: Int) in let e = whens[k].1; guard let self else { return }; change(picks) { _, i in guard let l = i?.link, l.event != e else { return [] }; return [.when(e, wait: l.wait > 0 ? l.wait : 0.8, keys: l.keys.isEmpty ? [13] : l.keys)] } }; when.pick = pick
    // A layer can have most triggers only once.
    let taken = g.sync { l.flatMap { x in g.scene.ownLinks(x.node).filter { o in !l.contains { $0.node === x.node && $0.item.id == o.id } }.map(\.link.event) } }
    when.custom = { whens.enumerated().map { k, w in MenuEntry(w.0, checked: alike && k == kind, enabled: alike && k == kind || !taken.contains { $0.clashes(w.1) } && (l.count < 2 || !w.1.clashes(w.1) || Set(l.map { ObjectIdentifier($0.node) }).count == l.count)) { if !alike || k != kind { pick(k) } } } }
    var out: [NSView] = [row("Trigger", when)]
    if l.contains(where: { $0.item.link.event.video }) { let names = Set(l.map { Self.when($0.item.link) }); out = [row("Trigger", label(names.count == 1 ? names.first! : "Mixed", 11, UI.ink)), words("\(appName) can't change \(l.count == 1 ? "this trigger. It stays" : "all of these triggers. They stay") in the file as \(l.count == 1 ? "it is" : "they are").")] }
    if alike, i.link.event == .wait { let f = Field("", icon: "clock", suffix: "ms", range: 1...600_000, help: "Delay"); f.value = Field.text(i.link.wait * 1000); if !same(\.wait) { f.value = ""; f.isMixed = true }
      let put = { [weak self] (v: Double) in guard let self else { return }; change(picks) { _, _ in [.when(.wait, wait: v / 1000, keys: [])] } }; f.commit = { if let v = Double($0) { put(v) } }; f.scrubbed = put
      f.each = { [weak self] g in guard let self else { return }; change(picks) { _, i in guard let w = i?.link.wait else { return [] }; return [.when(.wait, wait: g(w * 1000) / 1000, keys: [])] } }; out.append(row("Delay", f)) }
    if alike, i.link.event == .key { out.append(row("Key", keys(i.link, mixed: !same(Self.keyName)))) }
    guard l.allSatisfy({ $0.item.steps.count == i.steps.count }) else { return out + [SideLine(), row("Action", label("Mixed", 11))] + ends(l, g) + [words("These interactions have different actions. Choose fewer of them to change what they do.")] }
    for k in i.steps.indices { out.append(SideLine()); out += step(l, k, g) }
    if typing == i.steps.count { out += [SideLine(), row("Action", { let d = Dropdown(help: "Action"); d.items = [Self.kinds[4].0]; d.icon = Self.kinds[4].1; return d }()), address(typing!)] }
    return out + older(l, g) }

  /// Where interactions with different actions lead. Each keeps what it does there.
  private func ends(_ l: [Live], _ g: Engine) -> [NSView] {
    func end(_ i: LinkItem) -> Int? { guard let a = i.goals.first, [0, 5, 6].contains(Self.number(a.kind)) else { return nil }; return a.target }
    let now = l.map { end($0.item) }; guard now.allSatisfy({ $0 != nil }), let n = l.first?.node else { return [] }; let near = screens(n, g, own: Set(l.map { ObjectIdentifier(top($0.node)) }).count > 1), d = Dropdown(help: "The frame to go to")
    d.items = near.map(g.scene.title); d.index = now[0].flatMap { near.firstIndex(of: $0) } ?? 0; d.isMixed = Set(now).count > 1
    d.pick = { [weak self] v in guard let self, near.indices.contains(v) else { return }; change(picks) { _, i in guard let i, let t = end(i) else { return [] }; return i.steps(to: t).compactMap { k in guard case .does(var a) = i.steps[k] else { return nil }; a.target = near[v]; return .step(k, a) } } }
    return [row("Destination", d)] }
  private func step(_ l: [Live], _ k: Int, _ g: Engine) -> [NSView] {
    let n = l[0].node, i = l[0].item, all = l.map { x -> Link.Action? in if case .does(let a) = x.item.steps[k] { return a }; return nil }; var rows: [NSView] = []
    // With several, each has a line of its own, can be moved, folded, and can go on its own.
    if i.steps.count > 1 { let h = head(l, k, g); rows.append(h); if !h.open { return rows } }
    if l.contains(where: { if case .other = $0.item.steps[k] { return true }; return false }) { let names = Set(l.map { Self.title($0.item.steps[k]) }); if i.steps.count == 1 { rows.append(row("Action", label(names.count == 1 ? names.first! : "Mixed", 11, UI.ink))) }
      if l.count == 1, let a = i.played[k] { rows += told(a, g) }
      return rows + [words(l.count == 1 ? "Fugma can't change this action. It stays in the file as it is." : "Fugma can't change all of these actions. They stay in the file as they are.")] }
    let a = all.lazy.compactMap { $0 }.first ?? Link.Action(kind: .go), nowhere = all.allSatisfy { $0 == nil }, numbers = Set(all.map { Self.number($0?.kind ?? .go) }), alike = numbers.count == 1
    func put(_ f: @escaping (inout Link.Action) -> Void) { change(picks) { _, i in guard let i, i.steps.indices.contains(k) else { return [] }; var b = Link.Action(kind: .go); if case .does(let x) = i.steps[k] { b = x }; f(&b); return [.step(k, b)] }; var b = a; f(&b); remember(b) }
    let one = Set(l.map { ObjectIdentifier(top($0.node)) }).count == 1, near = screens(n, g, own: !one), sets = g.sync { g.scene.stateSets(n) }, shared = l.count == 1 ? nil : g.sync { l.map { Set(g.scene.statesNear($0.node)) } }, states = sets.flatMap(\.states).filter { s in shared?.allSatisfy { $0.contains(s) } ?? true }, other = g.sync { g.scene.otherState(n) }.flatMap { states.contains($0) ? $0 : nil } ?? states.first
    let goals = l.count == 1 ? g.sync { g.scene.scrollGoals(n) } : [], can = self.kinds(for: l, g)
    let kinds = Dropdown(help: "Action"); kinds.items = Self.kinds.map(\.0); kinds.index = typing == k ? 4 : Self.number(a.kind); kinds.isMixed = !alike && typing != k; if alike || typing == k { kinds.icon = Self.kinds[kinds.index].1 }; kinds.searchAbove = 20
    let pick: (Int) -> Void = { [weak self, weak kinds] v in guard let self, let kinds else { return }; let kind = Self.kinds[v].2; typing = nil
      switch kind {
      case .go, .over, .swap: put { let keep = $0.target.flatMap { near.contains($0) ? $0 : nil }; $0 = self.with($0, kind, keep ?? near.first) }
      case .state: put { $0 = self.with($0, kind, other); if !["SMART_ANIMATE", "DISSOLVE", "INSTANT_TRANSITION"].contains($0.move) { $0.move = "SMART_ANIMATE" } }
      case .scroll: if alike, case .scroll = a.kind {} else if goals.isEmpty { editor.say(Refusal("There is no layer on this screen to scroll to")); show() } else { put { $0 = self.styled(.scroll, goals[0].index) } }
      case .url: if alike, case .url = a.kind {} else { typing = k; refill() }
      default: put { $0 = Link.Action(kind: kind) } } }
    kinds.custom = { [weak kinds] in Self.kinds.enumerated().filter { can.contains($0.offset) || $0.offset == kinds?.index }.map { v, x in MenuEntry(x.0, icon: x.1, checked: alike && v == kinds?.index) { if !alike || v != kinds?.index { pick(v) } } } }; kinds.pick = pick; rows.append(row("Action", kinds)); if typing == k { return rows + [address(k)] }
    let screens = numbers.isSubset(of: [0, 5, 6]), aims = Set(all.map { $0?.target }); var over: Node?
    if screens || alike { switch a.kind {
    case .go, .over, .swap, .state:
      // Navigate to can lead to a whole section too, one that none of the layers is in.
      let rooms = !alike || Self.number(a.kind) != 0 ? [] : l.dropFirst().reduce(sections(for: n)) { o, x in let m = sections(for: x.node); return o.filter { s in m.contains { $0 === s } } }.map(\.index)
      let isState: Bool = { if case .state = a.kind { return true }; return false }(), l = isState ? states : near + rooms, d = Dropdown(help: isState ? "The variant to change to" : "The frame to go to"); let known = a.target.flatMap { l.firstIndex(of: $0) }
      var names = l.map { isState ? Self.short(g.scene.title($0)) : g.scene.title($0) }; let extra = known == nil ? [nowhere ? "Choose a frame" : a.target.map { g.scene.title($0) } ?? "None"] : []; names = extra + names; d.items = names; d.index = known ?? 0; d.isMixed = aims.count > 1
      d.pick = { v in let i = v - extra.count; if l.indices.contains(i) { put { $0.target = l[i] } } }
      if !isState, !rooms.isEmpty { func entry(_ i: Int) -> MenuEntry { MenuEntry(g.scene.title(i), checked: aims == [i]) { if aims != [i] { put { $0.target = i } } } }; d.custom = { near.map(entry) + [.header("Sections")] + rooms.map(entry) } }
      // Several components around it have states: each under its own name, the nearest first.
      if isState, sets.count > 1 { d.custom = { sets.flatMap { s in [MenuEntry.header(g.scene.title(s.set))] + s.states.filter(l.contains).map { v in MenuEntry(Self.short(g.scene.title(v)), checked: aims == [v]) { if aims != [v] { put { $0.target = v } } } } } } }
      // Two of them often have a state with the same name.
      if isState, sets.count > 1, let v = known, l.filter({ Self.short(g.scene.title($0)) == names[v] }).count > 1, let q = sets.first(where: { $0.states.contains(l[v]) }) { d.items[v] = "\(names[v]) (\(g.scene.title(q.set)))" }
      rows.append(row(isState ? "Variant" : !alike || Self.number(a.kind) == 0 ? "Destination" : "Overlay", d)); if alike, aims.count == 1, Self.number(a.kind) == 5 { over = tops().first { $0.index == a.target } }
    case .scroll where l.count == 1 && !goals.isEmpty:
      // The direct children of the frames that scroll around it.
      let d = Dropdown(help: "The layer to scroll to"), known = goals.firstIndex { $0.index == a.target }, extra = known == nil ? [a.target.map { g.scene.title($0) } ?? "None"] : []; d.items = extra + goals.map { $0.p.name ?? "" }; d.index = known ?? 0; d.searchAbove = 20
      d.pick = { v in let i = v - extra.count; if goals.indices.contains(i) { put { $0.target = goals[i].index } } }; rows.append(row("Layer", d))
    case .scroll: let t = label(aims.count > 1 ? "Mixed" : a.target.map { g.scene.title($0) } ?? "", 11, UI.ink); t.lineBreakMode = .byTruncatingTail; rows.append(row("Layer", t))
    case .url(let u): let f = Field("", numeric: false, help: "Web address"); f.value = u; if Set(all.map { "\($0?.kind ?? .go)" }).count > 1 { f.value = ""; f.isMixed = true }; f.commit = { [weak self] t in if t.trimmingCharacters(in: .whitespaces).isEmpty { self?.show() } else { put { $0.kind = .url(Self.whole(t)) } } }; rows.append(row("Link", f))
    default: break } }
    if l.contains(where: { $0.item.link.lost == .gone }), all.contains(where: { $0 == nil }) { rows.append(words(l.count == 1 ? "The frame this led to isn't in this file. Choose another one." : "Some of them led to a frame that isn't in this file. Choose another one.")) }
    if let over { rows.append(SideLine()); rows += overlay(over, g) }
    guard !all.contains(where: { $0 == nil }), numbers.isDisjoint(with: [2, 4, 7]), screens || alike else { return rows }
    return rows + [SideLine()] + how(all.compactMap { $0 }, put) + (alike ? resets(all.compactMap { $0 }, g, put) : []) }

  /// Where the frame stands that opens over another, and what is behind it. It is kept in that frame.
  func overlay(_ n: Node, _ g: Engine) -> [NSView] {
    let t = g.sync { g.scene.playTraits(n) }, p = Dropdown(help: "Where the overlay opens"); p.items = ["Centered", "Top left", "Top center", "Top right", "Bottom left", "Bottom center", "Bottom right", "Manual"]; p.index = min(max(t.place, 0), 7); p.pick = { [weak self] in self?.apply(n, .place($0)) }
    let c = Toggle("Close when clicking outside", isOn: t.closesOutside), v = Toggle("Add background behind overlay", isOn: t.veil != nil, help: "Covers the frame below with a color"); c.changed = { [weak self] in self?.apply(n, .closesOutside($0)) }; v.changed = { [weak self] in self?.apply(n, .veil($0 ? [0, 0, 0, 0.25] : nil)) }
    guard let q = t.veil else { return [row("Position", p), c, v] }
    let f = ColorField(), now = NSColor(srgbRed: q[0], green: q[1], blue: q[2], alpha: 1); f.set(now, enabled: true); f.alpha.value = Field.text(Double((q[3] * 100).rounded())); func save(_ c: NSColor, _ a: CGFloat) { let s = c.usingColorSpace(.sRGB) ?? c; apply(n, .veil([s.redComponent, s.greenComponent, s.blueComponent, a])) }
    f.pick = { save($0, q[3]) }; f.alpha.commit = { if let x = Double($0) { save(now, CGFloat(min(max(x, 0), 100) / 100)) } }; f.commit = { save($0, $0.alphaComponent) }; return [row("Position", p), c, v, f] }

  static func whole(_ t: String) -> String { let t = t.trimmingCharacters(in: .whitespacesAndNewlines); return t.contains(":") ? t : "https://" + t }
  /// The field for the address of an action that becomes a link. It counts once something is typed.
  private func address(_ k: Int) -> NSView {
    let f = Field("", numeric: false, help: "Web address"); f.placeholder = "example.com"; Self.type(in: f)
    f.commit = { [weak self] t in guard let self, typing == k else { return }; typing = nil; if t.trimmingCharacters(in: .whitespaces).isEmpty { refill() } else { change(picks) { _, _ in [.step(k, .init(kind: .url(Self.whole(t))))] } } }; return row("Link", f) }

  // MARK: How it moves
  static let styles: [(String, String)] = [("Instant", "INSTANT_TRANSITION"), ("Dissolve", "DISSOLVE"), ("Smart animate", "SMART_ANIMATE"), ("Move in", "MOVE_FROM_"), ("Move out", "MOVE_OUT_TO_"), ("Push", "PUSH_FROM_"), ("Slide in", "SLIDE_FROM_"), ("Slide out", "SLIDE_OUT_TO_")]
  static let curves: [(String, String)] = [("Linear", "LINEAR"), ("Ease in", "IN_CUBIC"), ("Ease out", "OUT_CUBIC"), ("Ease in and out", "INOUT_CUBIC"), ("Ease in back", "IN_BACK_CUBIC"), ("Ease out back", "OUT_BACK_CUBIC"), ("Ease in and out back", "INOUT_BACK_CUBIC"), ("Custom bezier", "CUSTOM_CUBIC"), ("", ""),
    ("Gentle", "GENTLE_SPRING"), ("Quick", "SPRING_PRESET_ONE"), ("Bouncy", "SPRING_PRESET_TWO"), ("Slow", "SPRING_PRESET_THREE"), ("Custom spring", "CUSTOM_SPRING")]
  /// Where several differ, only what they share can be told, and what is chosen counts for each.
  private func how(_ all: [Link.Action], _ put: @escaping (@escaping (inout Link.Action) -> Void) -> Void) -> [NSView] {
    let a = all[0]; func same<T: Equatable>(_ f: (Link.Action) -> T) -> Bool { all.allSatisfy { f($0) == f(a) } }
    var l = Self.styles; switch a.kind { case .state: l = Array(l.prefix(3)); case .over where !all.contains { PlayMotion.smart.contains($0.move) }: l.remove(at: 2)     // nothing in it can match: https://help.figma.com/hc/en-us/articles/360039818874
     case .scroll: l = [l[0], ("Animate", "SCROLL_ANIMATE")]; default: break }
    let ends = ["LEFT", "RIGHT", "TOP", "BOTTOM"], end = ends.first { a.move.hasSuffix("_" + $0) }
    func style(_ a: Link.Action) -> Int { let move = a.move == "FADE" ? "DISSOLVE" : a.move == "MAGIC_MOVE" ? "SMART_ANIMATE" : a.move; return l.firstIndex { move == $0.1 || $0.1.hasSuffix("_") && move.hasPrefix($0.1) && !($0.1 == "MOVE_FROM_" && move.hasPrefix("MOVE_OUT")) } ?? 0 }; let at = style(a)
    let d = Dropdown(help: "Animation"); d.items = l.map(\.0); d.index = at; d.isMixed = !same(style); var out: [NSView] = [row("Animation", d)]
    d.pick = { v in put { $0.move = l[v].1.hasSuffix("_") ? l[v].1 + (end ?? "RIGHT") : l[v].1; if $0.move != "INSTANT_TRANSITION", $0.time < 0.02 { $0.time = 0.3; if $0.bezier.isEmpty { $0.bezier = Pace.curves[$0.curve] ?? Pace.springs[$0.curve] ?? [] } } } }
    guard at > 0, !d.isMixed else { return out }
    if l[at].1.hasSuffix("_") { // The arrows say which way it moves, the format which side it comes from or goes to.
      let away = l[at].1.hasSuffix("OUT_TO_"), order = away ? ["LEFT", "RIGHT", "BOTTOM", "TOP"] : ["RIGHT", "LEFT", "TOP", "BOTTOM"]
      let s = Segmented([.init(icon: "arrow.left", help: "Left"), .init(icon: "arrow.right", help: "Right"), .init(icon: "arrow.down", help: "Down"), .init(icon: "arrow.up", help: "Up")], index: same(\.move) ? order.firstIndex(of: end ?? "RIGHT") : nil, help: "Direction"); s.pick = { v in put { $0.move = l[at].1 + order[v] } }; out.append(row("Direction", s)) }
    let t = Field("", icon: "clock", suffix: "ms", range: 1...10_000, help: "Duration"), spring = Pace.isSpring(a.curve); t.value = Field.text((a.time * 1000).rounded()); if !same({ ($0.time * 1000).rounded() }) { t.value = ""; t.isMixed = true }
    func time(_ v: Double) { put { b in let new = v / 1000; if Pace.isSpring(b.curve), b.time > 0.001 { let p = Self.spring(b), k = CGFloat(b.time / new); b.bezier = [p[0], p[1] * k * k, p[2] * k, p[3]] }; b.time = new } }
    t.commit = { if let v = Double($0) { time(v) } }; t.scrubbed = time
    t.each = { g in put { b in let new = g((b.time * 1000).rounded()) / 1000; if Pace.isSpring(b.curve), b.time > 0.001 { let p = Self.spring(b), k = CGFloat(b.time / new); b.bezier = [p[0], p[1] * k * k, p[2] * k, p[3]] }; b.time = new } }
    let c = Dropdown(help: "Curve"); c.items = Self.curves.map(\.0); c.dividers = [8]; c.index = Self.curves.firstIndex { $0.1 == a.curve } ?? (spring ? 9 : a.curve == "EASE_IN" ? 1 : 2); c.isMixed = !same(\.curve); c.searchAbove = 20
    c.pick = { v in put { b in let name = Self.curves[v].1, own = name == "CUSTOM_CUBIC" || name == "CUSTOM_SPRING", now = b; b.curve = name
      if name.contains("SPRING") { b.bezier = own ? Self.spring(now) : Pace.springs[name] ?? Pace.springs["GENTLE_SPRING"]!; b.time = Pace.rest(b.bezier[0], b.bezier[1], b.bezier[2]) } else { b.bezier = own ? (now.bezier.count == 4 && !Pace.isSpring(now.curve) ? now.bezier : Pace.curves[now.curve] ?? Pace.curves["INOUT_CUBIC"]!) : Pace.curves[name] ?? []; if Pace.isSpring(now.curve) { b.time = 0.3 } } } }
    out += [row("Curve", c), row("Duration", t)]; guard same(\.curve), same(\.bezier), same(\.time), same(\.move) else { return out }
    if a.curve == "CUSTOM_CUBIC" { let f = Field("", numeric: false, help: "The curve as four numbers"), v = a.bezier.count == 4 ? a.bezier : Pace.curves["OUT_CUBIC"]!, g = CurveBox(v); func told(_ v: [CGFloat]) -> String { v.map { Field.text((Double($0) * 100).rounded() / 100) }.joined(separator: ", ") }; f.value = told(v)
      g.moved = { [weak f] in f?.value = told($0) }; g.done = { n in put { $0.bezier = n } }
      f.commit = { [weak self] s in let n = s.split(whereSeparator: { ", ;".contains($0) }).compactMap { Double($0) }; if n.count == 4 { put { $0.bezier = [min(max(n[0], 0), 1), n[1], min(max(n[2], 0), 1), n[3]].map { CGFloat($0) } } } else { NSSound.beep(); self?.show() } }; out += [g, row("Bezier", f)] }
    if a.curve == "CUSTOM_SPRING" { let p = Self.spring(a); var fields: [Int: Field] = [:]; func one(_ i: Int, _ name: String, _ r: ClosedRange<Double>) -> Setting { let f = Field("", range: r, help: name); fields[i] = f; f.value = Field.text(Double(p[i])); let set = { (v: Double) in put { b in var q = p; q[i] = CGFloat(v); b.bezier = q; b.time = Pace.rest(q[0], q[1], q[2]) } }; f.commit = { if let v = Double($0) { set(v) } }; f.scrubbed = set; return row(name, f) }
      let g = SpringBox(p); out += [g, one(1, "Stiffness", 1...5000), one(2, "Damping", 0.5...500), one(0, "Mass", 0.1...50)]; let shown = fields; g.moved = { v in for (i, f) in shown { f.value = Field.text(Double(v[i])) } }; g.done = { v in put { b in b.bezier = v; b.time = Pace.rest(v[0], v[1], v[2]) } } }
    out.append(MoveSample(a)); return out }
  static func spring(_ a: Link.Action) -> [CGFloat] { let v = a.bezier; if Pace.isSpring(a.curve), v.count >= 3 { return v.count == 4 ? v : Array(v[0..<3]) + [0] }; if case .spring(let m, let k, let c) = Pace(a).curve { return [m, k, c, 0] }; return Pace.springs["GENTLE_SPRING"]! }
}

/// A curve of one's own in its square, with the two points that pull it.
final class CurveBox: Control {
  private var v: [CGFloat], held: Int?; private var over: Int? { didSet { if over != oldValue { needsDisplay = true } } }
  var moved: ([CGFloat]) -> Void = { _ in }, done: ([CGFloat]) -> Void = { _ in }
  init(_ v: [CGFloat]) { self.v = v; super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.image); setAccessibilityLabel("Curve") }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 184) }
  private var square: NSRect { NSRect(x: ((bounds.width - 100) / 2).rounded(), y: ((bounds.height - 100) / 2).rounded(), width: 100, height: 100) }
  private func spot(_ x: CGFloat, _ y: CGFloat) -> NSPoint { let q = square; return NSPoint(x: q.minX + x * q.width, y: isFlipped ? q.maxY - y * q.height : q.minY + y * q.height) }
  private func line(_ l: [NSPoint], _ c: NSColor, _ w: CGFloat = 1, dash: Bool = false) { let p = NSBezierPath(); p.move(to: l[0]); l.dropFirst().forEach { p.line(to: $0) }; p.lineWidth = w; if dash { p.setLineDash([6, 4], count: 2, phase: 0) }; c.setStroke(); p.stroke() }
  override func draw(_ r: NSRect) {
    let b = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: UI.radius, yRadius: UI.radius); UI.line.setStroke(); b.stroke(); let a = spot(0, 0), d = spot(1, 1), m = spot(v[0], v[1]), n = spot(v[2], v[3])
    line([spot(0, 1), a, spot(1, 0)], UI.faint); line([spot(0, 1), d, spot(1, 0)], UI.faint, dash: true); line([a, d], UI.faint); line([a, m], UI.ink); line([d, n], UI.ink)
    let c = NSBezierPath(); c.move(to: a); c.curve(to: d, controlPoint1: m, controlPoint2: n); c.lineWidth = 1.5; UI.ink.setStroke(); c.stroke()
    func dot(_ p: NSPoint, _ s: CGFloat, _ c: NSColor) { c.setFill(); NSBezierPath(ovalIn: NSRect(x: p.x - s, y: p.y - s, width: s * 2, height: s * 2)).fill() }; dot(a, 2, UI.ink); dot(d, 2, UI.ink); for (i, p) in [m, n].enumerated() { dot(p, held == i || over == i ? 5 : 4, held == i || over == i ? UI.brand : UI.ink) } }
  private func hit(_ e: NSEvent) -> Int? { let p = convert(e.locationInWindow, from: nil), l = [spot(v[0], v[1]), spot(v[2], v[3])].map { hypot($0.x - p.x, $0.y - p.y) }; let i = l[0] <= l[1] ? 0 : 1; return l[i] < 14 ? i : nil }
  override func updateTrackingAreas() { super.updateTrackingAreas(); addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeInActiveApp], owner: self)) }
  override func mouseMoved(with e: NSEvent) { over = hit(e) }
  override func mouseExited(with e: NSEvent) { super.mouseExited(with: e); over = nil }
  /// An end point puts its handle back on itself. https://help.figma.com/hc/en-us/articles/360051748654
  private func end(_ e: NSEvent) -> Int? { let p = convert(e.locationInWindow, from: nil); return [spot(0, 0), spot(1, 1)].firstIndex { hypot($0.x - p.x, $0.y - p.y) < 8 } }
  override func mouseDown(with e: NSEvent) { guard isEnabled else { return }; settle(); let near = hit(e), b = end(e); if let b, near == nil || v[b * 2] != CGFloat(b) || v[b * 2 + 1] != CGFloat(b), near != b || hypot(v[b * 2] - CGFloat(b), v[b * 2 + 1] - CGFloat(b)) > 0.08 { v[b * 2] = CGFloat(b); v[b * 2 + 1] = CGFloat(b); needsDisplay = true; moved(v); done(v); return }; held = near; needsDisplay = true }
  override func mouseDragged(with e: NSEvent) {
    guard let i = held else { return }; let p = convert(e.locationInWindow, from: nil), q = square, x = min(max((p.x - q.minX) / q.width, 0), 1), y = min(max((isFlipped ? q.maxY - p.y : p.y - q.minY) / q.height, -0.38), 1.38); v[i * 2] = (x * 100).rounded() / 100; v[i * 2 + 1] = (y * 100).rounded() / 100; needsDisplay = true; moved(v) }
  override func mouseUp(with e: NSEvent) { guard held != nil else { return }; held = nil; needsDisplay = true; done(v) }
}

/// How far a spring has gone, over its time.
/// Dragged across it swings less or more, up and down it is stiffer or softer.
final class SpringBox: Control {
  private var v: [CGFloat], from: (at: NSPoint, v: [CGFloat])?; var moved: ([CGFloat]) -> Void = { _ in }, done: ([CGFloat]) -> Void = { _ in }
  private var pace: Pace { Pace(.spring(mass: v[0], stiffness: v[1], damping: v[2]), max(Pace.rest(v[0], v[1], v[2]), 0.01)) }
  init(_ p: [CGFloat]) { v = p; super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.image); setAccessibilityLabel("Spring") }
  override func mouseDown(with e: NSEvent) { guard isEnabled else { return }; settle(); from = (e.locationInWindow, v) }
  override func mouseDragged(with e: NSEvent) { guard let f = from else { return }; let p = e.locationInWindow; v[2] = (min(max(f.v[2] * exp((p.x - f.at.x) / 80), 0.5), 500) * 10).rounded() / 10; v[1] = min(max(f.v[1] * exp((p.y - f.at.y) / 80), 1), 5000).rounded(); needsDisplay = true; moved(v) }
  override func mouseUp(with e: NSEvent) { guard let f = from else { return }; from = nil; if f.v != v { done(v) } }
  required init?(coder: NSCoder) { nil }
  override var isFlipped: Bool { true }
  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 112) }
  override func draw(_ r: NSRect) {
    let b = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: UI.radius, yRadius: UI.radius); UI.line.setStroke(); b.stroke(); let q = bounds.insetBy(dx: 8, dy: 8), n = 160, l = (0...n).map { pace.at(pace.time * Double($0) / Double(n)) }, k = min(q.height / 2, q.height / 2 / max((l.max() ?? 1) - 1, 0.01)); func y(_ v: CGFloat) -> CGFloat { q.midY + (1 - v) * k }
    UI.faint.setFill(); NSRect(x: q.minX, y: y(1), width: q.width, height: 1).fill(); let p = NSBezierPath(); for (i, v) in l.enumerated() { let s = NSPoint(x: q.minX + q.width * CGFloat(i) / CGFloat(n), y: y(v) + 0.5); i == 0 ? p.move(to: s) : p.line(to: s) }; p.lineWidth = 1.5; p.lineJoinStyle = .round; UI.ink.setStroke(); p.stroke() }
}

/// Two small screens that move as the interaction will: once when it is shown or changed, and again under the pointer.
final class MoveSample: NSView {
  private let how: Link.Action, old = CALayer(), new = CALayer(), bar = CALayer()
  init(_ a: Link.Action) { how = a; super.init(frame: .zero); wantsLayer = true; layer?.masksToBounds = true; layer?.cornerRadius = UI.radius; for l in [old, new] { l.borderWidth = 1; l.cornerRadius = 2; l.masksToBounds = true; layer?.addSublayer(l) }; new.addSublayer(bar); setAccessibilityElement(false); toolTip = "Preview" }
  required init?(coder: NSCoder) { nil }
  override var isFlipped: Bool { true }
  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 96) }
  private var smart: Bool { ["SMART_ANIMATE", "MAGIC_MOVE"].contains(how.move) }
  override func layout() { super.layout(); lay() }
  override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); lay() }
  private func lay() {
    CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }; let a = effectiveAppearance, s: CGFloat = smart ? 36 : 60, q = CGRect(x: (bounds.width - 54) / 2, y: (bounds.height - s) / 2, width: smart ? s : 54, height: s)
    layer?.backgroundColor = a.resolve(UI.field).cgColor; old.frame = q; new.frame = smart ? q.offsetBy(dx: 40, dy: 0) : q; old.isHidden = smart; for l in [old, new] { l.borderColor = a.resolve(UI.ink).cgColor }; old.backgroundColor = a.resolve(UI.track).cgColor; new.backgroundColor = a.resolve(smart ? UI.brand : UI.popover).cgColor; bar.frame = smart ? .zero : CGRect(x: 0, y: 0, width: q.width, height: 8); bar.backgroundColor = a.resolve(UI.brand).cgColor }
  override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window != nil { DispatchQueue.main.async { [weak self] in self?.play() } } }
  override func updateTrackingAreas() { super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp], owner: self)) }
  override func mouseEntered(with e: NSEvent) { play() }
  private func play() {
    guard !UI.calm, window != nil, bounds.width > 0 else { return }; let pace = Pace(how), n = 48, l = (0...n).map { pace.at(pace.time * Double($0) / Double(n)) }, m = how.move, w = new.frame.width, h = new.frame.height
    let side: CGVector = m.hasSuffix("LEFT") ? .init(dx: -w, dy: 0) : m.hasSuffix("RIGHT") ? .init(dx: w, dy: 0) : m.hasSuffix("TOP") ? .init(dx: 0, dy: -h) : .init(dx: 0, dy: h), away = m.contains("OUT_TO"); layer?.sublayers?.forEach { $0.removeAllAnimations() }; new.zPosition = away ? 0 : 1; old.zPosition = away ? 1 : 0
    func go(_ x: CALayer, _ f: @escaping (CGFloat) -> (CGFloat, CGFloat)) { let k = CAKeyframeAnimation(keyPath: "transform"); k.values = l.map { let p = f($0); return NSValue(caTransform3D: CATransform3DMakeTranslation(p.0, p.1, 0)) }; k.duration = max(pace.time, 0.01); k.beginTime = CACurrentMediaTime() + 0.25; k.fillMode = .backwards; x.add(k, forKey: "go") }
    func fade(_ x: CALayer, _ f: @escaping (CGFloat) -> CGFloat) { let k = CAKeyframeAnimation(keyPath: "opacity"); k.values = l.map { min(max(f($0), 0), 1) }; k.duration = max(pace.time, 0.01); k.beginTime = CACurrentMediaTime() + 0.25; k.fillMode = .backwards; x.add(k, forKey: "fade") }
    switch m {
    case _ where smart: go(new) { (($0 - 1) * 80, 0) }
    case "DISSOLVE", "FADE": fade(new) { $0 }
    case _ where away: go(old) { (side.dx * $0, side.dy * $0) }; fade(old) { $0 < 0.98 ? 1 : 0 }; if m.hasPrefix("SLIDE") { go(new) { (-side.dx * 0.3 * (1 - $0), -side.dy * 0.3 * (1 - $0)) }; fade(new) { $0 } }
    default: go(new) { (side.dx * (1 - $0), side.dy * (1 - $0)) }; if m.hasPrefix("PUSH") || m.hasPrefix("SCROLL") { go(old) { (-side.dx * $0, -side.dy * $0) } } else if m.hasPrefix("SLIDE") { go(old) { (-side.dx * 0.3 * $0, -side.dy * 0.3 * $0) }; fade(old) { 1 - $0 } } } }
}
