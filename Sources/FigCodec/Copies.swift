import Foundation
import CoreGraphics

/// Keeping copies on the page up to date with their component, and with their own changes.
extension Scene {
  /// Builds a copy again. Layers that are still there stay the same objects, so a selection survives. Contents that were never looked at stay unbuilt.
  /// With `fold`, layers inside are forgotten until something draws them, which keeps a component with hundreds of copies quick to change.
  func renew(_ h: Node, fold: Bool = false) throws {
    func box() -> CGRect { h.extent.applying(h.toPage) }
    let was = box(); if !fold { tables[h.index] = nil }; let f = try again(h); if !fold { tables[h.index] = nil }; if fold { if h.loaded { Leftovers.drop(h.children) }; h.children = []; h.p = f.p; h.hasChildren = f.hasChildren; h.cachedExtent = nil; h.loader = f.loader } else { adopt(h, f) }; h.dirty(); renewed.append(Renewed(h.top, was.union(box())))
    if renewed.count > 4000 { fewer() }
  }
  /// The same for a copy that itself looks as before, and only has something in it that changed: its contents are built when somebody looks.
  func empty(_ h: Node, _ old: inout [[Node]]) {
    let area = h.extent.applying(h.toPage), i = h.index; if h.loaded { old.append(h.children) }
    guard let main = component(of: h) else { return }; let count = inside(main).count; h.children = []; guard count > 0 else { renewed.append(Renewed(h.top, area)); return }
    var made: Node?; h.hasChildren = true
    h.loader = (count, { [weak self] k in guard let self else { throw FigError.truncated }; if made == nil { made = try self.layer(i) }; guard let l = made?.loader, k < l.count else { throw FigError.truncated }; return try l.make(k) })
    renewed.append(Renewed(h.top, area)); if renewed.count > 4000 { fewer() }
  }
  /// With thousands of areas, the earlier ones become a few large ones. None may get lost, or old pictures would stay.
  private func fewer() {
    var out: [Renewed] = []
    for part in stride(from: 0, to: 2000, by: 100) { let from = out.count
      for r in renewed[part..<part + 100] where !r.rect.isNull && r.root != nil { if out.count > from, out[out.count - 1].root === r.root { out[out.count - 1].rect = out[out.count - 1].rect.union(r.rect) } else { out.append(r) } } }
    renewed.replaceSubrange(0..<2000, with: out)
  }
  private func adopt(_ o: Node, _ f: Node) {
    o.p = f.p; o.slotted = f.slotted; o.insideInstance = f.insideInstance; o.hasChildren = f.hasChildren; o.cachedExtent = nil; o.touch()
    guard o.loaded else { o.loader = f.loader; o.dirty(); return }
    let old = o.children, new = f.children
    if old.count == new.count, zip(old, new).allSatisfy({ $0.index == $1.index }) { for (a, b) in zip(old, new) { adopt(a, b) } }
    else { var spare = Dictionary(grouping: old, by: \.index); o.children = new.map { n in guard let k = spare[n.index]?.popLast() else { return n }; adopt(k, n); return k } }
  }

