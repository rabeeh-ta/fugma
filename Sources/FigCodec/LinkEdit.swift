import CoreGraphics
import Foundation

/// A link of a layer, as the prototype panel shows it.
public struct LinkItem {
  /// How the file tells links apart.
  public let id: Data
  /// When it happens. Its `actions` are only those that can be played, see `steps`.
  public let link: Link
  /// Everything it does, in the file's order.
  public let steps: [Step]
  public enum Step { case does(Link.Action), nowhere
    /// Something Fugma can't show, such as setting a variable, by the name Figma has for it. It stays in the file as it is.
    case other(String) }
  /// The same steps, still encoded.
  public let raw: [Data]
  /// What steps do that Fugma can play but not change, by their place in the list.
  public var played: [Int: Link.Action] = [:]
}
/// One change to the links of a layer.
public enum LinkChange {
  case add(Link.Action), remove, when(Link.Event, wait: Double, keys: [Int])
  /// What a step does. One past the last adds a step.
  case step(Int, Link.Action), removeStep(Int)
  /// `to`: before which step of the list as it is now. One past the last puts it at the end.
  case moveStep(Int, to: Int)
  /// For tests: more steps, as they are.
  case plant([Data])
  /// For tests: another field, as it is.
  case raw(String, Data)
  /// These keys of the keyboard, pressed together.
  case keys([Int])
  /// An older one gets what links have now, see `LinkResets.swift`.
  case update
  /// For tests: as links were written before 24 May 2023.
  case age(keeps: Bool)
  /// For tests: layers that match move by themselves while the rest slides. Fugma shows it, and never writes it: no file to see how.
  case matching
  /// All that a copied one does. `here`: it comes from this file, so what it leads to is there.
  case paste(CopiedLink, here: Bool)
}
/// How a frame scrolls, how a layer behaves in one that does, and how a screen opens over another.
public struct PlayTraits {
  /// 1 across, 2 down, 3 both.
  public var scrolls = 0
  /// 1 stays in place, 2 stops at the top.
  public var stays = 0
  /// Where it opens: 0 centre, 1 to 6 top left, top, top right, bottom left, bottom, bottom right, 7 where the link says.
  public var place = 0
  public var closesOutside = false, veil: [CGFloat]?, start: String?
}
public enum PlayChange { case scrolls(Int), stays(Int), place(Int), closesOutside(Bool), veil([CGFloat]?)
  /// nil takes the starting point away.
  case start(String?) }

extension Scene {
  func word(_ type: String, _ name: String) throws -> Data {
    guard let i = doc.schema.index[type], let f = doc.schema.defs[i].fields.first(where: { $0.name == name }) else { throw FigError.badSchema(name) }
    return encoded(f.id) }
  private func known(_ type: String, _ ch: [String: Data?]) -> [String: Data?] { ch.filter { (try? fieldID(type, $0.key)) != nil } }
  private func made(_ type: String, _ f: [String: Data]) throws -> Data { try rewrite(type, Data([0]), f.mapValues { .some($0) }) }
  func linkID(_ d: Data) throws -> Data? { try fields("PrototypeInteraction", d)["id"] }

