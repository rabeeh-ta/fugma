import Foundation
import CoreGraphics

/// Adding, renaming, copying, removing and ordering pages, and undo that outlives a change of page.
extension Node {
  /// Layer indices from the page down to this layer.
  public var path: [Int] { var o: [Int] = [], k: Node? = self; while let q = k, q.p.type != "CANVAS" { o.append(q.index); k = q.parent }; return o.reversed() }
}

extension Scene {
  func isPage(_ i: Int) -> Bool { kind(i) == "CANVAS" }
  private var root: GUID { pages.first.map { heads[$0].parent } ?? 0 }
  /// The pages people can see, in order. Read again after a step touches one.
  func findPages() {
    var homes: [GUID] = []; for p in pages { let g = heads[p].parent; if !homes.contains(g) { homes.append(g) } }
    let found = (homes.isEmpty ? [0] : homes).flatMap { kids[$0] ?? [] }.filter { isPage($0) && !isGone($0) && (try? load($0))?.visible != false }
    if !found.isEmpty { pages = found }
  }
  public func pageBackground(_ i: Int) -> [CGFloat]? { (try? load(i))?.background }

  /// A page or layer and everything below it.
  public func everything(in i: Int) -> [Int] { family(i) }

  // MARK: Undo

  /// Runs any mix of edits as one step.
  public func recorded(_ a: Archive? = nil, _ f: () throws -> Void) throws -> Step {
    try step(a) { s in let was = recorder; recorder = s; defer { recorder = was }; try f(); if !s.arriving.isEmpty { let l = unique(s.arriving); s.arriving = []; try refit(l, s) }; was?.absorb(s) } }
  /// Steps keep the layers they changed, and with them everything inside. When a page is left they keep only records.
  public func loosenSteps() { for s in steps.allObjects { s.loosen() } }
  public func loosen(_ s: Step) { s.loosen() }
  /// The same for steps that know layers of this page as it was read for one view. Another view has layers of its own.
  public func loosenSteps(on page: Node) { for s in steps.allObjects where !s.isLoose && s.knows(page) { s.loosen() } }
  /// Whether a step was made in another view of the file, so that its layers aren't the ones shown here.
  public func isForeign(_ s: Step, to page: Node) -> Bool { !s.isLoose && s.hasLayers && !s.knows(page) }
  /// The page record above a layer, whether or not any of them are still there.
  private func home(_ i: Int) -> Int { var k = i, n = 0; while n < 512, !isPage(k), let up = byGUID[heads[k].parent] { k = up; n += 1 }; return k }
  private func top(_ i: Int) -> Int { var k = i, n = 0; while n < 512, let up = byGUID[heads[k].parent], !isPage(up) { k = up; n += 1 }; return k }
  /// Pages whose layers a step changed, and pages that came back or were added by it.
  public func reach(_ s: Step) -> (pages: Set<Int>, back: [Int], listed: Bool) {
    var touched = Set<Int>(), back: [Int] = [], listed = false
    for (i, r) in s.records { if isPage(i) { listed = true; if r.bytes?.isEmpty == true, !isGone(i) { back.append(i) } } else { touched.insert(home(i)) } }
    // What followed a style only counts on the page that is shown.
    if !s.spreads.isEmpty, let h = shown?.index, s.plain.keys.contains(where: { home($0) == h }) { touched.insert(h) }
    return (touched, back.sorted { (pages.firstIndex(of: $0) ?? 0) < (pages.firstIndex(of: $1) ?? 0) }, listed)
  }
  /// The path to something a step changed on this page, or to what is left around it.
  public func trail(_ s: Step, on page: Int) -> [Int]? {
    for (i, _) in s.records.sorted(by: { $0.key < $1.key }) where !isPage(i) && home(i) == page {
      var way: [Int] = [], k = i, n = 0; while n < 512, !isPage(k) { way.insert(k, at: 0); guard let up = byGUID[heads[k].parent] else { break }; k = up; n += 1 }
      way = Array(way.prefix { !isGone($0) }); if !way.isEmpty { return way } }
    return nil
  }
  /// Brings the layers on screen up to date after a step that no longer knows them. Only the top layers it touched are built again.
  /// Returns the top layers that were replaced, before and after.
  public func renew(_ page: Node, after s: Step) throws -> (old: [Node], new: [Node]) {
    var tops = Set<Int>()
    for (i, r) in s.records where !isPage(i) { if home(i) == page.index { tops.insert(top(i)) }
      if let up = byGUID[r.parent], home(up) == page.index { tops.insert(isPage(up) ? i : top(up)) } }
    if !s.spreads.isEmpty { for i in s.plain.keys where home(i) == page.index { tops.insert(top(i)) } }
    page.p = try load(page.index)
    let have = Dictionary(page.children.map { ($0.index, $0) }, uniquingKeysWith: { a, _ in a }), list = kids[heads[page.index].guid] ?? []
    let new = try list.map { i in tops.contains(i) ? try layer(i) : try have[i] ?? layer(i) }, stay = Set(new.map(ObjectIdentifier.init)), old = page.children.filter { !stay.contains(ObjectIdentifier($0)) }, was = Set(page.children.map(ObjectIdentifier.init))
    page.children = new; try refollow(s, on: page); return (old, new.filter { !was.contains(ObjectIdentifier($0)) })
  }