  /// The main components a record is part of. A record that is one itself counts unless only its place or name changed.
  private func mains(_ i: Int, _ was: Step.Record?) -> [Int] {
    func up(_ i: Int?) -> Int? { var k = i, n = 0; while let c = k, n < 200 { if kind(c) == "SYMBOL" { return c }; k = holders[guid(of: c)] ?? parent(c); n += 1 }; return nil }
    if kind(i) == "SYMBOL" {
      if let t = was?.type, typeNames[t] != "SYMBOL" { return [] }     // it has just become one
      let place: [String: Data?] = ["transform": nil as Data?, "parentIndex": nil as Data?, "name": nil as Data?, "ancestorPathBeforeDeletion": nil as Data?, "componentPropDefs": nil as Data?, "variantPropSpecs": nil as Data?], now = doc.bytes(i)
      let old = was.flatMap { $0.bytes ?? (i < doc.nodes.count ? doc.message.subdata(in: doc.nodes[i]) : nil) }
      if now.isEmpty { return [] }; if let old, !old.isEmpty, let a = try? rewrite("NodeChange", old, place), let b = try? rewrite("NodeChange", now, place), a == b { return [] }
      return [i] }
    return Array(Set([up(i), up(was.flatMap { byGUID[$0.parent] })].compactMap { $0 }))
  }
  /// Copies on a page that show any of these components, at any depth. Only looks at what has been built; the rest is read fresh when needed.
  func copies(of mains: Set<Int>, on page: Node) -> [Node] {
    // Compared by id, so that nothing has to be looked up for every layer on the page.
    let ids = Set(mains.map { guid(of: $0) }.filter { byGUID[$0].map(mains.contains) == true }), one = ids.count == 1 ? ids.first : nil; guard !ids.isEmpty else { return [] }
    func uses(_ n: Node) -> Bool {
      if n.p.type == "INSTANCE", let s = n.p.swapped ?? n.p.symbol, one.map({ $0 == s }) ?? ids.contains(s) { return true }
      return n.hasChildren && n.loaded && n.children.contains(where: uses) }
    // Large pages have hundreds of thousands of layers, so several cores look, each at some of the branches.
    var out: [Node] = [], tops = [page], deep = 0
    while deep < 8, tops.count < 2000 { deep += 1; var next: [Node] = []; for n in tops { if n.p.type == "INSTANCE" { next.append(n) } else if n.loaded { next += n.children } }; tops = next }
    let lock = NSLock(), parts = min(tops.count, 256); guard parts > 0 else { return [] }
    DispatchQueue.concurrentPerform(iterations: parts) { c in
      var mine: [Node] = []
      for k in stride(from: c, to: tops.count, by: parts) { var todo = [tops[k]]; while let n = todo.popLast() { if n.p.type == "INSTANCE" { if uses(n) { mine.append(n) } } else if n.loaded { todo += n.children } } }
      if !mine.isEmpty { lock.lock(); out += mine; lock.unlock() } }
    return out
  }
  /// Splits copies into ones in view and ones that can wait a moment.
  func sorted(_ l: [Node], _ view: CGRect) -> (now: [Node], later: [Node]) {
    var far = [Bool](repeating: false, count: l.count); let step = 512
    far.withUnsafeMutableBufferPointer { b in nonisolated(unsafe) let b = b; DispatchQueue.concurrentPerform(iterations: (l.count + step - 1) / step) { c in for i in (c * step)..<min(l.count, (c + 1) * step) { b[i] = !l[i].extent.applying(l[i].toPage).intersects(view) } } }
    return (l.indices.filter { !far[$0] }.map { l[$0] }, l.indices.filter { far[$0] }.map { l[$0] })
  }
  /// Brings one copy up to date. `free` copies are not in use, so their contents are only built again when somebody looks.
  func refresh(_ h: Node, free: Bool, own changed: Bool, _ old: inout [[Node]]) throws { if free, !changed { empty(h, &old) } else { try renew(h, fold: free) } }
  /// Works on copies out of view that still show their component as it was. What they get is always read fresh, so it doesn't matter what happened since. True when there are more.
  @discardableResult public func catchUp(for seconds: Double = .infinity) -> Bool {
    guard !waiting.isEmpty else { return false }; let end = Date().addingTimeInterval(min(seconds, 1e6)), tied = remembered(); var old: [[Node]] = [], n = 0
    while let h = waiting.popLast() { n += 1; try? refresh(h, free: held?(h) == false && !tied.contains(ObjectIdentifier(h)), own: true, &old); if n % 32 == 0, Date() > end { break } }
    if !old.isEmpty { Leftovers.drop(old) }; return !waiting.isEmpty
  }
  /// After a component changed: its copies on the page change with it.
  func follow(_ s: Step) throws {
    if s.arranged, !Self.followsAlways { tables = [:]; return }
    guard let q = try following(s) else { return }; let (texts, keys) = (q.texts, q.keys)
    var roots: [Node] = []; for n in [shown].compactMap({ $0 }) + s.props.values.map(\.node.top) + s.lists.values.map(\.node.top) + s.tops where n.p.type == "CANVAS" && !roots.contains(where: { $0 === n }) { roots.append(n) }
    // Replacing works on layers of its own beside the ones in the window: each copy is done once, on the page in the window if it is built there.
    var seen = Set<Int>(), old: [[Node]] = []; defer { if !old.isEmpty { Leftovers.drop(old) } }
    for r in roots {
      var all = copies(of: q.mains, on: r); if !seen.isEmpty { all.removeAll { seen.contains($0.index) } }; let many = all.count > 40, tied = many ? remembered() : [], pulse = Memo.of(self)?.pulse
      s.hosts.reserveCapacity(s.hosts.count + all.count); for h in all { hold(h, s); if roots.count > 1, h.loaded { seen.insert(h.index) } }
      if s.aside, r !== shown { try rearrange(all, q, s); continue }
      try reline(all, s)
      if all.count > 300, r === shown, texts.isEmpty, let view = near?() { let l = sorted(all, view); all = l.now; waiting += l.later }
      for (k, h) in all.enumerated() {
        if keys != nil, k % 256 == 0 { Memo.of(self)?.fill(all[k..<min(all.count, k + 256)].map(\.index)) }
        try pulse?(); if texts.isEmpty || keys == nil && !says(h.index, q.ids) { let free = held?(h) == false && (doc.edits[h.index] == nil || many && !tied.contains(ObjectIdentifier(h))); try refresh(h, free: free, own: component(of: h).map { s.records[$0] != nil } ?? true, &old); continue }
        let words = try wordy(h, texts, keys), keep = words || doc.edits[h.index] != nil || held?(h) != false
        try renew(h, fold: !keep); if words { try reword(h, texts, s) } } }
  }
  /// The components a step changed, and the texts in it that read differently now.
  struct Following { let mains: Set<Int>, texts: Set<Int>, keys: [GUID: [Int]]?, ids: [Data] }
  /// For tests: goes through all copies after any replacement, and keeps all pages until then.
  nonisolated(unsafe) public static var followsAlways = false
  func following(_ s: Step) throws -> Following? {
    // Many of the records may be copies side by side, whose way up is the same.
    var mains = Set<Int>(), ups = Set<GUID>(); let one = (try? typeID("SYMBOL")) ?? -1
    for (i, r) in s.records { if kindNumber(i) != one, r.type != one, parentID(i) == r.parent, !ups.insert(r.parent).inserted { continue }; mains.formUnion(self.mains(i, r)) }
    guard !mains.isEmpty else { return nil }
    let text = (try? typeID("TEXT")) ?? -1, all = s.records.keys.filter { kindNumber($0) == text }; look(changedOf: all); let texts = Set(all.filter { changed($0).words })
    // With many texts, each copy's list is read once instead of being searched for every one of them.
    let keys = texts.count < 24 ? nil : Dictionary(try texts.map { (try key($0), [$0]) }, uniquingKeysWith: +), ids = keys == nil ? try texts.map { encoded(guid: try key($0)) } : []
    return Following(mains: mains, texts: texts, keys: keys, ids: ids)
  }
  /// Compares many records with the file on several cores.
  private func look(changedOf l: [Int]) {
    let l = l.filter { reshaped[$0] == nil && doc.edits[$0] != nil }; guard l.count > 200 else { return }; let step = 64, e = doc.edits
    var out = [(words: Bool, shape: Bool)](repeating: (false, false), count: l.count)
    out.withUnsafeMutableBufferPointer { b in nonisolated(unsafe) let b = b; DispatchQueue.concurrentPerform(iterations: (l.count + step - 1) / step) { c in autoreleasepool { for i in c * step..<min(l.count, (c + 1) * step) { b[i] = differs(l[i], e[l[i]]!) } } } }
    for (i, c) in zip(l, out) { reshaped[i] = c } }
  /// Copies on layers that are not in the window: only what has to be written for them counts, not how they look.
  func rearrange(_ all: [Node], _ q: Following, _ s: Step) throws {
    guard !q.texts.isEmpty else { return }; let pulse = Memo.of(self)?.pulse
    for (k, h) in all.enumerated() {
      if q.keys != nil, k % 256 == 0 { Memo.of(self)?.fill(all[k..<min(all.count, k + 256)].map(\.index)) }
      try pulse?(); guard q.keys != nil || says(h.index, q.ids), try wordy(h, q.texts, q.keys) else { continue }
      try renew(h); try reword(h, q.texts, s) } }
  /// Whether a record mentions any of these ids at all.
  private func says(_ i: Int, _ keys: [Data]) -> Bool {
    func look(_ b: UnsafeRawPointer?, _ n: Int) -> Bool { guard let b else { return false }; return keys.contains { k in k.withUnsafeBytes { memmem(b, n, $0.baseAddress!, $0.count) != nil } } }
    if let e = doc.edits[i] { return e.withUnsafeBytes { look($0.baseAddress, $0.count) } }; let r = doc.nodes[i]; return doc.message.withUnsafeBytes { look($0.baseAddress.map { $0 + r.lowerBound }, r.count) } }
  /// Whether a copy has its own arrangement of one of these texts, and not its own words.
  func wordy(_ h: Node, _ texts: Set<Int>, _ keys: [GUID: [Int]]?) throws -> Bool {
    let f = try own(h.index); guard let d = f["derivedSymbolData"] else { return false }; let set = f["componentPropAssignments"]
    func free(_ i: Int) throws -> Bool { try !(load(i).refs ?? []).contains { r in r.field == "TEXT_DATA" && set?.range(of: encoded(guid: r.def)) != nil } }
    if let keys { return try derived(f).contains { e in try e.path.last.flatMap { keys[$0] }?.contains(where: free) == true } }
    return try texts.contains { i in try d.range(of: encoded(guid: key(i))) != nil && free(i) }
  }
  /// Copies that arranged this text for themselves, because they are narrower or styled differently, arrange it again.
  func reword(_ h: Node, _ texts: Set<Int>, _ s: Step) throws {
    var mine = Set<[GUID]>(); for e in try derived(own(h.index)) where try parts("NodeChange", e.data).contains(where: { $0.name == "derivedTextData" }) { mine.insert(e.path) }
    guard !mine.isEmpty else { return }; var todo = h.loaded ? h.children : [], hit = false, write: [([GUID], [String: Data?])] = []
    while let n = todo.popLast() { if n.loaded { todo += n.children }
      if texts.contains(n.index), let at = try? spot(n), mine.contains(at.path) { hit = true; if (try? relay(n, into: { write.append(($1, $2)) })) != true { write.append((at.path, ["derivedTextData": nil as Data?, "size": nil as Data?])) } } }
    if hit { note(h.index, s); try relist(h.index) { _, b in for (path, ch) in write { try set(&b, path, ch) } } }
    if hit { try renew(h) }
  }
  /// Direct edits, outside a step, report here. `i` is a record that changed or got or lost a layer.
  func followed(_ i: Int, _ near: Node) { guard recorder == nil else { return }; let s = Step(); s.records[i] = .init(bytes: Data(), parent: 0, order: ""); s.props[ObjectIdentifier(near)] = (near, near.p); try? follow(s) }