  // MARK: Reading
  /// All links of a layer, also those that lead nowhere yet. `memory` can be shared while nothing changes.
  public func linkItems(_ n: Node, _ memory: LinkMemory = LinkMemory()) -> [LinkItem] {
    let l = (try? rawLinks(n, memory, { try self.key($0.index) })) ?? []
    return l.compactMap { r in guard let id = r.id, let l = try? link(r.f, empty: true), let acts = try? items("PrototypeAction", r.f["actions"]) else { return nil }
      return LinkItem(id: id, link: l, steps: acts.map { d in guard let f = try? fields("PrototypeAction", d) else { return .other("Unknown") }; if var a = try? action(f) { a.older = l.older; return .does(a) }
        return f["connectionType"].map { d in ["INTERNAL_NODE", "NONE"].contains { (try? word("ConnectionType", $0)) == d } } ?? true ? .nowhere : .other(deed(f)) }, raw: acts, played: Dictionary(uniqueKeysWithValues: acts.enumerated().compactMap { k, d in (try? fields("PrototypeAction", d)).flatMap { f in (try? played(f)) ?? nil }.map { (k, $0) } })) } }
  /// The states a layer can switch to: those of the copy it is part of, or its neighbours in a set of components.
  public func statesNear(_ n: Node) -> [Int] { stateSets(n).flatMap(\.states) }
  /// Every screen of a page, also those in sections.
  public func screens(_ page: Int) -> [Int] { var out: [Int] = []; func look(_ i: Int, _ deep: Int) { for k in inside(i) { switch kind(k) { case "FRAME" where (try? isSet(k)) != true, "SYMBOL", "INSTANCE": out.append(k); case "SECTION" where deep < 4: look(k, deep + 1); default: break } } }; look(page, 0); return out }
  public func playTraits(_ n: Node) -> PlayTraits {
    var t = PlayTraits(); guard let f = try? merged(n), let own = try? own(n.index) else { return t }
    func number(_ f: [String: Data], _ k: String) -> Int { f[k].flatMap { d in try? read(d) { try $0.varuint() } } ?? 0 }
    t.scrolls = number(f, "scrollDirection"); t.stays = number(f, "scrollBehavior"); t.place = number(own, "overlayPositionType"); t.closesOutside = number(own, "overlayBackgroundInteraction") == 1
    if let d = own["overlayBackgroundAppearance"], let v = try? fields("OverlayBackgroundAppearance", d), number(v, "backgroundType") == 1 { t.veil = (try? v["backgroundColor"].map { try read($0) { try $0.color() } }) ?? [0, 0, 0, 0.25] }
    if let d = own["prototypeStartingPoint"], let v = try? fields("PrototypeStartingPoint", d), let p = v["position"], (try? read(p, { try $0.string() }))?.isEmpty == false { t.start = (try? v["name"].map { try read($0) { try $0.string() } }) ?? title(n.index) }
    return t }

