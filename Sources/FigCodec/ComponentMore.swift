import Foundation
import CoreGraphics

/// How often components are used. Read in one go, away from the main thread.
public struct ComponentUses {
  /// Copies of each component, by the component's id; and components a copy or a property could show instead.
  var direct: [GUID: Int] = [:], named = Set<GUID>()
}

/// More of what people do with components: properties of copies inside a copy, the order of things, notes, pushing changes back, and replacing.
extension Scene {
  // MARK: Copies inside a copy that show their properties outside
  func shows(_ n: Node) -> Bool { n.p.type == "INSTANCE" && (try? merged(n))?["propsAreBubbled"] == Data([1]) }
  /// Copies inside copy `n` whose properties can be set at `n`, in the order of the layers.
  public func exposed(_ n: Node) -> [Node] {
    guard n.p.type == "INSTANCE" else { return [] }; var out: [Node] = []
    func go(_ p: Node) { for k in p.children { if k.p.type == "INSTANCE" { if out.count < 60, shows(k) { out.append(k); go(k) } } else if k.hasChildren { go(k) } } }
    go(n); return out }
  /// Whether copies in a main component can show their properties outside, and whether this one does.
  public func exposure(_ n: Node) -> Bool? { guard n.p.type == "INSTANCE", !n.insideInstance, n.ancestor("SYMBOL") != nil, knows("NodeChange", "propsAreBubbled") else { return nil }; return shows(n) }
  public func expose(_ n: Node, _ on: Bool) throws -> Step { try step { s in note(n, s); try patch(n.index, ["propsAreBubbled": on ? Data([1]) : nil]); reload(n) } }

  // MARK: Preferred parts
  /// Which components a property offers first. Reads the file, so not for the main thread.
  public func preferred(_ n: Int, _ id: GUID) -> [Int] {
    let home = listHome(n), up = defs(n).first { $0.id == id }?.up ?? id
    guard let d = ((try? fields(home, ["componentPropDefs"]))?["componentPropDefs"] as? [[String: Any]])?.first(where: { ($0["id"] as? String).flatMap(Self.guid) == up }), let l = (d["preferredValues"] as? [String: Any])?["instanceSwapValues"] as? [[String: Any]], !l.isEmpty else { return [] }
    let keys = l.compactMap { $0["key"] as? String }, all = partKeys(Set(keys)); return keys.compactMap { all[$0] } }
  /// A component that no page of the file shows, as one of a list.
  public func alone(_ i: Int) -> Library.Component { .init(node: i, name: title(i), page: -1, place: "", variants: kind(i) == "SYMBOL" ? 0 : inside(i).filter { kind($0) == "SYMBOL" }.count, picture: standard(i)) }
  func partKeys(_ want: Set<String>) -> [String: Int] {
    var out: [String: Int] = [:]
    for i in 0..<total() where out.count < want.count && !isGone(i) { let k = kind(i); guard k == "SYMBOL" || k == "FRAME" else { continue }
      if let key = partKey(i), want.contains(key), out[key] == nil { out[key] = i } }
    return out }
  func partKey(of i: Int) -> String? { partKey(i) }
  private func partKey(_ i: Int) -> String? {
    if inFile(i), doc.edits[i] == nil { var k: String?; try? doc.visit(i) { f, r in if f.name == "componentKey" || (f.name == "key" && k == nil) { let s = try r.string(); if !s.isEmpty { k = s } } }; return k }
    guard let f = try? own(i), let d = f["componentKey"] ?? f["key"] else { return nil }; return (try? read(d) { try $0.string() }).flatMap { $0.isEmpty ? nil : $0 } }