  /// After undo on a page that was built anew: copies elsewhere on it show components the step changed. Their records are right already.
  func refollow(_ s: Step, on page: Node) throws {
    var l = Set<Int>(); for (i, r) in s.records { l.formUnion(mains(i, r)) }; if !s.spreads.isEmpty { for i in s.plain.keys { l.formUnion(mains(i, nil)) } }
    if !l.isEmpty { for h in copies(of: l, on: page) { try renew(h, fold: held?(h) == false) } }
  }

  // MARK: What a copy worked out from the component as it was
  private static let wording: Set<String> = ["textData", "size", "styleIdForText", "textAlignHorizontal", "textAlignVertical", "textAutoResize"]
  private static let shaping: Set<String> = ["size", "strokeWeight", "strokeAlign", "borderStrokeWeightsIndependent", "borderTopWeight", "borderRightWeight", "borderBottomWeight", "borderLeftWeight", "cornerRadius", "rectangleTopLeftCornerRadius", "rectangleTopRightCornerRadius", "rectangleBottomLeftCornerRadius", "rectangleBottomRightCornerRadius", "vectorData", "arcData", "count", "starInnerScale", "booleanOperation", "strokeCap", "strokeJoin", "miterLimit", "dashPattern"]
  private func differs(_ i: Int, _ now: Data) -> (words: Bool, shape: Bool) {
    guard i < doc.nodes.count, !now.isEmpty, let a = try? fields("NodeChange", doc.message.subdata(in: doc.nodes[i])), let b = try? fields("NodeChange", now) else { return (false, false) }
    func any(_ k: Set<String>) -> Bool { k.contains { a[$0] != b[$0] } }
    return (any(Self.wording.union(Self.textFields)), any(Self.shaping))
  }
  /// Whether a record's text or outline differs from the file it was opened from.
  func changed(_ i: Int) -> (words: Bool, shape: Bool) {
    if let c = reshaped[i] { return c }; guard let e = doc.edits[i] else { return (false, false) }
    let c = differs(i, e); reshaped[i] = c; return c
  }
  func outdated(_ i: Int, _ s: Scope, _ d: inout Props, _ refs: [PropRef]?, _ assigns: [GUID: PropValue]?) {
    guard s.host < 0 || doc.edits[s.host] == nil else { return }     // a copy changed since then has been worked out again
    let c = changed(i); if c.shape { d.fillGeo = nil; d.strokeGeo = nil }
    if c.words, d.glyphs != nil, s.over[s.path]?.text == nil, !(refs ?? []).contains(where: { $0.field == "TEXT_DATA" && assigns?[$0.def]?.text != nil }) { d.glyphs = nil; d.decorations = nil; d.size = nil }
  }
  /// For writing the file: copies that nobody touched still hold letters and outlines worked out from the old component. They are left out,
  /// so whoever opens the file uses the component's. Only reads what never changes, so it can run beside editing.
  func tidied(_ c: FigDocument.Changes) throws -> FigDocument.Changes {
    let n = doc.nodes.count, types = Dictionary(typeNames.map { ($0.value, Int32(truncatingIfNeeded: $0.key)) }, uniquingKeysWith: { a, _ in a })
    guard let symbol = types["SYMBOL"], let copy = types["INSTANCE"] else { return c }
    var ids: GUIDMap?, todo: [GUID: [(main: GUID, words: Bool, shape: Bool, prop: GUID?, lengths: Set<String>)]] = [:]
    for (i, d) in c.edits where i < n && !d.isEmpty && doc.columns.type[i] != copy {
      if ids == nil { ids = GUIDMap(doc.columns.guid) }
      var k: Int? = i, steps = 0; while let q = k, doc.columns.type[q] != symbol, steps < 200 { k = ids![doc.columns.parent[q]]; steps += 1 }
      guard let main = k, doc.columns.type[main] == symbol else { continue }
      let r = differs(i, d), f = try fields("NodeChange", d), old = try fields("NodeChange", doc.message.subdata(in: doc.nodes[i])), far = Self.worked.filter { old[$0] != f[$0] }; guard r.words || r.shape || !far.isEmpty else { continue }
      let p = try read(d) { try props(&$0, d) }, key = p.overrideKey ?? doc.columns.guid[i]
      todo[key, default: []].append((doc.columns.guid[main], r.words, r.shape, p.refs?.first { $0.field == "TEXT_DATA" }?.def, far)) }
    guard !todo.isEmpty else { return c }
    var edits = c.edits
    for i in 0..<n where doc.columns.type[i] == copy && edits[i]?.isEmpty != true { try autoreleasepool {
      // One that was changed here has had its letters and outlines worked out again since.
      let mine = edits[i], d = mine ?? doc.message.subdata(in: doc.nodes[i]), f = try fields("NodeChange", d); guard f["derivedSymbolData"] != nil else { return }
      var list = try derived(f), hit = false; let main = try f["symbolData"].flatMap { try fields("SymbolData", $0)["symbolID"] }.map { try read($0) { try $0.guid() } }; var over: [Change]?
      for k in list.indices { guard let last = list[k].path.last, let t = todo[last]?.first(where: { list[k].path.count > 1 || $0.main == main }) else { continue }
        var ch: [String: Data?] = [:], has = Set(try parts("NodeChange", list[k].data).map(\.name)); for x in t.lengths where has.contains(x) { ch[x] = .some(nil) }
        has.formIntersection(mine == nil ? ["fillGeometry", "strokeGeometry", "derivedTextData", "size"] : [])
        if t.shape { for x in ["fillGeometry", "strokeGeometry"] where has.contains(x) { ch[x] = .some(nil) } }
        if t.words, has.contains("derivedTextData") {
          if over == nil { over = try overrides(f) }
          let says = try over!.contains { e in try e.path == list[k].path && parts("NodeChange", e.data).contains { $0.name == "textData" } }, set = t.prop.map { d.range(of: encoded(guid: $0)) != nil } ?? false
          if !says, !set { ch["derivedTextData"] = .some(nil); if has.contains("size") { ch["size"] = .some(nil) } } }
        if !ch.isEmpty { list[k].data = try rewrite("NodeChange", list[k].data, ch); hit = true } }
      if hit { edits[i] = try rewrite("NodeChange", d, ["derivedSymbolData": encoded(list: list.map(\.data))]) } } }
    return FigDocument.Changes(edits: edits, added: c.added, blobs: c.blobs)
  }