  // MARK: Links
  /// Changes one link of a layer, or adds one. In a copy only the copy changes, never its component.
  public func changeLink(_ n: Node, _ id: Data?, _ c: LinkChange) throws -> (step: Step, id: Data) {
    var made = id ?? Data()
    let s = try recorded { if let r = recorder { note(n, r) }
      let memory = LinkMemory(), all = try rawLinks(n, memory) { try self.key($0.index) }
      if case .add(let a) = c {
        try fits(n, a); made = encoded(guid: fresh())
        let e = try event(nil, .click, 0, []), d = try self.made("PrototypeInteraction", known("PrototypeInteraction", ["id": made, "event": e, "actions": encoded(list: [try step(nil, a)]), "isDeleted": Data([0]), "stateManagementVersion": try version()]).compactMapValues { $0 })
        return try keep(n, made, d, all) }
      if case .paste(let c, let here) = c {
        guard try !c.item.link.event.video || here && hasVideo(n) else { throw Refusal(message: "This interaction waits for a video, which this layer doesn't have") }
        for case .does(let a) in here ? c.item.steps : [] { try fits(n, a); if case .scroll = a.kind, let t = a.target, screen(of: t) != screen(of: n.outer?.index ?? n.index) { throw Refusal(message: "Only a layer in the same frame can be scrolled to") } }
        var f = c.f; if !here { let l = c.item.link; f = try ["event": event(nil, l.event, l.wait, l.keys), "actions": encoded(list: carried(c.item).map { try step(nil, $0) }), "stateManagementVersion": version()].compactMapValues { $0 } }
        if id == nil { made = encoded(guid: fresh()) }; f["id"] = made; f["isDeleted"] = Data([0]); if let was = all.first(where: { $0.id == made })?.f, was["event"] == f["event"], was["actions"] == f["actions"], was["stateManagementVersion"] == f["stateManagementVersion"] { return }
        return try keep(n, made, self.made("PrototypeInteraction", f), all) }
      guard let r = all.first(where: { $0.id == id }) else { throw Refusal(message: "That link isn't there any more") }
      if try link(r.f, empty: true)?.event.video == true { switch c { case .when, .keys: throw Refusal(message: "What starts this interaction can't be changed yet"); default: break } }
      if case .when(let e, _, _) = c, e.video { throw Refusal(message: "Waiting for a video isn't possible yet") }
      var f = r.f; f["isDeleted"] = Data([0]); var acts = try items("PrototypeAction", f["actions"])
      switch c {
      case .add, .plant, .paste: break
      case .update: guard let new = try updated(f) else { return }; f = new
      case .age(let keeps): f["stateManagementVersion"] = nil; f["actions"] = encoded(list: try acts.map { try rewrite("PrototypeAction", $0, ["transitionResetScrollPosition": nil as Data?, "transitionPreserveScroll": keeps ? Data([1]) : nil]) })
      case .matching: f["actions"] = encoded(list: try acts.map { try rewrite("PrototypeAction", $0, ["transitionShouldSmartAnimate": Data([1])]) })
      case .raw(let k, let d): f[k] = d
      case .keys(let k): guard !k.isEmpty else { return }; f["event"] = try event(f["event"], .key, 0, k, fresh: true)
      case .remove: return try keep(n, made, nil, all)
      case .when(let e, let wait, let keys): f["event"] = try event(f["event"], e, wait, keys)
      case .step(let i, var a): a.older = try isOlder(r.f); try fits(n, a); if acts.indices.contains(i) { let new = try step(acts[i], a); if new == acts[i] { return }; acts[i] = new } else { acts.append(try step(nil, a)) }; f["actions"] = encoded(list: acts)
      case .removeStep(let i): guard acts.indices.contains(i) else { return }; if acts.count == 1 { return try keep(n, made, nil, all) }; acts.remove(at: i); f["actions"] = encoded(list: try spoken(n, acts))
      case .moveStep(let i, let to): guard acts.indices.contains(i), (0...acts.count).contains(to), to != i, to != i + 1 else { return }; let d = acts.remove(at: i); acts.insert(d, at: to > i ? to - 1 : to); f["actions"] = encoded(list: try spoken(n, acts)) }
      if case .plant(let l) = c { f["actions"] = encoded(list: acts + l) }
      if f["event"] == r.f["event"], f["actions"] == r.f["actions"], f["stateManagementVersion"] == r.f["stateManagementVersion"] { return }
      // The fields it had keep their order and bytes.
      let was = try sources(n).first { try linkID($0) == made }
      let ch = f.filter { r.f[$0.key] != $0.value }.mapValues { Data?.some($0) }.merging(r.f.keys.filter { f[$0] == nil }.map { ($0, nil) }) { a, _ in a }, d = try was.flatMap { try fields("PrototypeInteraction", $0).keys.count == r.f.keys.count ? rewrite("PrototypeInteraction", $0, ch) : nil } ?? self.made("PrototypeInteraction", f)
      try keep(n, made, d, all) }
    return (s, made) }
  /// Whether a layer shows a video.
  private func hasVideo(_ n: Node) throws -> Bool { let v = try word("PaintType", "VIDEO"); return try items("Paint", merged(n)["fillPaints"]).contains { try fields("Paint", $0)["type"] == v } }
  private func version() throws -> Data? { (try? fieldID("PrototypeInteraction", "stateManagementVersion")) == nil ? nil : signed(1) }
  private func fits(_ n: Node, _ a: Link.Action) throws {
    switch a.kind {
    case .url(let u): guard !u.trimmingCharacters(in: .whitespaces).isEmpty else { throw Refusal(message: "Type a web address first") }
    case .back, .close: break
    case .set, .mode, .when: throw Refusal(message: "Fugma can't write this action yet")
    case .state: guard let t = a.target, statesNear(n).contains(t) else { throw Refusal(message: "Choose one of the states of this component") }
    case .scroll: guard let t = a.target, t != n.index else { throw Refusal(message: "Choose a layer to scroll to") }
    case .go, .over, .swap:
      if let t = a.target, !isGone(t), kind(t) == "SECTION" { guard case .go = a.kind else { throw Refusal(message: "Only Navigate to can lead to a section") }; guard !isIn(t, n) else { throw Refusal(message: "A section can't lead to itself") }; return }
      guard let t = a.target, !isGone(t), ["FRAME", "SYMBOL", "INSTANCE"].contains(kind(t)) else { throw Refusal(message: "Choose a screen to go to") }
      if t == screen(of: n.index), !n.insideInstance || n.outer.map({ screen(of: $0.index) }) == t { throw Refusal(message: "A screen can't lead to itself") } } }
  private func event(_ old: Data?, _ e: Link.Event, _ wait: Double, _ keys: [Int], fresh: Bool = false) throws -> Data {
    // The same keys stay as they are, with the device they are for.
    let had = fresh ? nil : try old.flatMap { try fields("PrototypeEvent", $0)["keyTrigger"] }.flatMap { d in try fields("KeyTrigger", d)["keyCodes"] == encoded(list: keys.map { signed($0) }) ? d : nil }
    var ch: [String: Data?] = ["interactionType": try word("InteractionType", e.rawValue)]
    let time = e == .wait ? encoded(CGFloat(max(wait, 0.001))) : nil; ch["transitionTimeout"] = .some(time)
    // A variable for the delay goes when another delay is given.
    if let old, try fields("PrototypeEvent", old)["transitionTimeout"] != time { ch["transitionTimeoutVar"] = .some(nil) }
    ch["keyTrigger"] = .some(e == .key ? try had ?? made("KeyTrigger", ["keyCodes": encoded(list: keys.map { signed($0) }), "triggerDevice": try word("TriggerDevice", "KEYBOARD")]) : nil)
    if [.enter, .leave, .down, .up].contains(e) { ch["interactionMaintained"] = Data([0]); ch["interactionDuration"] = encoded(CGFloat(0)) }
    return try rewrite("PrototypeEvent", old ?? Data([0]), known("PrototypeEvent", ch)) }
  private func signed(_ v: Int) -> Data { encoded(v >= 0 ? v << 1 : (-v << 1) - 1) }
  /// Writes only what differs from `old`, so whatever else the file says about this step stays.
  private func step(_ old: Data?, _ a: Link.Action) throws -> Data {
    let was = try old.map { try fields("PrototypeAction", $0) } ?? [:], before = try old == nil ? nil : action(was); var ch: [String: Data?] = [:]
    func put(_ k: String, _ v: Data?) { if was[k] != v { ch[k] = .some(v) } }
    let kinds: (String, String?); var inner = true
    switch a.kind { case .go: kinds = ("INTERNAL_NODE", "NAVIGATE"); case .over: kinds = ("INTERNAL_NODE", "OVERLAY"); case .swap: kinds = ("INTERNAL_NODE", "SWAP"); case .state: kinds = ("INTERNAL_NODE", "SWAP_STATE"); case .scroll: kinds = ("INTERNAL_NODE", "SCROLL_TO")
    case .back: kinds = ("BACK", nil); inner = false; case .close: kinds = ("CLOSE", nil); inner = false; case .url: kinds = ("URL", nil); inner = false; case .set, .mode, .when: throw Refusal(message: "Fugma can't write this action yet") }
    put("connectionType", try word("ConnectionType", kinds.0)); put("navigationType", try kinds.1.map { try word("NavigationType", $0) })
    put("transitionNodeID", inner ? a.target.map { encoded(guid: guid(of: $0)) } : nil)
    if case .url(let u) = a.kind { var w = Writer(); w.string(u.trimmingCharacters(in: .whitespacesAndNewlines)); put("connectionURL", w.d); if was["openUrlInNewTab"] == nil { put("openUrlInNewTab", Data([1])) } } else { put("connectionURL", nil); put("openUrlInNewTab", nil) }
    let moves = inner && a.move != "INSTANT_TRANSITION"
    if before?.move != a.move || !inner || old == nil { put("transitionType", inner ? try word("TransitionType", a.move) : nil) }
    // Numbers are compared as they were read, so one that only looks rounded stays as it is.
    // A variable for the time or the curve goes when somebody gives another one, or it would win over what was typed.
    if !inner { for k in ["transitionDuration", "easingType", "easingFunction", "transitionDurationVar", "easingVar"] { put(k, nil) } } else {
      // One without a movement keeps its time and curve for when it moves again. In real files every one has them, so a new one gets them too.
      let new = old == nil, all = moves || new, time = moves || a.time > 0.01 ? a.time : new ? 0.3 : before?.time ?? 0, curve = a.bezier.isEmpty && new ? Pace.curves[a.curve] ?? Pace.springs[a.curve] ?? [] : a.bezier
      if before?.time != time || all && was["transitionDuration"] == nil { put("transitionDuration", encoded(CGFloat(time))); put("transitionDurationVar", nil) }
      if before?.curve != a.curve || before?.bezier != a.bezier { put("easingVar", nil) }
      if before?.curve != a.curve || all && was["easingType"] == nil { put("easingType", try word("EasingType", a.curve)) }
      if before?.bezier ?? [] != curve, moves || !curve.isEmpty { put("easingFunction", curve.isEmpty ? nil : encoded(list: curve.map { encoded($0) })) } }
    if before?.offset != a.offset || !inner { put("overlayRelativePosition", inner ? a.offset.map { encoded($0.x, $0.y) } : nil) }
    // Older links say that they keep the place. The others say what they put back; what was never said stays unsaid, as in Figma.
    if case .go = a.kind { if a.older, (before?.keepsPlace ?? false) != a.keepsPlace { put("transitionPreserveScroll", a.keepsPlace ? Data([1]) : nil) } } else if case .go? = before?.kind { put("transitionPreserveScroll", nil) }
    for (k, on, had) in [("transitionResetScrollPosition", a.resetsPlaces, before?.resetsPlaces), ("transitionResetInteractiveComponents", a.resetsStates, before?.resetsStates), ("transitionResetVideoPosition", a.resetsVideos, before?.resetsVideos)] where (had ?? false) != on { put(k, on ? Data([1]) : Data([0])) }
    // Settings that only these have don't stay behind, unseen, when the link does something else from now on.
    func puts(_ k: Link.Kind?) -> Bool { switch k { case .go?, .state?: return true; default: return false } }
    if puts(before?.kind), !puts(a.kind) { for k in ["transitionResetScrollPosition", "transitionResetVideoPosition", "transitionResetInteractiveComponents"] { put(k, nil) } }
    if case .go? = before?.kind { if case .go = a.kind {} else { put("transitionShouldSmartAnimate", nil) } }
    if !inner { for k in ["transitionResetScrollPosition", "transitionResetVideoPosition", "transitionResetInteractiveComponents"] { put(k, nil) } }
    return try rewrite("PrototypeAction", old ?? Data([0]), known("PrototypeAction", ch)) }

