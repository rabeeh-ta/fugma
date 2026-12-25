import Foundation
import CoreGraphics

/// Layers on their way to another file keep the variables they follow, when that file has the same ones: from the same library, or with the same name in a collection with the same name.
/// The others can be copied along afterwards, into collections of their own.
extension Parcel {
  /// A collection, its modes, and the variables the layers need of it, in their order.
  struct Home { let id: GUID, key: String?, name: String, modes: [(id: GUID, name: String)], list: [Modes.Copied] }
  /// A style from a library. For text, how it looks, as a text is laid out for one look only.
  struct Worn { let key: String, kind: StyleKind, words: [String: Data] }
  /// What a paste had to leave behind, once.
  public func takeUnlinked() -> Unlinked? { defer { unlinked = nil }; return unlinked }
}

/// What in this file stands for things of the other one.
struct Known {
  var variables: [GUID: GUID] = [:], sets: [GUID: [(to: GUID, modes: [GUID: GUID])]] = [:], styles: [GUID: Data] = [:]
  /// What the variables, by their id here, were worth where they come from.
  var was: [GUID: Modes.Value] = [:]
}

/// Pasted layers that followed variables this file doesn't have. They can get them later.
public final class Unlinked {
  let parcel: Parcel, names: [GUID: GUID], blobs: [Int: Int], known: Known, slots: [(new: GUID, of: GUID)]; private let layers: [Weak]
  private struct Weak { weak var node: Node? }
  var made: [Node] { layers.compactMap(\.node) }
  init(_ p: Parcel, _ u: Unpacker, _ made: [Node], _ t: [(new: GUID, of: GUID)]) { parcel = p; names = u.names; blobs = u.blobs; known = u.known; slots = t; layers = made.map { Weak(node: $0) } }
}

extension Modes {
  /// These variables and all that they follow.
  func reached(_ l: Set<GUID>) -> Set<GUID> {
    var seen = l, todo = Array(l); while let g = todo.popLast() { for v in variable(g)?.values ?? [] { for to in v.value.leads where seen.insert(to).inserted { todo.append(to) } } }
    return seen.filter { variable($0).map { !$0.gone } ?? false } }
  fileprivate func isGone(_ set: Int) -> Bool { ((try? scene.own(set))?["isSoftDeleted"]).map { $0 != Data([0]) } ?? false }
  /// The collections here that stand for one of another file: where its variables were found, or else the one with its key or its name.
  fileprivate func homes(_ h: Parcel.Home, _ found: [GUID: GUID]) -> [(to: GUID, modes: [GUID: GUID])] {
    var l: [GUID] = []; for c in h.list { if let s = found[c.id].flatMap({ variable($0)?.set }), !l.contains(s) { l.append(s) } }
    if l.isEmpty { let all = scene.records(of: "VARIABLE_SET").filter { !isGone($0) }; if let i = all.first(where: { h.key != nil && key(scene.guid(of: $0)) == h.key }) ?? all.first(where: { scene.title($0) == h.name }) { l = [scene.guid(of: i)] } }
    return l.map { s in let here = modes(of: s); return (s, Dictionary(h.modes.compactMap { m in here.first { $0.name == m.name }.map { (m.id, $0.id) } }, uniquingKeysWith: { a, _ in a })) } }
  /// Makes the variables that are missing, in new collections with the names, modes and values they had. What they follow leads to the new ones, or to those that were here.
  fileprivate func bring(_ homes: [Parcel.Home], _ k: inout Known) throws -> (sets: [GUID], variables: Int) {
    var new: [GUID: GUID] = [:]; let lost = homes.map { h in h.list.filter { k.variables[$0.id] == nil } }; for c in lost.joined() { new[c.id] = nextID() }
    k.variables.merge(new) { a, _ in a }; let known = k.variables; var sets: [GUID] = []
    func fit(_ v: Value) -> Value? {
      switch v { case .link(let g): return known[g].map { .link($0) }
      case .formula(let f): if v.leads.isEmpty { return v }; guard let t = f.tint, let a = fit(t.color), let b = fit(t.percent) else { return nil }; return .formula(.tint(a, b))
      default: return v } }
    for (h, l) in zip(homes, lost) where !l.isEmpty {
      var taken = Set<String>(); let names = h.modes.map { m in var t = m.name.isEmpty ? "Mode" : m.name, n = 2; while !taken.insert(t).inserted { t = "\(m.name) \(n)"; n += 1 }; return t }
      let (_, set) = try addSet(h.name.isEmpty ? "Collection" : h.name, modes: names.isEmpty ? ["Mode 1"] : names)
      _ = try add(l.map { c in let n = New(c.name, c.kind, c.values.indices.map { i in c.values[i].flatMap(fit) ?? c.shown[i] }, note: c.note, id: new[c.id]); return try c.details.map { try n.with(fields($0)) } ?? n }, to: set, check: false)
      k.sets[h.id, default: []].append((set, Dictionary(zip(h.modes.map(\.id), modes(of: set).map(\.id)), uniquingKeysWith: { a, _ in a }))); sets.append(set) }
    return (sets, new.count) }
}