  // MARK: Changing pages

  private func present(_ i: Int) throws { guard pages.contains(i) else { throw Refusal(message: "That page isn't there any more") } }
  private static func clean(_ s: String) -> String { s.replacingOccurrences(of: "\0", with: "").split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces) }
  /// "Page 4", or the next number nobody uses.
  public var freeName: String { let used = Set(pages.map(title)); var n = pages.count + 1; while used.contains("Page \(n)") { n += 1 }; return "Page \(n)" }
  /// A position in the page list, in front of the `at`th page once `moving` is taken out.
  private func spot(_ at: Int, moving: Int? = nil) -> String {
    let rest = (kids[root] ?? []).filter { $0 != moving }, shown = pages.filter { $0 != moving }
    let k = at < shown.count ? rest.firstIndex(of: shown[max(at, 0)]) ?? rest.count : shown.last.flatMap { rest.firstIndex(of: $0) }.map { $0 + 1 } ?? rest.count
    return orders(rest, k, 1)[0] }

  /// Adds an empty page. `at` is its place in the list.
  public func addPage(_ name: String, at: Int) throws -> (Step, Int) {
    let id = fresh(), up = root, key = spot(at), type = try typeID("CANVAS"); var made = -1, one = Writer(), color = Writer(), g = Writer(), ty = Writer(), nm = Writer()
    one.float(1); for v in pages.indices.contains(at - 1) ? (pageBackground(pages[at - 1]).map { $0.prefix(3) + [1] }) ?? Blank.ground(dark: false) + [1] : Blank.ground(dark: false) + [1] { color.float(v) }
    let n = Self.clean(name); g.uint(Int(id >> 32)); g.uint(Int(id & 0xffffffff)); ty.uint(type); nm.string(n.isEmpty ? freeName : n)
    // The fields every page has in files made elsewhere.
    let b = try rewrite("NodeChange", Data([0]), ["guid": g.d, "phase": Data([0]), "parentIndex": parentField(up, key), "type": ty.d, "name": nm.d, "visible": Data([1]), "opacity": one.d, "transform": matrix(.identity), "backgroundOpacity": one.d, "backgroundColor": color.d, "backgroundEnabled": Data([1])])
    let s = try step { s in made = insert(b, Head(guid: id, parent: up, order: key, type: type, name: n), s); listRecords([made]) }
    findPages(); return (s, made)
  }
  public func renamePage(_ i: Int, _ name: String) throws -> Step {
    try present(i); let n = Self.clean(name); guard !n.isEmpty else { throw Refusal(message: "A page needs a name") }
    return try step { s in guard n != title(i) else { return }; var w = Writer(); w.string(n); note(i, s); try patch(i, ["name": w.d]) }
  }
  /// Moves a page so that it becomes number `to` in the list.
  public func movePage(_ i: Int, to: Int) throws -> Step {
    try present(i); let to = min(max(to, 0), pages.count - 1); guard pages.firstIndex(of: i) != to else { return Step() }
    let key = spot(to, moving: i), s = try step { s in note(i, s); try patch(i, ["parentIndex": parentField(heads[i].parent, key)]); unlist([i]); setHeadOrder(i, key); listRecords([i]) }
    findPages(); return s
  }
  /// Moves pages together, in the order of the list. `at` is the place of the first one among the pages that stay.
  public func movePages(_ l: [Int], to at: Int) throws -> Step {
    for i in l { try present(i) }; let mine = Set(l), moving = pages.filter(mine.contains), stay = pages.filter { !mine.contains($0) }, at = min(max(at, 0), stay.count); var new = stay; new.insert(contentsOf: moving, at: at); guard new != pages else { return Step() }
    let rest = (kids[root] ?? []).filter { !mine.contains($0) }, k = at < stay.count ? rest.firstIndex(of: stay[at]) ?? rest.count : stay.last.flatMap { rest.firstIndex(of: $0) }.map { $0 + 1 } ?? rest.count, keys = orders(rest, k, moving.count)
    let s = try step { s in for (i, key) in Swift.zip(moving, keys) { note(i, s); try patch(i, ["parentIndex": parentField(heads[i].parent, key)]); unlist([i]); setHeadOrder(i, key); listRecords([i]) } }
    findPages(); return s
  }
  public func renamePages(_ l: [(page: Int, name: String)]) throws -> Step { try recorded { for x in l { _ = try renamePage(x.page, x.name) } } }
  public func deletePages(_ l: [Int]) throws -> Step {
    for i in l { try present(i) }; guard Set(l).count < pages.count else { throw Refusal(message: "A file needs at least one page") }
    let s = try recorded { for i in l { _ = try deletePage(i) } }; findPages(); return s
  }
  /// Removes a page with everything on it. Its main components go out of sight instead, so that copies on other pages, or in other components, keep what they show.
  public func deletePage(_ i: Int) throws -> Step {
    try present(i); guard pages.count > 1 else { throw Refusal(message: "A file needs at least one page") }
    let s = try step { s in
      if hasComponents(i) { try shelve(mainsIn(i), s) }
      note(i, s); let all = family(i).dropFirst(); s.plain.reserveCapacity(all.count)
      for k in all { s.plain[k] = .some(doc.edits[k]) }
      unlist([i]); for k in all { doc.edits[k] = Data(); cache[k] = nil; tables[k] = nil }; doc.edits[i] = Data(); cache[i] = nil }
    findPages(); return s
  }
  public func hasComponents(_ i: Int) -> Bool { let t = typeNames.first { $0.value == "SYMBOL" }?.key; return family(i).contains { heads[$0].type == t && !isGone($0) } }

  /// A page whose name is only a line stands for a line in the list.
  public static func isDivider(named s: String) -> Bool { let t = s.trimmingCharacters(in: .whitespaces); return t.isEmpty || t.allSatisfy { "-–—_=·•".contains($0) } }
  /// Adds a copy made by `PageCopy`, right after the original.
  public func add(_ c: PageCopy) throws -> (Step, Int) {
    guard let at = pages.firstIndex(of: c.page), let done = c.done else { throw Refusal(message: "That page isn't there any more") }
    let key = spot(at + 1); var made = -1, nm = Writer(); let old = title(c.page), name = Self.isDivider(named: old) ? old : "Copy of " + old; nm.string(name)
    let s = try step { s in
      var list: [Int] = []; list.reserveCapacity(done.count)
      for (k, r) in done.enumerated() {
        if k == 0 { var h = r.head; h.order = key; h.name = name; h.parent = root
          made = insert(try rewrite("NodeChange", r.bytes, ["parentIndex": parentField(root, key), "name": nm.d]), h, s); list.append(made); continue }
        // What a slot holds lies on the page out of sight, which stays when the copy goes.
        if c.isApart(k) { list.append(insert(r.bytes, r.head, s)); continue }
        // Nothing but this step can remove these, so their place in the lists never has to be undone.
        let i = doc.addSlot(); appendHead(r.head); s.plain[i] = Data(); doc.edits[i] = r.bytes; list.append(i) }
      listRecords(list) }
    findPages(); return (s, made)
  }
}