  /// The record's own list, or the entry of the outermost copy.
  private func sources(_ n: Node) throws -> [Data] {
    if !n.insideInstance { return try items("PrototypeInteraction", own(n.index)["prototypeInteractions"]) }
    let s = try spot(n); return try overrides(own(s.host.index)).filter { $0.path == s.path }.flatMap { try items("PrototypeInteraction", fields("NodeChange", $0.data)["prototypeInteractions"]) } }
  /// Ids of links that come from below: the component, or copies further in. Taking one away has to be written down.
  func linksBelow(_ n: Node) throws -> Set<Data> {
    var out: [Data] = []; func add(_ d: Data?) throws { out += try items("PrototypeInteraction", d).compactMap { try linkID($0) } }
    if let s = component(of: n) { try add(own(s)["prototypeInteractions"]) }
    guard n.insideInstance else { return Set(out) }; try add(own(n.index)["prototypeInteractions"])
    if n.p.type == "INSTANCE", let s = component(of: n) { let names = try selves(s); for e in try overrides(own(n.index)) where names.contains(e.path) { try add(fields("NodeChange", e.data)["prototypeInteractions"]) } }
    var path = [try key(n)], k = n.nearest; while let c = k, c.insideInstance { for e in try overrides(own(c.index)) where e.path == path { try add(fields("NodeChange", e.data)["prototypeInteractions"]) }; path.insert(try key(c), at: 0); k = c.nearest }
    return Set(out) }
  /// Puts one link in its place. nil takes it away.
  private func keep(_ n: Node, _ id: Data, _ d: Data?, _ all: [(id: Data?, f: [String: Data])]) throws {
    func placed(_ l: [Data], _ d: Data?) throws -> [Data] { var l = l; let at = try l.firstIndex { try linkID($0) == id }; if let at { if let d { l[at] = d } else { l.remove(at: at) } } else if let d { l.append(d) }; return l }
    func field(_ l: [Data]) -> Data? { l.isEmpty ? nil : encoded(list: l) }
    // A link that the component has is not left out but marked, as the format does.
    func mark() throws -> Data? { try linksBelow(n).contains(id) ? made("PrototypeInteraction", known("PrototypeInteraction", ["id": id, "isDeleted": Data([1]), "stateManagementVersion": try version()]).compactMapValues { $0 }) : nil }
    /// Only another goal on an instance is written as Figma does: the goal alone, so that everything else still follows the component.
    func said(_ d: Data, _ entry: [Data]) throws -> Data {
      guard try linksBelow(n).contains(id), let was = all.first(where: { $0.id == id })?.f, try entry.first(where: { try linkID($0) == id }).map({ try fields("PrototypeInteraction", $0)["event"] == nil }) ?? true else { return d }
      let now = try fields("PrototypeInteraction", d), a = try items("PrototypeAction", was["actions"]), b = try items("PrototypeAction", now["actions"]); guard a.count == 1, b.count == 1, now["event"] == was["event"], now["stateManagementVersion"] == was["stateManagementVersion"] else { return d }
      var x = try fields("PrototypeAction", a[0]), y = try fields("PrototypeAction", b[0]); x["transitionNodeID"] = nil; guard let to = y.removeValue(forKey: "transitionNodeID"), x == y else { return d }
      return try made("PrototypeInteraction", known("PrototypeInteraction", ["id": id, "isDeleted": Data([0]), "stateManagementVersion": was["stateManagementVersion"], "actions": encoded(list: [made("PrototypeAction", ["transitionNodeID": to])])]).compactMapValues { $0 }) }
    if n.insideInstance { let s = try spot(n), entry = try sources(n), new = try placed(entry, try d.map { try said($0, entry) } ?? mark()); return try relist(s.host.index) { a, _ in try set(&a, s.path, ["prototypeInteractions": field(new)]) } }
    guard n.p.type == "INSTANCE", let s = component(of: n) else { return try patch(n.index, ["prototypeInteractions": field(try placed(sources(n), d))]) }
    // A copy's record repeats every link it has; the entry for the copy itself says only what differs from the component.
    let f = try own(n.index), have = Dictionary(try items("PrototypeInteraction", f["prototypeInteractions"]).compactMap { d in try linkID(d).map { ($0, d) } }, uniquingKeysWith: { a, _ in a })
    var list = try all.compactMap { r in try r.id.map { try have[$0] ?? made("PrototypeInteraction", r.f) } }; list = try placed(list, d)
    var over = try overrides(f); let names = try selves(s), mine = over.filter { names.contains($0.path) }
    let old = try mine.flatMap { try items("PrototypeInteraction", fields("NodeChange", $0.data)["prototypeInteractions"]) }, new = try placed(old, try d.map { try said($0, old) } ?? mark())
    let path = try mine.first { try fields("NodeChange", $0.data)["overrideLevel"] == nil }?.path ?? [key(s)]
    for p in Set(mine.map(\.path)) where p != path { try set(&over, p, ["prototypeInteractions": nil as Data?]) }
    try set(&over, path, ["prototypeInteractions": field(new)])
    try patch(n.index, ["prototypeInteractions": field(list), "symbolData": try with(f["symbolData"], over)]) }