  // MARK: Order
  /// Moves a property one place up or down in the list.
  public func moveProperty(_ n: Node, _ id: GUID, by d: Int) throws -> Step {
    guard let h = mainHome(n) else { throw Refusal(message: "Properties belong to a main component") }
    let l = mainProperties(n).map(\.id); guard let at = l.firstIndex(of: id), l.indices.contains(at + d) else { return Step() }
    var order = l; order.swapAt(at, at + d)
    let now = Dictionary(defs(h.index).map { ($0.id, $0.order) }, uniquingKeysWith: { a, _ in a }); var keys = l.map { now[$0] ?? "" }; if Set(keys).count != keys.count { keys = keys.indices.map { Self.mark($0) } }
    let place = Dictionary(uniqueKeysWithValues: zip(order, keys))
    return try step { s in note(h, s)
      let new = try items("ComponentPropDef", own(h.index)["componentPropDefs"]).map { d -> Data in guard let g = try fields("ComponentPropDef", d)["id"].map({ try read($0) { try $0.guid() } }), let k = place[g] else { return d }; return try rewrite("ComponentPropDef", d, ["sortPosition": encoded(text: k)]) }
      try patch(h.index, ["componentPropDefs": encoded(list: new)]) } }
  /// Moves a variant property, or one of its values, one place up or down.
  public func moveAxis(_ n: Node, _ axis: String, by d: Int) throws -> Step {
    try rework(n) { g in guard let k = g.axes.firstIndex(where: { $0.name == axis }), g.axes.indices.contains(k + d) else { return [:] }
      g.axes.swapAt(k, k + d); for i in g.variants.indices { g.variants[i].values.swapAt(k, k + d) }; return [:] } }
  public func moveValue(_ n: Node, _ axis: String, _ value: String, by d: Int) throws -> Step {
    try rework(n) { g in guard let k = g.axes.firstIndex(where: { $0.name == axis }), let v = g.axes[k].values.firstIndex(of: value), g.axes[k].values.indices.contains(v + d) else { return [:] }; g.axes[k].values.swapAt(v, v + d); return [:] } }
  /// Variants of a set that say the same, so that only one of them can be reached.
  public func conflicts(_ n: Node) -> [Node] {
    guard isVariantSet(n), let g = try? grid(n.index) else { return [] }; let by = Dictionary(grouping: g.variants, by: \.values).filter { $0.value.count > 1 }, l = Set(by.values.flatMap { $0.map(\.index) })
    return n.children.filter { l.contains($0.index) } }

  // MARK: Notes
  /// What people are told about a component, and where to read more.
  public func about(_ n: Node) -> (note: String, link: String)? {
    guard !n.insideInstance, n.p.type == "SYMBOL" || isVariantSet(n), let f = try? own(n.index) else { return nil }
    let link = (try? items("SymbolLink", f["symbolLinks"]).first.flatMap { try fields("SymbolLink", $0)["uri"] }.map { try read($0) { try $0.string() } }) ?? nil
    return ((try? f["symbolDescription"].map { try read($0) { try $0.string() } }) ?? nil ?? "", link ?? "") }
  public func describe(_ n: Node, note text: String? = nil, link: String? = nil) throws -> Step {
    try step { s in note(n, s); var ch: [String: Data?] = [:]
      if let text { ch["symbolDescription"] = .some(text.isEmpty ? nil : encoded(text: text)) }
      if let link { ch["symbolLinks"] = .some(link.isEmpty ? nil : encoded(list: [try rewrite("SymbolLink", Data([0]), ["uri": encoded(text: link)])])) }
      try patch(n.index, ch.filter { knows("NodeChange", $0.key) }); reload(n) } }

  // MARK: Making several at once
  /// Each layer becomes a component of its own.
  public func makeComponents(_ nodes: [Node]) throws -> (Step, [Node]) {
    let l = tops(nodes); guard !l.isEmpty else { throw Refusal(message: "Select a layer first") }; var made: [Node] = []
    let s = try recorded { for n in l { made.append(n.p.type == "SYMBOL" ? n : try makeComponent([n]).1) } }; return (s, made) }
  /// Plain layers become the variants of one new set.
  public func makeSet(_ nodes: [Node]) throws -> (Step, Node) {
    var set: Node!; let s = try recorded { set = try combine(makeComponents(nodes).1).1 }; return (s, set) }