/// A copy of a whole page. Taken with the document to yourself, then made anywhere, as a page can hold thousands of layers.
public final class PageCopy: @unchecked Sendable {
  let page: Int; private let scene: Scene, all: [Int], edits: [Data?], heads: Scene.Heads, names: [GUID: GUID], apart: Int, orders: [Int: String]
  fileprivate(set) var done: [(bytes: Data, head: Scene.Head)]?
  public init(_ s: Scene, _ p: Int) throws {
    // What the slots of its instances hold is copied too, so that no two instances ever share it.
    var l = s.family(p), more: [Int] = [], seen = Set<Int>(), k = 0; apart = l.count
    if s.usesSlots { let copy = try s.typeID("INSTANCE"); while k < l.count { let i = l[k]; k += 1; guard Int(s.heads[i].type) == copy else { continue }
      for g in s.slotContents(s.doc.bytes(i)) { if let c = s.byGUID[g], !s.isGone(c), seen.insert(c).inserted { more.append(c); l += s.family(c) } } } }
    var keys: [Int: String] = [:]; for (up, c) in Dictionary(grouping: more, by: { s.heads[$0].parent }) { for (i, o) in Swift.zip(c, s.newOrders(inRecord: up, c.count)) { keys[i] = o } }; orders = keys
    scene = s; page = p; all = l; heads = s.heads; edits = all.map { s.doc.edits[$0] }; let h = heads
    names = Dictionary(all.map { (h[$0].guid, s.fresh()) }, uniquingKeysWith: { a, _ in a })
  }
  func isApart(_ k: Int) -> Bool { k >= apart }
  /// Paths into a component name its layers by their keys, and those stay the same.
  private final class Renamer: Carrier { var names: [GUID: GUID] = [:]; override func guid(_ g: GUID, _ field: String) throws -> GUID { field == "guids" ? g : names[g] ?? g } }
  /// What says that a component was published. A new one wasn't.
  private static let published = ["componentKey", "key", "publishID", "publishFile", "publishedVersion", "sourceLibraryKey", "sharedSymbolReference", "ancestorPathBeforeDeletion"]
  /// Links between layers of the page point inside the copy; all others stay as they are.
  /// Main components become new ones, and the instances on the copy belong to those. Their layers answer to the same keys as before, so that what an instance changes still finds its layer.
  public func make() throws {
    let r = Renamer(scene.doc.schema, scene.doc.schema); r.names = names; let node = scene.doc.schema.index["NodeChange"]!
    let main = try scene.typeID("SYMBOL"), frame = try scene.typeID("FRAME"); var inMain = Set<GUID>()
    done = try all.enumerated().map { k, i in
      let src = edits[k] ?? scene.doc.message.subdata(in: scene.doc.nodes[i]); var h = heads[i]; let was = h.guid, type = Int(h.type), isMain = type == main, owned = isMain || inMain.contains(h.parent); if owned { inMain.insert(was) }
      h.guid = names[was]!; h.parent = names[h.parent] ?? h.parent; if let o = orders[i] { h.order = o }
      let b = try src.withUnsafeBytes { raw in var q = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: raw.count), w = Writer(); try r.value(node, "", &q, &w, 0); return w.d }
      var ch: [String: Data?] = ["overrideKey": nil as Data?]; if orders[i] != nil { ch["parentIndex"] = scene.parentField(h.parent, h.order) }
      if owned { let key = try scene.fields("NodeChange", src)["overrideKey"].map { try scene.read($0) { try $0.guid() } }; ch["overrideKey"] = encoded(guid: key.flatMap { $0 == .max ? nil : $0 } ?? was) }
      if isMain || type == frame, let f = try? scene.fields("NodeChange", b), isMain || f["isStateGroup"] == Data([1]) {
        for n in Self.published where f[n] != nil { ch[n] = .some(nil) }; let id = encoded(text: Scene.name(names[was]!)); for n in ["sharedSymbolVersion", "userFacingVersion"] where f[n] != nil { ch[n] = id } }
      return (try scene.rewrite("NodeChange", b, ch), h) }
  }
}