  // MARK: Frames
  /// Stays in place while the frame around it scrolls.
  func isPinned(_ n: Node) -> Bool { guard let d = (try? merged(n))?["scrollBehavior"] else { return false }; return (try? read(d) { try $0.varuint() }) == 1 }
  /// Layers that stay in place are always in front of those that scroll: elsewhere they lose their hold otherwise. Runs after every change to a list of layers.
  func pinFront(_ s: Step) throws {
    for (q, _) in Array(s.lists.values) where ["FRAME", "SYMBOL"].contains(q.p.type ?? "") && !q.insideInstance && !q.isGroup && q.children.count > 1 {
      let l = q.children, held = l.map { (!q.arranges || $0.p.absolute == true) && !$0.insideInstance && isPinned($0) }
      guard let first = held.firstIndex(of: true), held[first...].contains(false) else { continue }
      let pins = zip(l, held).filter(\.1).map(\.0), mine = Set(pins.map(\.index)), home = heads[q.index].guid, rest = (kids[home] ?? []).filter { !mine.contains($0) }
      for (n, key) in zip(pins, orders(rest, rest.count, pins.count)) { note(n, s); try patch(n.index, ["parentIndex": parentField(home, key)]); setHeadOrder(n.index, key) }
      unlist(pins.map(\.index)); enlist(pins.map(\.index)); arrange(q); for n in pins { n.dirty() } } }
  public func changePlay(_ n: Node, _ c: PlayChange) throws -> Step {
    try recorded { if let r = recorder { note(n, r) }
      var ch: [String: Data?] = [:]; let copy = n.insideInstance || n.p.type == "INSTANCE"
      func pick(_ k: String, _ type: String, _ i: Int) throws { let names = doc.schema.index[type].map { doc.schema.defs[$0].fields } ?? []; guard names.contains(where: { $0.id == i }) else { throw FigError.badSchema(type) }; ch[k] = .some(i == 0 && !copy ? nil : encoded(i)) }
      switch c {
      case .scrolls(let v): try pick("scrollDirection", "ScrollDirection", v)
      case .stays(let v):
        if v == 1, let q = n.parent, q.arranges, n.p.absolute != true { throw Refusal(message: "Auto layout places this layer, so it can't stay in place on its own") }
        try pick("scrollBehavior", "ScrollBehavior", v); if !n.insideInstance, let q = n.parent, let r = recorder { note(list: q, r) }
      case .place(let v): try pick("overlayPositionType", "OverlayPositionType", v)
      case .closesOutside(let v): try pick("overlayBackgroundInteraction", "OverlayBackgroundInteraction", v ? 1 : 0)
      case .veil(let v): ch["overlayBackgroundAppearance"] = try .some(v.map { try made("OverlayBackgroundAppearance", ["backgroundType": word("OverlayBackgroundType", "SOLID_COLOR"), "backgroundColor": encoded($0[0], $0[1], $0[2], $0[3])]) })
      case .start(let name): guard !n.insideInstance else { throw Refusal.instance }
        if let name { let was = try own(n.index)["prototypeStartingPoint"].map { try fields("PrototypeStartingPoint", $0) } ?? [:]; var f = was, w = Writer(); w.string(name.isEmpty ? title(n.index) : name); f["name"] = w.d
          if f["description"] == nil { f["description"] = Data([0]) }
          if try f["position"].map({ try read($0) { try $0.string() }.isEmpty }) ?? true { var q = Writer(); q.string(Self.between(try lastStart(n.index), nil)); f["position"] = q.d }
          ch["prototypeStartingPoint"] = try made("PrototypeStartingPoint", f) } else { ch["prototypeStartingPoint"] = .some(nil) } }
      if n.insideInstance { try put(n, ch); return }
      try patch(n.index, ch)
      // What a copy says about itself only counts in its own entry.
      if n.p.type == "INSTANCE", let s = component(of: n), case .scrolls = c { let names = try selves(s)
        try relist(n.index) { a, _ in let path = try a.first { try names.contains($0.path) && fields("NodeChange", $0.data)["overrideLevel"] == nil }?.path ?? [key(s)]; try set(&a, path, ch) } } } }
  private func lastStart(_ i: Int) throws -> String {
    var page = i; while let p = parent(page) { page = p; if isPage(p) { break } }
    return try screens(page).compactMap { k in try own(k)["prototypeStartingPoint"].flatMap { try fields("PrototypeStartingPoint", $0)["position"] }.map { try read($0) { try $0.string() } } }.max { $0.utf8.lexicographicallyPrecedes($1.utf8) } ?? "" }
}