extension Scene {
  // MARK: Packing
  /// The modes in force at each copied layer. Copied layers may be gone from the page already.
  func force(_ c: Copied) -> [GUID: [GUID: GUID]] {
    var out: [GUID: [GUID: GUID]] = [:], up: [GUID: GUID] = [:], own: [GUID: [GUID: GUID]] = [:]
    for r in c.records { up[r.head.guid] = r.head.parent; if let d = (try? parts("NodeChange", r.bytes))?.first(where: { $0.name == "variableModeBySetMap" })?.value, let m = try? read(d, { try ownModes(&$0) }) { own[r.head.guid] = m } }
    for r in c.roots { out[guid(of: r.index)] = (modes.around(r.index)?.picks ?? [:]).merging(own[guid(of: r.index)] ?? [:]) { $1 } }
    func at(_ g: GUID, _ depth: Int = 0) -> [GUID: GUID] { if let o = out[g] { return o }; let o = (depth < 256 ? up[g].map { at($0, depth + 1) } ?? [:] : [:]).merging(own[g] ?? [:]) { $1 }; out[g] = o; return o }
    for r in c.records { _ = at(r.head.guid) }; return out }
  /// The lists of what decides a layer's numbers and words, with what its text style adds. A style of this file stays behind, so its links go to the layer.
  func maps(_ d: Data) throws -> [String: Data] {
    let f = try fields("NodeChange", d); var out = f.filter { Self.maps.contains($0.key) }
    guard let s = f["styleIdForText"], let g = try read(s, { try self.style(&$0) }), let i = byGUID[g], case let st = try own(i), st["key"] == nil else { return out }
    let has = Set(try out.values.flatMap { try leads($0).map(\.field) }), extra = try Self.maps.flatMap { try leads(st[$0]) }.filter { !has.contains($0.field) }.map(\.raw)
    guard !extra.isEmpty, let k = out.keys.sorted().first ?? Self.maps.last(where: { knows("NodeChange", $0) }) else { return out }; let was = out[k] ?? Data([0])
    out[k] = try rewrite("VariableDataMap", was, ["entries": encoded(list: items("VariableDataMapEntry", fields("VariableDataMap", was)["entries"]) + extra)]); return out }
  /// Links whose layer can have something else stored than it shows, and what that is.
  func stale(_ map: Data, _ picks: [GUID: GUID]) throws -> [(field: Int, to: GUID, value: Modes.Value)] {
    try leads(map).compactMap { l in guard let g = l.to, modes.stale(g) || !picks.isEmpty && modes.isHot(g), let v = modes.follow(g, picks) else { return nil }; return (l.field, g, v) } }
  /// The variables, collections and styles that packed layers lead to. `modes`: some of the layers were in a mode that isn't the usual one.
  func pack(links p: Packer, into out: Parcel, modes some: Bool) throws {
    let m = modes, all = m.reached(p.tied)
    for g in all { let v = m.variable(g)!; out.ends[g] = (Modes.End(key: m.key(g), set: v.set.flatMap(m.name) ?? "", name: v.name, kind: v.kind), m.follow(g, [:]), m.stale(g) || some && m.isHot(g), p.tied.contains(g)) }
    for i in records(of: "VARIABLE_SET") { let s = guid(of: i), l = all.isEmpty ? [] : m.members(s).map(\.id).filter(all.contains); if !l.isEmpty || p.chosen.contains(s) { out.homes.append(.init(id: s, key: m.key(s), name: title(i), modes: m.modes(of: s), list: m.copied(l))) } }
    for g in p.worn { if let i = byGUID[g], let s = style(at: i), let k = s.key { let f = try own(i); out.worn[g] = .init(key: k, kind: s.kind, words: s.kind == .text ? f.filter { Packer.words.contains($0.key) } : [:]) } } }

