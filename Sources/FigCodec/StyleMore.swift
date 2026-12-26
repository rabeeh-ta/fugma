import Foundation

/// How many places use each style, by the style's id. Styles of other files are known by their key.
public struct StyleUses { var ids: [GUID: Int] = [:], keys: [String: Int] = [:]
  public func count(_ s: SharedStyle) -> Int { (ids[s.id] ?? 0) + (s.key.flatMap { keys[$0] } ?? 0) } }

/// The order of styles, where they are used, and putting one in place of another everywhere.
extension Scene {
  /// Styles the way they are ordered in the file, folder by folder.
  func inOrder(_ l: [Library.Style], _ k: StyleKind) -> [Library.Style] {
    let all = sharedStyles(k); var at: [String: Int] = [:], home: [String: String] = [:], first: [String: Int] = [:]
    for (i, s) in all.enumerated() where at[s.name] == nil { at[s.name] = i; home[s.name] = s.folder; if first[s.folder] == nil { first[s.folder] = i } }
    func place(_ s: Library.Style) -> (Int, Int) { guard let i = at[s.name] else { return (.max, .max) }; return (first[home[s.name]!]!, i) }
    return l.map { ($0, place($0)) }.sorted { $0.1 < $1.1 }.map(\.0) }
  /// Moves a style one place up or down among those of its folder.
  public func moveStyle(_ st: SharedStyle, by d: Int) throws -> Step {
    guard st.isOwn else { throw Refusal(message: "This style comes from another file and is changed there") }
    let l = sharedStyles(st.kind).filter { $0.isOwn && $0.folder == st.folder }; guard let at = l.firstIndex(where: { $0.id == st.id }), l.indices.contains(at + d) else { return Step() }
    let o = l[at + d], all = sharedStyles(st.kind).filter(\.isOwn)
    // Just before or after the other one, between it and what follows there.
    guard let k = all.firstIndex(where: { $0.id == o.id }) else { return Step() }; let near = all.indices.contains(k + d) ? all[k + d].order : nil
    let key: String = d < 0 ? Self.between(near ?? "", o.order.isEmpty ? nil : o.order) : Self.between(o.order, near)
    return try step { s in note(st.node, s); try patch(st.node, ["sortPosition": encoded(text: key)]) } }

  /// The same style again right below it, under a free name.
  public func duplicate(style st: SharedStyle) throws -> (Step, SharedStyle) {
    guard st.isOwn else { throw Refusal(message: "This style comes from another file and is changed there") }
    let all = sharedStyles(st.kind).filter(\.isOwn), names = Set(all.map(\.name)); guard let k = all.firstIndex(where: { $0.id == st.id }) else { throw Refusal(message: "That style isn't there any more") }
    var n = 2; while names.contains("\(st.name) \(n)") { n += 1 }; let name = "\(st.name) \(n)", next = all.indices.contains(k + 1) ? all[k + 1].order : nil, id = fresh(), mark = "\(id >> 32):\(id & 0xffffffff)"; var made = 0
    let s = try step { s in
      let home = heads[st.node].parent, key = newOrders(inRecord: home, 1)[0]; var f: [String: Data?] = try own(st.node).mapValues { .some($0) }
      for k in ["key", "sourceLibraryKey", "publishID", "publishedVersion", "sharedStyleReference", "sharedStyleMasterData"] { f[k] = .some(nil) }
      f["guid"] = encoded(guid: id); f["parentIndex"] = parentField(home, key); f["name"] = encoded(text: name); f["version"] = encoded(text: mark); f["userFacingVersion"] = encoded(text: mark); f["sortPosition"] = encoded(text: Self.between(st.order, next.flatMap { st.order.utf8.lexicographicallyPrecedes($0.utf8) ? $0 : nil }))
      made = insert(try rewrite("NodeChange", Data([0]), f.filter { knows("NodeChange", $0.key) && $0.value != nil }), Head(guid: id, parent: home, order: key, type: heads[st.node].type, name: name), s); listRecords([made]) }
    guard let new = sharedStyles(st.kind).first(where: { $0.node == made }) else { throw Refusal(message: "The style couldn't be copied") }; return (s, new) }

