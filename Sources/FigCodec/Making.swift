import Foundation
import CoreGraphics

func encoded(text s: String) -> Data { var w = Writer(); w.string(s); return w.d }

/// Making components, and putting copies of them on a page.
extension Scene {
  func enumeration(_ type: String, _ name: String) -> Data { encoded(doc.schema.index[type].flatMap { doc.schema.defs[$0].fields.first { $0.name == name }?.id } ?? 0) }
  /// "Component 3", or the next number that no component has.
  func freeComponentName() -> String {
    let used = Set(heads.indices.lazy.filter { self.kind($0) == "SYMBOL" && !self.isGone($0) }.map(title)); var n = 1; while used.contains("Component \(n)") { n += 1 }; return "Component \(n)" }
  /// A set of variants, on the page.
  public func isVariantSet(_ n: Node) -> Bool { n.p.type == "FRAME" && !n.insideInstance && (try? isSet(n.index)) == true }

  /// Why these layers can't become a component, or nil.
  func unfit(_ l: [Node]) -> Refusal? {
    guard !l.isEmpty else { return Refusal(message: "Select layers to make a component from") }
    for n in l {
      if n.insideInstance { return Refusal(message: "Layers in an instance can't become a component") }
      if n.p.type == "SYMBOL" { return Refusal(message: "This is a component already") }
      if ["SECTION", "CANVAS"].contains(n.p.type ?? "") { return Refusal(message: "A section can't become a component") }
      if n.ancestor("SYMBOL") != nil { return Refusal(message: "This is inside a component. Move it out first") }
      if (try? mainsIn(n.index).contains { kind($0) == "FRAME" }) == true { return Refusal(message: "There is a component set inside this. Move it out first") }
      if n.parent?.p.type == "BOOLEAN_OPERATION" { return .combined } }
    return nil
  }
  /// Turns a frame or a group into a component, where it is. Anything else gets a frame around it first.
  /// Main components in it can't stay: "it will move the component outside and place an instance within it": https://forum.figma.com/suggest-a-feature-11/create-component-inside-another-component-14412
  public func makeComponent(_ nodes: [Node]) throws -> (Step, Node) {
    let l = tops(nodes); if let r = unfit(l) { throw r }; var made = l[0]
    let s = try recorded {
      if l.count > 1 || made.p.type != "FRAME" { let name = l.count == 1 ? made.p.name ?? "" : ""; made = try group(l, frame: true).1
        _ = try step { s in note(made, s); try patch(made.index, ["name": encoded(text: name.isEmpty ? freeComponentName() : name)]) } }
      try sendOut(of: made)
      _ = try step { s in try promote(made, s) } }
    return (s, made)
  }
  /// Every main component in here goes beside it, one below the other, and an instance takes its place.
  private func sendOut(of made: Node) throws {
    var l: [Node] = []; func go(_ n: Node) { for k in n.children { if k.p.type == "SYMBOL" { l.append(k) } else if k.p.type != "INSTANCE" { go(k) } } }; go(made)
    guard !l.isEmpty, var outer = made.parent else { return }; while outer.arranges || outer.isGroup, let up = outer.parent { outer = up }; let x = made.pageFrame.maxX + 40; var y = made.pageFrame.minY
    for m in l { guard let p = m.parent, let i = p.children.firstIndex(where: { $0 === m }) else { continue }; let fills = [m.fills(0), m.fills(1)], alone = m.p.absolute == true
      let copy = try drop([m], into: p, at: i + 1, by: .zero, copy: true, free: alone).1
      _ = try move([m], into: outer, at: outer.children.count); let f = m.pageFrame; _ = try settle([m], from: [f], to: [f.offsetBy(dx: x - f.minX, dy: y - f.minY)]); y += f.height + 40
      if !alone, p.arranges { for d in 0...1 where fills[d] { _ = try change(copy.map { ($0, [.flow(.size(d, .fill))]) }) } } } }
  /// The record keeps its id, so links to the layer stay good.
  private func promote(_ n: Node, _ s: Step) throws {
    let type = try typeID("SYMBOL"), id = encoded(text: Self.name(fresh())); note(n, s); if let p = n.parent { note(list: p, s) }
    var ch: [String: Data?] = ["type": encoded(type), "isSymbolPublishable": Data([1]), "sharedSymbolVersion": id, "userFacingVersion": id].filter { knows("NodeChange", $0.key) }
    // A group is as large as what is in it and never cuts it off.
    if n.isGroup { ch["resizeToFit"] = .some(nil); ch["frameMaskDisabled"] = Data([1]) }
    try patch(n.index, ch); setHeadType(n.index, type); reload(n)
  }
  /// Takes over the values of the record, for a layer whose contents stay.
  func reload(_ n: Node) { if let f = try? layer(n.index) { n.p = f.p }; n.dirty() }