  // MARK: Pasting
  /// What is here of all that a parcel's layers follow.
  func known(_ c: Parcel) throws -> Known {
    var k = Known(); k.variables = modes.twins(c.ends.mapValues { $0.end }); for (g, t) in k.variables { k.was[t] = c.ends[g]?.worth }
    for h in c.homes { let l = modes.homes(h, k.variables); if !l.isEmpty { k.sets[h.id] = l } }
    var here: [StyleKind: [SharedStyle]] = [:]
    for (g, w) in c.worn { if here[w.kind] == nil { here[w.kind] = sharedStyles(w.kind) }; guard let s = here[w.kind]!.first(where: { $0.key == w.key }) else { continue }
      if w.kind == .text { let f = try own(s.node).filter { Packer.words.contains($0.key) }; guard f == w.words else { continue } }; k.styles[g] = try link(s) }
    return k }
  /// Numbers and words of the layers are read through their variables from now on, where they may have something else stored than those are worth here.
  func mark(_ c: Parcel, _ k: Known, _ s: Step, but old: Known? = nil) throws {
    var l: [GUID: Modes.Value] = [:]
    for (g, t) in k.variables where old?.variables[g] == nil { guard let e = c.ends[g], ![.color, .timing, .easing].contains(e.end.kind), let now = modes.plain(t), let was = e.worth, e.hot || was != now else { continue }; l[t] = was }
    if !l.isEmpty { try modes.keep(l, s); modes.start() } }
  /// Layers whose variable isn't here get what it was worth where they were.
  func freshen(_ c: Parcel, _ k: Known, _ names: [GUID: GUID], _ made: [Node]) {
    var want: [GUID: [(field: Int, to: GUID, value: Modes.Value)]] = [:]; for (g, l) in c.late { let l = l.filter { k.variables[$0.to] == nil }; if !l.isEmpty, let n = names[g] { want[n] = l } }
    guard !want.isEmpty else { return }; var todo = made
    while let n = todo.popLast() { for x in want[guid(of: n.index)] ?? [] { try? give(n, [x.field], x.value) }; if n.p.type != "INSTANCE" { todo += n.children } } }

  // MARK: Copying the variables along
  /// Whether the variables that pasted layers followed can still be copied.
  public func canAdopt(_ l: [Unlinked]) -> Bool { l.contains { u in u.names.values.contains { g in byGUID[g].map { !isGone($0) } ?? false } } }
  /// Copies the variables that pasted layers followed into new collections, and lets the layers follow them again. What was changed since stays as it is.
  public func adopt(_ l: [Unlinked], _ a: Archive) throws -> (step: Step, sets: [GUID], variables: Int) {
    var sets: [GUID] = [], count = 0
    let s = try recorded(a) { let s = recorder!; var done = Set<ObjectIdentifier>()
      for u in l where done.insert(ObjectIdentifier(u.parcel)).inserted { let c = u.parcel; var k = try known(c); let r = try modes.bring(c.homes, &k); sets += r.sets; count += r.variables; for (g, t) in k.variables where k.was[t] == nil { k.was[t] = c.ends[g]?.worth }; try mark(c, k, s, but: u.known)
        for x in l where x.parcel === c { try relink(x, k, s) } } }
    return (s, sets, count) }
  private func relink(_ x: Unlinked, _ k: Known, _ s: Step) throws {
    let c = x.parcel, old = Unpacker(c, self, s), new = Unpacker(c, self, s); for u in [old, new] { u.names = x.names; u.blobs = x.blobs; u.looks = true }; old.known = x.known; new.known = k; new.known.was.merge(x.known.was) { $1 }
    let items = Dictionary((c.components + c.layers).map { ($0.head.guid, $0) }, uniquingKeysWith: { a, _ in a }); var from = carried[c.source] ?? [:], at: [(index: Int, item: Parcel.Item)] = []; for (g, u) in c.marks { if let n = carried[u]?[g] { from[g] = n } }
    func here(_ g: GUID?) -> Int? { g.flatMap { byGUID[$0] }.flatMap { isGone($0) ? nil : $0 } }
    for l in c.layers { if let i = here(x.names[l.head.guid]) { at.append((i, l)) } }; for l in c.components { if let i = here(from[l.head.guid]) { at.append((i, l)) } }
    let back = Dictionary(from.map { ($0.value, $0.key) } + x.names.map { ($0.value, $0.key) }, uniquingKeysWith: { a, _ in a }); for t in x.slots { if let i = here(t.new), let l = back[t.of].flatMap({ items[$0] }) { at.append((i, l)) } }
    var nodes: [Int: Node] = [:], todo = x.made, copies: [Node] = []; while let n = todo.popLast() { guard !isGone(n.index) else { continue }; nodes[n.index] = n; if n.p.type == "INSTANCE" { copies.append(n) } else if n.loaded { todo += n.children } }
    for (i, item) in at { let now = try own(i); var a = try old.unpack(item), b = try new.unpack(item)
      // Its slots hold copies of their own by now.
      let mine = slotContents(doc.bytes(i)), theirs = slotContents(a); if mine != theirs, mine.count == theirs.count { let to = Dictionary(zip(theirs, mine), uniquingKeysWith: { a, _ in a }); a = try slots(a) { to[$0] } ?? a; b = try slots(b) { to[$0] } ?? b }
      let was = try fields("NodeChange", a), next = try fields("NodeChange", b); var ch: [String: Data?] = [:]; for (f, d) in next where was[f] != d && now[f] == was[f] { ch[f] = .some(d) }
      guard !ch.isEmpty else { continue }; if let n = nodes[i] { note(n, s) } else { note(i, s) }; try patch(i, ch); if let n = nodes[i], n.p.type != "INSTANCE" { try refresh(n) } }
    for n in copies { note(n, s); try renew(n) } }
}