  // MARK: Changing the main component from a copy
  /// Gives a copy's own changes to its component. Every other copy follows, and this one has nothing of its own left. Changes further down belong to other components and stay.
  public func push(_ n: Node) throws -> Step {
    guard n.p.type == "INSTANCE", !n.insideInstance, let main = component(of: n) else { throw Refusal(message: "Select an instance first") }
    guard case .page = mainPlace(main) else { throw Refusal(message: "The main component isn't in this file") }
    let selfWays = try selves(main), all = differences(n).filter { $0.def != nil ? $0.path.isEmpty : selfWays.contains($0.path) || $0.path.count == 1 }
    guard !all.isEmpty else { throw Refusal(message: "This instance has no changes its main component could take") }
    let given = properties(n), over = try overrides(own(n.index)), keys = Dictionary(try family(main).map { (try key($0), $0) }, uniquingKeysWith: { a, _ in a })
    return try recorded { let (homes, find) = try reachable([main]); defer { withExtendedLifetime(homes) {} }
      guard let top = find(main) else { throw Refusal(message: "The main component isn't in this file") }
      func target(_ i: Int) -> Node? { if i == main { return top }; var chain: [Int] = [], k: Int? = i; while let q = k, q != main { chain.insert(q, at: 0); k = parent(q) }; return chain.reduce(top as Node?) { n, i in n?.children.first { $0.index == i } } }
      for d in all { if let g = d.def { if let p = given.first(where: { $0.id == g }), let v = p.value { _ = try setStandard(top, defs(main).first { $0.id == g }?.up ?? g, v) }; continue }
        guard let e = over.first(where: { $0.path == d.path }), let i = selfWays.contains(d.path) ? main : d.path.last.flatMap({ keys[$0] }), let t = target(i) else { continue }
        let f = try fields("NodeChange", e.data)
        _ = try step { s in let l = [t, t.parent].compactMap { $0 }; watch(l, s)
          if d.fields.contains("overriddenSymbolID"), let to = try f["overriddenSymbolID"].map({ try read($0) { try $0.guid() } }).flatMap({ byGUID[$0] }) { note(t, s); hold(t, s); try exchange(t, to); try renew(t) }
          var ch: [String: Data?] = [:]; for k in d.fields where !["overriddenSymbolID", "componentPropAssignments", "guidPath"].contains(k) { ch[k] = f[k] }
          // Ties to variables go along with the values they decide.
          let codes = d.fields.reduce(into: Set<Int>()) { $0.formUnion(Bound.fields[$1] ?? []) }; if !codes.isEmpty { ch.merge(try taken(over: f, codes, by: own(t.index))) { $1 } }
          // Modes it has for other collections stay, and one that the instance took back goes.
          if let v = ch["variableModeBySetMap"], let v { ch["variableModeBySetMap"] = .some(try modesInForce(own(t.index)["variableModeBySetMap"], v)) }
          let size = ch.removeValue(forKey: "size") ?? nil
          if !ch.isEmpty { try place(t, ch, s) }
          if let size { let z = try read(size) { CGSize(width: try $0.float(), height: try $0.float()) }; if t.p.type != "TEXT" { try setSize(t, z, s) } }
          if t.p.type == "TEXT", d.what.hasPrefix("Text") { note(t, s); try write(t, textModel(t)) }
          try refit(l, s) } }
      _ = try reset(n, differences(n).filter { x in all.contains { $0.path == x.path && $0.what == x.what && $0.def == x.def } }) } }
  /// The layers for some records: the ones in the window where they are there, or else ones built for this. Keep the first part until all is done.
  func reachable(_ l: [Int]) throws -> ([Node], (Int) -> Node?) {
    // What was put into slots lies on a page out of sight.
    var apart: [Int: Node] = [:]; func slotted(_ i: Int) throws -> Node? { guard let c = slotWay(i) else { return nil }; if apart[c[0]] == nil { apart[c[0]] = try layer(c[0]) }; var n = apart[c[0]]; for k in c.dropFirst() { n = n?.children.first { $0.index == k } }; return n }
    var pages: [Int: Node] = [:]; let want = Dictionary(grouping: l.compactMap { i in climb(i).map { (i, $0) } }, by: { $0.1.page })
    for (p, m) in want { if let shown, self.pages.indices.contains(p), shown.index == self.pages[p] { pages[p] = shown; continue }
      let page = try emptyPage(p).0; page.children = try Set(m.compactMap { $0.1.chain.reversed().dropFirst().first }).sorted().map { try layer($0) }; pages[p] = page }
    return (Array(pages.values), { i in guard let c = self.climb(i) else { return try? slotted(i) }; var n = pages[c.page]; for k in c.chain.reversed().dropFirst() { n = n?.children.first { $0.index == k } }; return n }) }