/// Finds out whether other pages show components that live on a page. Taken with the document to yourself, then run anywhere.
public final class PageUse: @unchecked Sendable {
  private let scene: Scene, family: Set<Int>, wanted: Set<GUID>, heads: Scene.Heads, edits: [Int: Data], map: GUIDMap, pages: Set<Int>, count: Int
  public init(_ s: Scene, _ p: Int) {
    scene = s; let all = s.family(p), t = s.typeNames.first { $0.value == "SYMBOL" }?.key, h = s.heads
    wanted = Set(all.filter { h[$0].type == t && !s.isGone($0) }.map { h[$0].guid }); family = wanted.isEmpty ? [] : Set(all); heads = h; edits = s.doc.edits; map = s.byGUID; pages = Set(s.pages); count = h.count }
  /// Names of pages that would lose something.
  public func run() -> [String] {
    guard !wanted.isEmpty, let node = scene.doc.schema.index["NodeChange"], let guid = scene.doc.schema.index["GUID"] else { return [] }
    let schema = scene.doc.schema, type = scene.typeNames.first { $0.value == "INSTANCE" }?.key ?? -1
    // Types that can hold an id somewhere inside; everything else is stepped over.
    var holds = Set([guid]), grew = true
    while grew { grew = false; for (i, d) in schema.defs.enumerated() where d.kind != .enumeration && !holds.contains(i) && d.fields.contains(where: { holds.contains($0.type) }) { holds.insert(i); grew = true } }
    let has = holds
    func look(_ t: Int, _ r: inout Reader) throws -> Bool {
      if t == guid { return wanted.contains(try r.guid()) }
      let d = schema.defs[t]; var hit = false
      func one(_ f: Field) throws { guard has.contains(f.type), f.name != "derivedSymbolData" else { try schema.skip(f, &r); return }
        for _ in 0..<(f.isArray ? try r.varuint() : 1) { if try look(f.type, &r) { hit = true } } }
      if d.kind == .structure { for f in d.fields { try one(f) } } else { while true { let id = try r.varuint(); if id == 0 { break }; try one(schema.field(t, id)) } }
      return hit }
    let step = 4096, parts = (count + step - 1) / step, lock = NSLock(); var found = Set<Int>()
    DispatchQueue.concurrentPerform(iterations: parts) { c in
      var out = Set<Int>()
      for i in c * step..<min(count, (c + 1) * step) {
        guard (i < scene.doc.nodes.count ? Int(scene.doc.columns.type[i]) : heads[i].type) == type, !family.contains(i) else { continue }
        let hit: Bool? = edits[i].map { d in d.isEmpty ? false : (try? d.withUnsafeBytes { raw in var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: raw.count); return try look(node, &r) }) ?? false }
          ?? (try? scene.doc.message.withUnsafeBytes { raw in let at = scene.doc.nodes[i]; var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: at.upperBound, pos: at.lowerBound); return try look(node, &r) })
        guard hit == true else { continue }
        var k = i, n = 0; while n < 512, !pages.contains(k), let up = map[heads[k].parent] { k = up; n += 1 }
        if pages.contains(k) { out.insert(k) } }
      lock.lock(); found.formUnion(out); lock.unlock()
    }
    return found.sorted().map(scene.title)
  }
}