  /// The layers of a page built again for the modes in force now. For tests; the window does it a little at a time, see `Relook`.
  public func rebuild(_ page: Node) throws { modes.check(); page.children = try page.children.map { try layer($0.index) }; for n in page.children { modes.settle(n) } }
  /// Puts a copy of component `c` with its middle at a point of the page. A set gives its first variant.
  /// An instance in the top left corner of a slot. Where the slot has auto layout, that places it.
  public func fillSlot(_ n: Node, with c: Int) throws -> (Step, Node) {
    let main = kind(c) == "FRAME" ? standard(of: c) ?? c : c, z = (try? load(main))?.size ?? .zero; return try placeCopy(of: c, in: n, at: CGPoint(x: z.width / 2, y: z.height / 2).applying(n.toPage)) }
  public func placeCopy(of c: Int, in parent: Node, at middle: CGPoint) throws -> (Step, Node) {
    var main = c; if kind(c) == "FRAME" { guard let first = standard(of: c) else { throw Refusal(message: "This set has no variants") }; main = first }
    guard kind(main) == "SYMBOL", !isGone(main) else { throw Refusal(message: "This component isn't there any more") }
    // Nothing lands inside a set, or where layers can't be added.
    var into = parent; while let up = into.parent, isVariantSet(into) || obstacle(into: into) != nil { into = up }
    if let o = obstacle(into: into) { throw o }
    if let owner = into.p.type == "SYMBOL" ? into : into.ancestor("SYMBOL") { if owner.index == main { throw Refusal.nested }; try notNested([copyRecord(of: main)], in: owner) }
    var made: Node!
    let s = try step { s in try fill(into, itself: true); try fitted(into, s) {
      let z = try load(main).size ?? .zero, o = middle.applying(into.toPage.inverted()), id = fresh(), home = holder(into), key = newOrders(in: into, above: nil, 1)[0], type = try typeID("INSTANCE"), name = componentName(main)
      let b = try rewrite("NodeChange", copyRecord(of: main, named: name), ["guid": encoded(guid: id), "parentIndex": parentField(home, key), "visible": Data([1]), "transform": matrix(.init(translationX: (o.x - z.width / 2).rounded(), y: (o.y - z.height / 2).rounded()))])
      made = try include([insert(b, Head(guid: id, parent: home, order: key, type: type, name: name), s)], in: into, s)[0] } }
    return (s, made)
  }
}
extension FileSearch {
  /// Whether a layer that was added or changed since opening is a set of variants. nil for the others.
  func isSet(_ i: Int) -> Bool? { guard let d = edits[i], !d.isEmpty else { return nil }; return (try? scene.fields("NodeChange", d))?["isStateGroup"] == Data([1]) }
}