  public func isVariants(_ i: Int) -> Bool { kind(i) == "FRAME" && (try? isSet(i)) == true }

  // MARK: Uses
  /// The layers from what was put into a slot down to `i`. nil if `i` is in no slot.
  func slotWay(_ i: Int) -> [Int]? {
    var c = [i], k = i; while let p = parent(k), c.count < 200 { if isGone(k) { return nil }; if kindNumber(p) == canvasKind { return kind(k) == "FRAME" && (try? fields("NodeChange", doc.bytes(k))["isSlotContent"]) == Data([1]) ? c.reversed() : nil }; c.append(p); k = p }; return nil }
  private var canvasKind: Int { (try? typeID("CANVAS")) ?? -1 }
  /// Whether a layer is on a page people see, or in a slot. `known` remembers the outermost layers met before.
  private func isSeen(_ i: Int, _ known: inout [Int: Bool], _ canvas: Int) -> Bool {
    var k = i, n = 0; while let p = parent(k), n < 200 { if kindNumber(p) == canvas { if pages.contains(p) { return true }; if let b = known[k] { return b }; let b = slotWay(k) != nil; known[k] = b; return b }; k = p; n += 1 }; return false }
  /// Goes through the whole file. Each `turn` is a short piece of work, so that whoever needs the document in between gets it.
  public func componentUses(turn: (() -> Void) -> Void = { $0() }) -> ComponentUses {
    var out = ComponentUses(), from = 0, more = true
    while more { turn { let to = min(total(), from + 32768); componentUses(from..<max(from, to), &out); more = to < total(); from = to } }; return out }
  private func componentUses(_ all: Range<Int>, _ out: inout ComponentUses) {
    guard !all.isEmpty else { return }; let step = 2048, parts = (all.count + step - 1) / step, gate = NSLock(), copy = (try? typeID("INSTANCE")) ?? -1, canvas = canvasKind; var sum = ComponentUses()
    DispatchQueue.concurrentPerform(iterations: parts) { c in var n: [GUID: Int] = [:], names = Set<GUID>(), known: [Int: Bool] = [:], seen = true
      func look(_ r: inout Reader) throws { try each(.NodeChange, &r) { f, r in switch f {
        case .symbolData: try each(.SymbolData, &r) { f, r in if f == .symbolID { let g = try r.guid(); if seen { n[g, default: 0] += 1 } else { names.insert(g) } } else if f == .symbolOverrides { for _ in 0..<(try r.varuint()) { try each(.NodeChange, &r) { f, r in if f == .overriddenSymbolID { names.insert(try r.guid()) } else if f == .componentPropAssignments { try given(&r) } } } } }
        case .componentPropAssignments: try given(&r)
        case .overriddenSymbolID: names.insert(try r.guid())
        default: break } } }
      func given(_ r: inout Reader) throws { for _ in 0..<(try r.varuint()) { try each(.ComponentPropAssignment, &r) { f, r in if f == .varValue { try each(.VariableData, &r) { f, r in if f == .value { try each(.VariableAnyValue, &r) { f, r in if f == .symbolIdValue { try each(.SymbolId, &r) { f, r in if f == .guid { names.insert(try r.guid()) } } } } } } } } } }
      for i in all.lowerBound + c * step..<min(all.upperBound, all.lowerBound + (c + 1) * step) where kindNumber(i) == copy && !isGone(i) { seen = isSeen(i, &known, canvas)
        if let d = doc.edits[i] { try? d.withUnsafeBytes { raw in var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: raw.count); try look(&r) } }
        else if inFile(i) { try? doc.message.withUnsafeBytes { raw in let at = doc.nodes[i]; var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: at.upperBound, pos: at.lowerBound); try look(&r) } } }
      gate.lock(); sum.direct.merge(n, uniquingKeysWith: +); sum.named.formUnion(names); gate.unlock() }
    out.direct.merge(sum.direct, uniquingKeysWith: +); out.named.formUnion(sum.named) }
  private func parts(of i: Int) -> [Int] { kind(i) == "SYMBOL" ? [i] : inside(i).filter { kind($0) == "SYMBOL" } }
  /// Copies of a component, or of all variants of a set.
  /// The color of the section around each of these layers, by layer. One without a section, or in a section without a plain color, is left out.
  public func grounds(_ l: [Int]) -> [Int: [CGFloat]] {
    var known: [Int: [CGFloat]?] = [:], out: [Int: [CGFloat]] = [:]
    for i in l { var k = byGUID[heads[i].parent], d = 0
      while let q = k, d < 200, kind(q) != "SECTION" { k = byGUID[heads[q].parent]; d += 1 }; guard let q = k, kind(q) == "SECTION" else { continue }
      if known[q] == nil { let raw = doc.bytes(q); known[q] = .some((try? raw.withUnsafeBytes { b -> [CGFloat]? in var r = Reader(b.bindMemory(to: UInt8.self).baseAddress!, count: b.count)
        guard let p = try props(&r, raw).fills?.last(where: { $0.visible }), p.type == 0, p.opacity > 0.99 else { return nil }; return p.color }) ?? nil) }
      if let c = known[q] ?? nil, c.count >= 3 { out[i] = c } }
    return out }
  public func copies(of i: Int, _ u: ComponentUses) -> Int { parts(of: i).reduce(0) { $0 + (u.direct[guid(of: $1)] ?? 0) } }
  /// Whether nothing in the file shows this component or could be switched to it.
  public func isUnused(_ i: Int, _ u: ComponentUses) -> Bool { copies(of: i, u) == 0 && !parts(of: i).contains { u.named.contains(guid(of: $0)) } }
  /// The copies themselves, as records.
  public func copyRecords(of i: Int) -> [Int] {
    let want = Set(parts(of: i).map { guid(of: $0) }), copy = (try? typeID("INSTANCE")) ?? -1, canvas = canvasKind; var known: [Int: Bool] = [:]
    return (0..<total()).filter { i in guard kindNumber(i) == copy, !isGone(i), isSeen(i, &known, canvas), let p = try? load(i), let g = p.swapped ?? p.symbol else { return false }; return want.contains(g) } }

  /// Shows another component wherever `old` is used. Variants are matched by their values. Changes in the copies carry over to layers of the same name.
  public func replaceUses(of old: Int, with new: Int, progress: (Int) -> Bool = { _ in true }) throws -> (step: Step, done: Int, left: Int) {
    struct Stopped: Error {}; let into = parts(of: new), grid = into.map { Dictionary(Self.variant(title($0)), uniquingKeysWith: { a, _ in a }) }; guard let first = into.first, !parts(of: old).contains(first) else { throw Refusal(message: "Choose another component") }
    func match(_ i: Int) -> Int { let v = Self.variant(title(i)); guard into.count > 1, !v.isEmpty else { return first }; let score = grid.map { g in v.filter { g[$0.0] == $0.1 }.count }; return into[score.firstIndex(of: score.max()!)!] }
    let l = copyRecords(of: old); guard !l.isEmpty else { throw Refusal(message: "This component isn't used anywhere") }; var done = 0, left = 0, n = 0, filled = Set<GUID>()
    do { let s = try recorded { let (homes, find) = try reachable(l); defer { withExtendedLifetime(homes) {} }
        for i in l { n += 1; if n % 8 == 0, !progress(n) { throw Stopped() }; guard let k = find(i), let was = component(of: k) else { left += 1; continue }
          do { _ = try swap(k, to: match(was)); done += 1; if self.climb(i) == nil, let c = self.slotWay(i) { filled.insert(self.guid(of: c[0])) } } catch is Refusal { left += 1 } }
        // Copies on the page in the window show what is in their slots.
        func look(_ n: Node) throws { for k in n.children { if k.p.type == "INSTANCE" { if k.p.assigns?.values.contains(where: { $0.guid.map(filled.contains) == true }) == true, let r = self.recorder { self.note(k, r); self.hold(k, r); try self.renew(k) } } else if k.hasChildren { try look(k) } } }
        if !filled.isEmpty, let shown = self.shown { try look(shown) } }
      return (s, done, left) } catch is Stopped { throw CancellationError() } }
}