  // MARK: Copying and deleting main components
  /// A new copy of a component, as a record. It has no place in the file yet.
  func copyRecord(of s: Int, named name: String? = nil) throws -> Data {
    let f = try own(s).filter { !Self.mainOnly.contains($0.key) && !["componentPropRefs", "parameterConsumptionMap", "overrideKey"].contains($0.key) }
    var ch: [String: Data?] = f.mapValues { .some($0) }; ch["parameterConsumptionMap"] = try unowned(own(s)["parameterConsumptionMap"]); ch["type"] = encoded(try typeID("INSTANCE"))
    ch["symbolData"] = try rewrite("SymbolData", Data([0]), ["symbolID": encoded(guid: guid(of: s)), "symbolOverrides": encoded(0), "uniformScaleFactor": encoded(1.0 as CGFloat)])
    // Its component is still asked for its links and its mark, so neither is written down twice.
    ch["developerRelatedLinks"] = nil; ch["sectionStatusInfo"] = nil; if let d = f["pluginData"] { ch["pluginData"] = try withoutDevLinks(d) }
    if let name { var w = Writer(); w.string(name); ch["name"] = w.d }
    return try rewrite("NodeChange", Data([0]), ch)
  }
  public func holdsMain(_ i: Int) -> Bool { family(i).contains { kind($0) == "SYMBOL" } }
  /// The records that make a copy of layer `i`. Main components become copies of themselves, and a set becomes a copy of its first variant.
  func taken(_ i: Int) throws -> [(index: Int, bytes: Data, head: Head)] {
    var h = heads[i], main: Int?, name: String?
    if kind(i) == "SYMBOL" { main = i; if let p = parent(i), kind(p) == "FRAME", try isSet(p) { name = title(p) } }
    else if kind(i) == "FRAME", try isSet(i) { main = inside(i).first { kind($0) == "SYMBOL" }; name = title(i) }
    guard let main else { return try [(i, doc.bytes(i), h)] + inside(i).flatMap(taken) }
    h.type = try typeID("INSTANCE"); var b = try copyRecord(of: main, named: name)
    if main != i, let t = try own(i)["transform"] { b = try rewrite("NodeChange", b, ["transform": t]) }
    return [(i, b, h)]
  }
  /// Main components inside a layer, from the outside in: whole sets, and ones that stand alone.
  func mainsIn(_ i: Int) throws -> [Int] { if kind(i) == "SYMBOL" { return [i] }; if kind(i) == "FRAME", holdsMain(i), try isSet(i) { return [i] }; return try inside(i).flatMap(mainsIn) }
  /// Deleting components must not empty their copies. They move to the page that files keep out of sight, each with a note of where it was.
  /// All at once: that page can hold thousands, and finding and sorting it for each one took minutes on a design system.
  func shelve(_ l: [Int], _ s: Step) throws {
    guard !l.isEmpty else { return }; let away = try attic(s), keys = newOrders(inRecord: away, l.count), notes = (try? fieldID("NodeChange", "ancestorPathBeforeDeletion")) != nil
    // Where each was is read before any of them moves.
    let ways = l.map { i in var way: [GUID] = [], k = parent(i); while let p = k, kind(p) != "DOCUMENT" { way.insert(guid(of: p), at: 0); k = parent(p) }; return way }
    l.forEach { note($0, s) }; unlist(l)
    for (n, i) in l.enumerated() { var ch: [String: Data?] = ["parentIndex": parentField(away, keys[n])]; if notes { ch["ancestorPathBeforeDeletion"] = encoded(list: ways[n].map { encoded(guid: $0) }) }
      try patch(i, ch); setHeadParent(i, away); setHeadOrder(i, keys[n]) }
    enlist(l) }
}