  private static let styleLinks = ["styleIdForText", "styleIdForFill", "styleIdForStrokeFill", "styleIdForEffect", "styleIdForGrid"]
  /// Calls `f` with every link to a style in one layer's record: its own, those of its letters, and those a copy sets on layers inside it.
  private func links(_ d: Data, _ f: (String, Data) throws -> Data?) throws -> Data? {
    let v = try fields("NodeChange", d); var ch: [String: Data?] = [:]
    for k in Self.styleLinks { if let x = v[k], let new = try f(k, x) { ch[k] = new } }
    func inner(_ l: Data) throws -> Data? { var hit = false; let out = try items("NodeChange", l).map { e -> Data in guard let n = try links(e, f) else { return e }; hit = true; return n }; return hit ? encoded(list: out) : nil }
    if let t = v["textData"], let l = try fields("TextData", t)["styleOverrideTable"], let new = try inner(l) { ch["textData"] = try rewrite("TextData", t, ["styleOverrideTable": new]) }
    if let t = v["vectorData"], let l = try fields("VectorData", t)["styleOverrideTable"], let new = try inner(l) { ch["vectorData"] = try rewrite("VectorData", t, ["styleOverrideTable": new]) }
    if let t = v["symbolData"], let l = try fields("SymbolData", t)["symbolOverrides"], let new = try inner(l) { ch["symbolData"] = try rewrite("SymbolData", t, ["symbolOverrides": new]) }
    return ch.isEmpty ? nil : try rewrite("NodeChange", d, ch) }
  private func holds(_ i: Int, _ needles: [Data]) -> Bool {
    func look(_ b: UnsafeRawPointer?, _ n: Int) -> Bool { guard let b else { return false }; return needles.contains { k in k.withUnsafeBytes { memmem(b, n, $0.baseAddress!, $0.count) != nil } } }
    if let e = doc.edits[i] { return e.withUnsafeBytes { look($0.baseAddress, $0.count) } }; guard inFile(i) else { return false }; let r = doc.nodes[i]; return doc.message.withUnsafeBytes { look($0.baseAddress.map { $0 + r.lowerBound }, r.count) } }
  /// The bytes by which layers point at a style.
  private func needle(_ s: SharedStyle) -> Data { s.key.map { encoded(text: $0) } ?? encoded(guid: s.id) }

  /// Counts the uses of these styles, on several cores and away from the main thread. Each `turn` is a short piece of the file, so that whoever needs the document in between gets it.
  public func styleUses(of l: [SharedStyle], turn: (() -> Void) -> Void = { $0() }) -> StyleUses {
    var out = StyleUses(), from = 0, more = true; let home = Set(l.map(\.node))
    while more { turn { let to = min(total(), from + 4096); styleUses(from..<max(from, to), home, &out); more = to < total(); from = to } }; return out }
  private func styleUses(_ all: Range<Int>, _ home: Set<Int>, _ sum: inout StyleUses) {
    guard !all.isEmpty else { return }; let step = 256, parts = (all.count + step - 1) / step, gate = NSLock(); var out = StyleUses()
    DispatchQueue.concurrentPerform(iterations: parts) { c in var ids: [GUID: Int] = [:], keys: [String: Int] = [:]
      for i in all.lowerBound + c * step..<min(all.upperBound, all.lowerBound + (c + 1) * step) where !isGone(i) && !home.contains(i) { autoreleasepool {
        guard let d = record(plain: i), d.count > 24 else { return }
        _ = try? links(d) { _, x in let f = try self.fields("StyleId", x)
          if let g = try f["guid"].map({ try self.read($0) { try $0.guid() } }) { if g != Self.noStyle { ids[g, default: 0] += 1 } } else if let a = f["assetRef"], let k = try self.fields("AssetRef", a)["key"].map({ try self.read($0) { try $0.string() } }) { if self.twins[k] != nil, let g = self.keyed(k, self.version(a)) { ids[g, default: 0] += 1 } else { keys[k, default: 0] += 1 } }
          return nil } } }
      gate.lock(); out.ids.merge(ids, uniquingKeysWith: +); out.keys.merge(keys, uniquingKeysWith: +); gate.unlock() }
    sum.ids.merge(out.ids, uniquingKeysWith: +); sum.keys.merge(out.keys, uniquingKeysWith: +) }
  private func record(plain i: Int) -> Data? { doc.edits[i] ?? (inFile(i) ? doc.message.withUnsafeBytes { b in let r = doc.nodes[i]; return Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: b.baseAddress! + r.lowerBound), count: r.count, deallocator: .none) } : nil) }

  /// Whatever used `old` uses `new` from now on. The links change here; the looks follow the way they do after a style is edited.
  public func replaceStyle(_ old: SharedStyle, with new: SharedStyle) throws -> (step: Step, count: Int) {
    guard old.kind == new.kind, old.id != new.id else { throw Refusal(message: "Choose another style of the same kind") }
    let from = try link(old), to = try link(new), mark = [needle(old)]; var n = 0, kept = 0
    let s = try step { s in
      let step = 1024, all = total(), parts = (all + step - 1) / step; var found = [[Int]](repeating: [], count: parts)
      found.withUnsafeMutableBufferPointer { b in nonisolated(unsafe) let b = b; DispatchQueue.concurrentPerform(iterations: parts) { c in b[c] = (c * step..<min(all, (c + 1) * step)).filter { $0 != old.node && !isGone($0) && holds($0, mark) } } }
      for i in found.joined() { let d = doc.bytes(i)
        let same: (Data) throws -> Bool = { x in if x == from { return true }; return try self.styleRecord(x) == old.node }
        guard let e = try links(d, { _, x in try same(x) ? to : nil }) else { continue }; if old.kind == .text, kind(i) == "TEXT_PATH" { kept += 1; continue }; note(i, s); doc.edits[i] = e; cache[i] = nil; tables[i] = nil; reshaped[i] = nil; n += 1 }
      guard n > 0 else { return }
      let r = StyleSpread(new.id, new.kind); (recorder ?? s).spreads.append(r); r.step = recorder ?? s; styles.spreads.append(r); try spread(r, [], s); styles.wake?() }
    if n == 0 { throw kept > 0 ? Refusal(message: "Only text on a path uses this style, and its style can't be replaced yet") : Refusal(message: "Nothing uses this style") }; return (s, n) }
}
