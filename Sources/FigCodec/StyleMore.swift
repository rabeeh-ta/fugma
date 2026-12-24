import Foundation

/// How many places use each style, by the style's id. Styles of other files are known by their key.
public struct StyleUses { var ids: [GUID: Int] = [:], keys: [String: Int] = [:]
  public func count(_ s: SharedStyle) -> Int { (ids[s.id] ?? 0) + (s.key.flatMap { keys[$0] } ?? 0) } }

/// The order of styles, where they are used, and putting one in place of another everywhere.
extension Scene {
  /// Moves a style one place up or down among those of its folder.
  public func moveStyle(_ st: SharedStyle, by d: Int) throws -> Step {
    guard st.isOwn else { throw Refusal(message: "This style comes from another file and is changed there") }
    let l = sharedStyles(st.kind).filter { $0.isOwn && $0.folder == st.folder }; guard let at = l.firstIndex(where: { $0.id == st.id }), l.indices.contains(at + d) else { return Step() }
    let o = l[at + d], all = sharedStyles(st.kind).filter(\.isOwn)
    // Just before or after the other one, between it and what follows there.
    guard let k = all.firstIndex(where: { $0.id == o.id }) else { return Step() }; let near = all.indices.contains(k + d) ? all[k + d].order : nil
    let key: String = d < 0 ? Self.between(near ?? "", o.order.isEmpty ? nil : o.order) : Self.between(o.order, near)
    return try step { s in note(st.node, s); try patch(st.node, ["sortPosition": encoded(text: key)]) } }

  private static let styleLinks = ["styleIdForText", "styleIdForFill", "styleIdForStrokeFill", "styleIdForEffect", "styleIdForGrid"]
  /// Calls `f` with every link to a style in one layer's record: its own, those of its letters, and those a copy sets on layers inside it.
  private func links(_ d: Data, _ f: (String, Data) throws -> Data?) throws -> Data? {
    let v = try fields("NodeChange", d); var ch: [String: Data?] = [:]
    for k in Self.styleLinks { if let x = v[k], let new = try f(k, x) { ch[k] = new } }
    func inner(_ l: Data) throws -> Data? { var hit = false; let out = try items("NodeChange", l).map { e -> Data in guard let n = try links(e, f) else { return e }; hit = true; return n }; return hit ? encoded(list: out) : nil }
    if let t = v["textData"], let l = try fields("TextData", t)["styleOverrideTable"], let new = try inner(l) { ch["textData"] = try rewrite("TextData", t, ["styleOverrideTable": new]) }
    if let t = v["symbolData"], let l = try fields("SymbolData", t)["symbolOverrides"], let new = try inner(l) { ch["symbolData"] = try rewrite("SymbolData", t, ["symbolOverrides": new]) }
    return ch.isEmpty ? nil : try rewrite("NodeChange", d, ch) }
  private func holds(_ i: Int, _ needles: [Data]) -> Bool {
    func look(_ b: UnsafeRawPointer?, _ n: Int) -> Bool { guard let b else { return false }; return needles.contains { k in k.withUnsafeBytes { memmem(b, n, $0.baseAddress!, $0.count) != nil } } }
    if let e = doc.edits[i] { return e.withUnsafeBytes { look($0.baseAddress, $0.count) } }; guard inFile(i) else { return false }; let r = doc.nodes[i]; return doc.message.withUnsafeBytes { look($0.baseAddress.map { $0 + r.lowerBound }, r.count) } }
  /// The bytes by which layers point at a style.
  private func needle(_ s: SharedStyle) -> Data { s.key.map { encoded(text: $0) } ?? encoded(guid: s.id) }

  /// Counts the uses of these styles. Goes through the whole file on several cores, away from the main thread.
  public func styleUses(of l: [SharedStyle]) -> StyleUses {
    let step = 2048, parts = (total() + step - 1) / step, gate = NSLock(), home = Set(l.map(\.node)), field = try? fieldID("StyleId", "guid"); var out = StyleUses(); let want = Set(Self.styleLinks.compactMap { try? fieldID("NodeChange", $0) }); guard !want.isEmpty, field != nil else { return out }
    DispatchQueue.concurrentPerform(iterations: parts) { c in var ids: [GUID: Int] = [:], keys: [String: Int] = [:]
      for i in c * step..<min(total(), (c + 1) * step) where !isGone(i) && !home.contains(i) { autoreleasepool {
        guard let d = record(plain: i), d.count > 24 else { return }
        _ = try? links(d) { _, x in let f = try self.fields("StyleId", x)
          if let g = try f["guid"].map({ try self.read($0) { try $0.guid() } }) { if g != Self.noStyle { ids[g, default: 0] += 1 } } else if let a = f["assetRef"], let k = try self.fields("AssetRef", a)["key"].map({ try self.read($0) { try $0.string() } }) { keys[k, default: 0] += 1 }
          return nil } } }
      gate.lock(); out.ids.merge(ids, uniquingKeysWith: +); out.keys.merge(keys, uniquingKeysWith: +); gate.unlock() }
    return out }
  private func record(plain i: Int) -> Data? { doc.edits[i] ?? (inFile(i) ? doc.message.withUnsafeBytes { b in let r = doc.nodes[i]; return Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: b.baseAddress! + r.lowerBound), count: r.count, deallocator: .none) } : nil) }

  /// Whatever used `old` uses `new` from now on. The links change here; the looks follow the way they do after a style is edited.
  public func replaceStyle(_ old: SharedStyle, with new: SharedStyle) throws -> (step: Step, count: Int) {
    guard old.kind == new.kind, old.id != new.id else { throw Refusal(message: "Choose another style of the same kind") }
    let from = try link(old), to = try link(new), mark = [needle(old)]; var n = 0
    let s = try step { s in
      for i in 0..<total() where i != old.node && !isGone(i) && holds(i, mark) { let d = doc.bytes(i)
        let same: (Data) throws -> Bool = { x in if x == from { return true }; return try self.styleRecord(x) == old.node }
        guard let e = try links(d, { _, x in try same(x) ? to : nil }) else { continue }; note(i, s); doc.edits[i] = e; cache[i] = nil; tables[i] = nil; reshaped[i] = nil; n += 1 }
      guard n > 0 else { return }
      let r = StyleSpread(new.id, new.kind); (recorder ?? s).spreads.append(r); r.step = recorder ?? s; styles.spreads.append(r); try spread(r, [], s); styles.wake?() }
    if n == 0 { throw Refusal(message: "Nothing uses this style") }; return (s, n) }
}