extension Scene {
  /// Records of copies of a component anywhere in the file.
  func users(of main: Int) -> [Int] {
    let g = guid(of: main), id = encoded(guid: g), old = copyList()[g] ?? [], new = edited(naming: id)
    return (old.filter { doc.edits[$0] == nil } + new).filter { kind($0) == "INSTANCE" && (try? load($0))?.symbol == g } }
  /// The same for many components in one go: the changed copies are sorted by component once. Sizes may change meanwhile, but not which component a copy shows.
  private struct Users { let edited: Set<Int>, by: [GUID: [Int]] }
  private func usersNow() -> Users {
    let one = (try? typeID("INSTANCE")) ?? -1, all = doc.edits.filter { !$0.value.isEmpty && kindNumber($0.key) == one }.map { ($0.key, $0.value) }, step = 64; var ids = [GUID?](repeating: nil, count: all.count)
    ids.withUnsafeMutableBufferPointer { b in nonisolated(unsafe) let b = b, s = self; DispatchQueue.concurrentPerform(iterations: (all.count + step - 1) / step) { c in for k in c * step..<min(all.count, (c + 1) * step) { b[k] = try? s.read(all[k].1) { try s.symbol(&$0) } } } }
    var by: [GUID: [Int]] = [:]; for (k, g) in ids.enumerated() { if let g { by[g, default: []].append(all[k].0) } }; return Users(edited: Set(all.map(\.0)), by: by) }
  private func symbol(_ r: inout Reader) throws -> GUID? { var g: GUID?; try each(.NodeChange, &r) { f, r in if f == .symbolData { try self.each(.SymbolData, &r) { f, r in if f == .symbolID { g = try r.guid() } } } }; return g }
  private func users(of main: Int, _ u: Users) -> [Int] {
    let g = guid(of: main), l = (copyList()[g] ?? []).filter { !u.edited.contains($0) } + (u.by[g] ?? [])
    return (l.filter { doc.edits[$0] == nil } + l.filter { doc.edits[$0] != nil }.sorted()).filter { kind($0) == "INSTANCE" && (try? load($0))?.symbol == g } }
  /// Changed records that mention an id. There can be tens of thousands, so several cores look.
  private func edited(naming id: Data) -> [Int] {
    let all = doc.edits.filter { !$0.value.isEmpty }.map { ($0.key, $0.value) }, size = 512, lock = NSLock(); var out: [Int] = []
    id.withUnsafeBytes { want in guard let w = want.baseAddress else { return }; DispatchQueue.concurrentPerform(iterations: (all.count + size - 1) / size) { c in
      let mine = all[c * size..<min(all.count, (c + 1) * size)].filter { $0.1.withUnsafeBytes { memmem($0.baseAddress!, $0.count, w, want.count) != nil } }.map(\.0); if !mine.isEmpty { lock.lock(); out += mine; lock.unlock() } } }; return out.sorted() }
  /// The copies of every component as the file came. Read once, on several cores, when a component first gets another size.
  private func copyList() -> [GUID: [Int]] {
    if let l = copiesInFile { return l }
    let type = Int32(truncatingIfNeeded: (try? typeID("INSTANCE")) ?? -1), n = doc.nodes.count, step = 4096, parts = (n + step - 1) / step, lock = NSLock(), nodes = doc.nodes, types = doc.columns.type; var found: [(Int, GUID)] = []
    doc.message.withUnsafeBytes { raw in guard n > 0, let b = raw.bindMemory(to: UInt8.self).baseAddress else { return }
      DispatchQueue.concurrentPerform(iterations: parts) { c in var out: [(Int, GUID)] = []
        for i in (c * step)..<min(n, (c + 1) * step) where types[i] == type { var r = Reader(b, count: nodes[i].upperBound, pos: nodes[i].lowerBound), g: GUID?
          g = (try? self.symbol(&r)) ?? nil; if let g { out.append((i, g)) } }
        lock.lock(); found += out; lock.unlock() } }
    let l = Dictionary(grouping: found.sorted { $0.0 < $1.0 }, by: \.1).mapValues { $0.map(\.0) }; copiesInFile = l; return l }
  /// A component got another size: copies that had its size get it too. Ones that were made wider or narrower stay as they are on that side.
  /// A copy with something of its own in it, such as its own words, is as large as what it holds, not as large as the component.
  /// Copies on the page in the window and on those this step reached.
  func inView(_ s: Step) -> [Int: Node] {
    var out: [Int: Node] = [:], todo: [Node] = shown.map { [$0] } ?? []; for t in s.props.values.map(\.node.top) where !todo.contains(where: { $0 === t }) { todo.append(t) }
    while let n = todo.popLast() { if n.p.type == "INSTANCE" { out[n.index] = n } else if n.loaded { todo += n.children } }; return out }
  /// `before`: the records the change itself was about. Copies that only got another name or link since then still have to grow.
  func grown(_ s: Step, _ before: Set<Int>) throws {
    guard before.count <= 5000 else { return }
    let were = recorder; recorder = s; defer { recorder = were }; var done = Set<Int>(), seen: [Int: Node]?, patched = Set<Int>(), known: Users?
    // A component can stay as large while something in it doesn't. That also comes about on the way, when a copy in it grows, so they are looked at again until nothing in them changes any more.
    var looked: [Int: [String]] = [:]
    func stay() throws -> Bool {
      var set: [Node] = []; for v in s.props.values where v.node.p.type == "TEXT" && !v.node.insideInstance && s.records[v.node.index] != nil && resized(v.p, v.node.p) { if let m = v.node.ancestor("SYMBOL"), m.arranges || v.node.inRow(of: m), !isGone(m.index), !set.contains(where: { $0 === m }), s.props[ObjectIdentifier(m)].map({ !resized($0.p, m.p) }) ?? true { set.append(m) } }
      for m in rearranged(s, resized) where !set.contains(where: { $0 === m }) { set.append(m) }
      let inside = stirred(s); for h in inside.values { if let m = h.ancestor("SYMBOL"), !m.insideInstance, !isGone(m.index), !set.contains(where: { $0 === m }), s.props[ObjectIdentifier(m)].map({ !resized($0.p, m.p) }) ?? true { set.append(m) } }
      var signs: [Int: [String]] = [:]; for v in s.props.values where !v.node.insideInstance && v.node.p.type != "SYMBOL" { if let m = v.node.ancestor("SYMBOL"), let z = v.node.p.size { signs[m.index, default: []].append("\(v.node.index) \(z.width) \(z.height)") } }
      for h in inside.values { if let m = h.ancestor("SYMBOL") { signs[m.index, default: []].append("\(h.index) in it \(doc.bytes(h.index).hashValue)") } }
      set = set.filter { looked[$0.index] != (signs[$0.index]?.sorted() ?? []) }; var did = !set.isEmpty
      // A variant can also show in the place of another one of its set, in an instance in an instance.
      for i in changedVariants(s) { if known == nil { known = usersNow() }; let sign = (signs[i]?.sorted() ?? []) + ["\((try? load(i))?.size ?? .zero)"]; guard looked[-1 - i] != sign else { continue }; looked[-1 - i] = sign
        for (c, l) in try outers(of: i, known!) { let list = l.filter { !before.contains($0) }; guard !list.isEmpty, case let main = try layer(c), let z = main.p.size else { continue }; did = true; if seen == nil { seen = inView(s) }; try grow(list, main, from: z, seen!, &patched, s, elsewhere: true) } }
      guard did else { return false }
      if set.count > 1, known == nil { known = usersNow() }
      for m in set.sorted(by: { $0.index < $1.index }) { looked[m.index] = signs[m.index]?.sorted() ?? []; let list = (known.map { users(of: m.index, $0) } ?? users(of: m.index)).filter { !before.contains($0) }; guard !list.isEmpty, let z = m.p.size else { continue }; if seen == nil { seen = inView(s) }; try grow(list, m, from: z, seen!, &patched, s) }
      return true }
    var rounds = 0; _ = try stay()
    // Components can hold copies of each other, so the inner ones go first and the ones around them are looked at again.
    while true {
      let all = s.props.values.filter { v in v.node.p.type == "SYMBOL" && !v.node.insideInstance && v.p.type == "SYMBOL" && !done.contains(v.node.index) && !isGone(v.node.index) && resized(v.p, v.node.p) }.sorted { $0.node.index < $1.node.index }; if all.isEmpty { rounds += 1; if rounds < 30, try stay() { continue }; return }
      let names = Set(all.map(\.node.index)); func holds(_ n: Node) -> Bool { n.children.contains { k in k.p.type == "INSTANCE" ? component(of: k).map(names.contains) == true : holds(k) } }
      if all.count > 1, known == nil { known = usersNow() }
      // Ones that hold none of the others go one after the other, until something in a component gets another size on the way.
      var turn = all.count == 1 ? all : all.filter { !holds($0.node) }; if turn.isEmpty { turn = [all[0]] }; let sizes = s.swelled
      for v in turn { if s.swelled != sizes { break }; let main = v.node; done.insert(main.index)
      let list = (known.map { users(of: main.index, $0) } ?? users(of: main.index)).filter { !before.contains($0) }; guard !list.isEmpty else { continue }
      if seen == nil { seen = inView(s) }
      try grow(list, main, from: v.p.size!, seen!, &patched, s) }
    }
  }
  /// Words of a copy's own that take their size from the component: nothing is written down where both are as large, or where only the letters in the component changed their look.
  private func inherits(_ path: [GUID], _ f: [String: Data], _ i: Int, _ words: Set<Int>, _ sizes: [Int: (Bool, Bool)]) throws -> Bool {
    guard words.contains(i) || sizes[i] != nil else { return false }; if restyled(i) { return true }
    return try sizes[i] != nil && !derived(f).contains { try $0.path == path && parts("NodeChange", $0.data).contains { $0.name == "size" } } }
  /// Whether this step changed the look of the letters in a text.
  private func restyled(_ i: Int) -> Bool {
    guard let r = making?.records[i], let now = doc.edits[i], let was = r.bytes ?? (i < doc.nodes.count ? doc.message.subdata(in: doc.nodes[i]) : nil), !was.isEmpty, let a = try? fields("NodeChange", was), let b = try? fields("NodeChange", now) else { return false }
    return a["styleIdForText"] != b["styleIdForText"] || Self.textFields.contains { a[$0] != b[$0] } }
  /// Whether a copy has something in its slots, or its component holds a copy that does.
  private func filled(_ i: Int, _ main: Node) -> Bool { !slotContents(doc.bytes(i)).isEmpty || main.isFilledCopy }
  /// Variants in which this step gave something another size, place or words, or that got another size themselves.
  private func changedVariants(_ s: Step) -> [Int] {
    var out = Set<Int>()
    for v in s.props.values where !v.node.insideInstance { let i = v.node.index; guard let m = v.node.p.type == "SYMBOL" ? v.node : v.node.ancestor("SYMBOL"), !m.insideInstance, !out.contains(m.index), !isGone(m.index) else { continue }
      if resized(v.p, v.node.p) || !arranges(v.node, like: v.p) || v.node.p.type == "TEXT" && s.records[i] != nil && (changed(i).words || restyled(i)) { out.insert(m.index) } }
    for v in s.lists.values where !v.node.insideInstance { if let m = v.node.p.type == "SYMBOL" ? v.node : v.node.ancestor("SYMBOL"), !m.insideInstance, !isGone(m.index) { out.insert(m.index) } }
    return out.filter { setOf($0) != nil }.sorted() }
  /// Copies in which an instance shows this variant though its record has another one of the set: a variable leads there, or it was picked in the copy. By the component they are copies of.
  /// They have the layers of this variant among what is worked out for them, as Figma leaves it, or say that they show it.
  private func outers(of i: Int, _ now: Users) throws -> [(main: Int, list: [Int])] {
    guard let set = setOf(i) else { return [] }; let keys = Set(try family(i).dropFirst().prefix(64).map(key)), me = guid(of: i), ids = keys.map { encoded(guid: $0) } + [encoded(guid: me)]; guard !keys.isEmpty else { return [] }
    var around = Set<Int>(), todo: [Int] = [], out: [(main: Int, list: [Int])] = []
    func holder(_ k: Int) -> Int? { var q: Int? = k, n = 0; while let c = q, n < 200 { if kind(c) == "SYMBOL" { return c }; q = byGUID[heads[c].parent]; n += 1 }; return nil }
    func note(_ l: [Int]) { for k in l { if let c = holder(k), around.insert(c).inserted { todo.append(c) } } }
    for u in inside(set) where u != i && kind(u) == "SYMBOL" { note(users(of: u, now)) }
    while let c = todo.popLast(), around.count < 4000 { let l = users(of: c, now); note(l); guard !l.isEmpty else { continue }
      let hit = try l.filter { k in guard says(k, ids) else { return false }; let f = try own(k); return try derived(f).contains { $0.path.count > 1 && keys.contains($0.path.last!) } || overrides(f).contains { e in try fields("NodeChange", e.data)["overriddenSymbolID"].map { try read($0) { try $0.guid() } } == me } }; if !hit.isEmpty { out.append((c, hit)) } }
    return out.sorted { $0.main < $1.main } }
  /// Instances in components in which this step gave something another size, place or letters, whether they are as large as before or not. What only looks different doesn't count.
  private func stirred(_ s: Step) -> [Int: Node] {
    var out: [Int: Node] = [:]
    for v in s.props.values where v.node.insideInstance { let o = v.p, n = v.node.p; guard let h = v.node.outer, out[h.index] == nil, !isGone(h.index), h.ancestor("SYMBOL") != nil else { continue }
      let a = o.transform ?? .identity, b = n.transform ?? .identity, words = n.type == "TEXT" && (o.text != n.text || o.fontSize != n.fontSize || o.font != n.font || o.glyphs?.count != n.glyphs?.count)
      if words || resized(o, n) || abs(a.tx - b.tx) + abs(a.ty - b.ty) > 0.01 || !arranges(v.node, like: o) { out[h.index] = h } }
    return out }
  private func resized(_ a: Props, _ b: Props) -> Bool { guard let a = a.size, let b = b.size else { return false }; return abs(a.width - b.width) + abs(a.height - b.height) > 0.01 }
  private struct Fresh { var strip: [(path: [GUID], deep: Bool)] = [], relay = Set<[GUID]>(), touched = Set<[GUID]>(), root = false, kept = false, moved = false, words: [(path: [GUID], def: GUID?)] = []; var isEmpty: Bool { touched.isEmpty && !root } }
  /// `elsewhere`: what changed isn't in this component, but in a variant that only these copies show.
  private func grow(_ list: [Int], _ main: Node, from a: CGSize, _ seen: [Int: Node], _ patched: inout Set<Int>, _ s: Step, elsewhere: Bool = false) throws {
    let b = main.p.size!, still = abs(a.width - b.width) + abs(a.height - b.height) <= 0.01, arranged = main.arranges ? Solver.agrees(main) : still
    // What this step changed in components, by record.
    var sizes: [Int: (Bool, Bool)] = [:], words = Set<Int>(), ways = Set(s.lists.values.map(\.node.index)); for i in patched { sizes[i] = (true, true) }
    for v in s.props.values where !v.node.insideInstance { let o = v.p, n = v.node.p, i = v.node.index
      if let x = o.size, let y = n.size, resized(o, n) { sizes[i] = (abs(x.width - y.width) > 0.01, abs(x.height - y.height) > 0.01) }
      if n.type == "TEXT", s.records[i] != nil, changed(i).words || restyled(i) { words.insert(i) }
      if !arranges(v.node, like: o) { ways.insert(i) } }
    let inside = Set(stirred(s).keys)
    // Often only words changed, right in the component. Then a copy's record says whether it has its own, and its layers aren't needed.
    let whole = arranged ? try fresh(main.index, [:], [], sizes, words, ways, inside) : Fresh(), plain = arranged && !elsewhere && !whole.root && whole.words.count == whole.touched.count && whole.words.allSatisfy { $0.path.count == 1 }
    var texts: [[GUID]: Int] = [:]; if plain { for i in words.union(sizes.keys) where kind(i) == "TEXT" { texts[[try key(i)]] = i } }
    var plans: [(i: Int, size: CGSize, fresh: Fresh?)] = [], around: [Node] = [], met = Set<ObjectIdentifier>()
    for i in list {
      let p = try load(i), k = p.factor ?? 1; guard let z = p.size else { continue }
      let across = abs(z.width - a.width * k) < 0.05, down = abs(z.height - a.height * k) < 0.05, size = CGSize(width: across ? b.width * k : z.width, height: down ? b.height * k : z.height)
      var plan: Fresh?
      if arranged, try abs(k - 1) < 1e-6 || !filled(i, main) { let f = try own(i), over = try overrides(f); if !(across && down) || !over.isEmpty || f["componentPropAssignments"] != nil {
        let own = try plain && whole.words.allSatisfy { w in try over.contains { e in try e.path == w.path && parts("NodeChange", e.data).contains { $0.name == "textData" } } || w.def.map { try given($0, to: [], by: f, over) } == true }
        plan = try own && !whole.words.contains { try inherits($0.path, f, texts[$0.path] ?? -1, words, sizes) } ? Fresh() : try fresh(i, f, over, sizes, words, ways, inside)
        // The component is as large as before, so only copies whose own words took theirs from it need a look, and those with sizes or places of their own beside what changed: these were worked out for the old one.
        if still, !plan!.kept, !plan!.moved, try plan!.touched.isEmpty || !derived(f).contains(where: { e in try parts("NodeChange", e.data).contains { $0.name == "size" || $0.name == "transform" } || e.path.count > 1 && plan!.strip.contains { x in x.deep && e.path.count > x.path.count && e.path.starts(with: x.path) } }) { continue }
        // Only its own words were in the way of the change: it is right as it is, unless the component got a size by hand.
        let n = try layer(i), fixed = CGSize(width: n.hugs(0) ? z.width : size.width, height: n.hugs(1) ? z.height : size.height); if plan!.isEmpty, fixed == z { continue }
        plans.append((i, fixed, plan)) } }
      if plan == nil { if still || size == z { continue }; plans.append((i, size, nil)) }
      if let q = seen[i]?.parent, met.insert(ObjectIdentifier(q)).inserted { around.append(q) } }
    guard !plans.isEmpty else { return }
    // A component can have tens of thousands of copies. Ones without anything of their own don't need to be looked at, so several cores write their records.
    let letters = try Set(words.map(key)), part = 128; var out = [Result<Data?, Error>?](repeating: nil, count: plans.count); let f = try own(main.index); _ = try load(main.index)
    if plans.count > 8 { out.withUnsafeMutableBufferPointer { o in nonisolated(unsafe) let o = o; DispatchQueue.concurrentPerform(iterations: (plans.count + part - 1) / part) { c in autoreleasepool { for k in c * part..<min(plans.count, (c + 1) * part) where plans[k].fresh == nil { let (i, z, _) = plans[k]; o[k] = Result { try rewritten(i, z, z.width == b.width && z.height == b.height ? letters : [], f) } } } } } }
    s.records.reserveCapacity(s.records.count + plans.count); s.hosts.reserveCapacity(s.hosts.count + plans.count); s.props.reserveCapacity(s.props.count + plans.count); doc.edits.reserveCapacity(doc.edits.count + plans.count)
    var spare: [Props] = []; spare.reserveCapacity(plans.count); defer { Leftovers.drop(spare); spare = [] }
    try fitted(around, s) { for (k, (i, size, plan)) in plans.enumerated() {
      if let r = out[k], let d = try r.get() { patched.insert(i)
        if let n = seen[i] { note(n, s); hold(n, s); n.p.size = size; n.p.fillGeo = nil; n.p.strokeGeo = nil; n.dirty() } else { note(i, s) }
        doc.edits[i] = d; if let c = cache.removeValue(forKey: i) { spare.append(c) }; tables[i] = nil; reshaped[i] = nil; continue }
      note(i, s); patched.insert(i); var z = size
      if let plan {
        if !plan.strip.isEmpty { try relist(i) { _, d in d = try d.map { e in guard plan.strip.contains(where: { x in e.path == x.path || x.deep && e.path.starts(with: x.path) }) else { return e }; return Change(path: e.path, data: try rewrite("NodeChange", e.data, ["size": nil as Data?, "transform": nil as Data?, "fillGeometry": nil as Data?, "strokeGeometry": nil as Data?].merging(plan.relay.contains(e.path) ? [:] : ["derivedTextData": nil as Data?]) { $1 })) } } }
        var n = try layer(i)
        if !plan.relay.isEmpty { var l: [Node] = []; try walk(n) { k, path, _ in if plan.relay.contains(path) { l.append(k) } }; var laid: [([GUID], [String: Data?])] = []; for k in l { try relay(k, into: { laid.append(($1, $2)) }) }
          try relist(i) { _, b in for (path, ch) in laid { try set(&b, path, ch) } }; n = try layer(i) }
        var touched = plan.root ? [n] : []; try walk(n) { k, path, _ in if plan.touched.contains(path) { touched.append(k) } }
        try Reflow(self, s).arrange(n, n.hugs(0) ? nil : size.width, n.hugs(1) ? nil : size.height, touched: touched); z = n.p.size ?? size
      } else if var d = try own(i)["derivedSymbolData"].map(changes) {
        // What was worked out for the old size goes; the component's own layers have it right.
        let mine = try ownTexts(i), letters = z.width == b.width && z.height == b.height ? letters : []
        for k in d.indices where !mine.contains(d[k].path) { d[k].data = try rewrite("NodeChange", d[k].data, ["size": nil as Data?, "transform": nil as Data?, "fillGeometry": nil as Data?, "strokeGeometry": nil as Data?].merging(d[k].path.last.map(letters.contains) == true ? ["derivedTextData": nil as Data?] : [:]) { $1 }) }; try patch(i, ["derivedSymbolData": encoded(list: d.map(\.data))]) }
      if let n = seen[i] { try setSize(n, z, s); hold(n, s) } else if plan == nil { try patch(i, ["size": encoded(z.width, z.height), "fillGeometry": nil as Data?, "strokeGeometry": nil as Data?]) } } }
  }
  /// The record of a copy that takes over the new size of its component, or nil if it has something of its own. Changes nothing, so any thread can do it while nobody writes.
  private func rewritten(_ i: Int, _ z: CGSize, _ letters: Set<GUID>, _ main: [String: Data]) throws -> Data? {
    let d = doc.bytes(i), f = try few(d); guard f["componentPropAssignments"] == nil, try overrides(f).isEmpty else { return nil }
    var ch: [String: Data?] = ["size": encoded(z.width, z.height), "fillGeometry": nil as Data?, "strokeGeometry": nil as Data?]; let own = ch
    if let list = f["derivedSymbolData"] { var l = try changes(list)
      for k in l.indices { l[k].data = try rewrite("NodeChange", l[k].data, ["size": nil as Data?, "transform": nil as Data?, "fillGeometry": nil as Data?, "strokeGeometry": nil as Data?].merging(l[k].path.last.map(letters.contains) == true ? ["derivedTextData": nil as Data?] : [:]) { $1 }) }
      ch["derivedSymbolData"] = encoded(list: l.map(\.data)) }
    // Its component's own look only matters where these fields are part of one.
    let out = try rewrite("NodeChange", d, ch); return own.contains { Self.looks.contains($0.key) && ($0.value != nil || main[$0.key] != nil) } ? try alsoOwn(i, out, own, f, main: main) : out }
  /// The three fields of a copy that tell whether it has something of its own.
  private func few(_ d: Data) throws -> [String: Data] {
    guard let def = doc.schema.index["NodeChange"] else { throw FigError.badSchema("NodeChange") }; let plan = doc.schema.plan, names = ["componentPropAssignments", "derivedSymbolData", "symbolData"], ids = names.map { doc.schema.defs[def].id($0) ?? -1 }; var out: [String: Data] = [:]
    return try read(d) { r in while true { let id = try r.varuint(); if id == 0 { return out }; let s = r.pos; try r.skip(plan, plan.op(def, id)); if let k = ids.firstIndex(of: id) { out[names[k]] = Data(bytes: r.base + s, count: r.pos - s) } } } }
  /// Every layer in a copy with its path in the copy's record, and the path of the copy it is in. Contents of a layer come before the layer.
  private func walk(_ n: Node, _ at: [GUID] = [], _ f: (Node, [GUID], [GUID]) throws -> Void) throws {
    for k in n.children { let path = at + [try key(k)]; if !showsSlot(k) { try walk(k, k.p.type == "INSTANCE" ? path : at, f) }; try f(k, path, at) } }
  /// Texts in a copy that have their own words or their own style there.
  private func ownTexts(_ i: Int) throws -> Set<[GUID]> {
    let f = try own(i), over = try overrides(f); guard !over.isEmpty || f["componentPropAssignments"] != nil else { return [] }; var out = Set<[GUID]>()
    try walk(layer(i)) { k, path, near in if k.p.type == "TEXT", try saying(k, path, near, f, over) != (false, false) { out.insert(path) } }; return out }
  private func saying(_ t: Node, _ path: [GUID], _ near: [GUID], _ f: [String: Data], _ over: [Change]) throws -> (words: Bool, style: Bool) {
    var words = false, style = false; for e in over where e.path == path { for x in try parts("NodeChange", e.data) { if x.name == "textData" { words = true } else if Self.textFields.contains(x.name) || x.name == "styleIdForText" { style = true } } }
    if !words, let d = linked(t, "TEXT_DATA") { words = try given(d, to: near, by: f, over) }; return (words, style) }
  /// What in a copy has to be taken from the changed component, and which layers in it are different for that.
  private func fresh(_ i: Int, _ f: [String: Data], _ over: [Change], _ sizes: [Int: (Bool, Bool)], _ words: Set<Int>, _ ways: Set<Int>, _ inner: Set<Int>) throws -> Fresh {
    var out = Fresh(), own: [[GUID]] = [], new: [[GUID]] = []; let n = try layer(i)
    func inside(_ l: [[GUID]], _ p: [GUID]) -> Bool { l.contains { $0.count > p.count && $0.starts(with: p) } }
    try walk(n) { k, path, near in
      if ways.contains(k.index) || k.p.type == "INSTANCE" && component(of: k).map(ways.contains) == true { out.touched.insert(path); out.moved = true }
      let z = sizes[k.index] ?? (k.p.type == "INSTANCE" && k.p.swapped != nil && k.p.swapped != k.p.symbol ? component(of: k).flatMap { sizes[$0] } : nil)     // another variant than its record has
      if k.p.type == "TEXT" { let (w, style) = try saying(k, path, near, f, over); if w { own.append(path); if try inherits(path, f, k.index, words, sizes) { out.touched.insert(path); out.relay.insert(path); out.kept = true } } else if words.contains(k.index) || z != nil { new.append(path); out.touched.insert(path); out.strip.append((path, false)); out.words.append((path, linked(k, "TEXT_DATA"))); if style { out.relay.insert(path) } }; return }
      // An instance in the component as large as before, with something in it that isn't. What was worked out for that in a copy goes, unless the copy has words of its own there.
      if z == nil, k.p.type == "INSTANCE", inner.contains(k.index) { out.touched.insert(path); if !inside(own, path), !inside(new, path) { out.strip.append((path, true)); new.append(path) } }
      guard let z else { return }
      // A layer as large as its contents is worked out from them. A copy whose contents didn't change here has other words in the component itself.
      if z.0 && !k.hugs(0) && !k.fills(0) || z.1 && !k.hugs(1) && !k.fills(1) { out.touched.insert(path); out.moved = true; out.strip.append((path, false)); new.append(path) }
      else if k.p.type == "INSTANCE", !inside(own, path), !inside(new, path) { out.touched.insert(path); out.strip.append((path, true)); new.append(path) } }
    if ways.contains(component(of: n) ?? i) { out.root = true; out.moved = true }; return out }
}
