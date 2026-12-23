import Foundation

/// Records and lists of changes already taken apart, for work that looks at the same copies thousands of times.
/// Belongs to one thread and lasts for one piece of work. What it gives back is compared with the document's bytes first, so it is never out of date.
final class Memo {
  private static let name = "tern.memo"
  private unowned let scene: Scene; private var records: [Int: (edit: Data?, f: [String: Data])] = [:]
  var over: [(from: Data, l: [Change])] = [], drawn: [(from: Data, l: [Change])] = []
  /// Called now and then during long work. Throwing ends the work and takes it back.
  var pulse: (() throws -> Void)?
  private init(_ s: Scene) { scene = s }
  static func of(_ s: Scene) -> Memo? { guard let m = Thread.current.threadDictionary[name] as? Memo, m.scene === s else { return nil }; return m }
  static func during<T>(_ s: Scene, _ f: () throws -> T) rethrows -> T {
    let d = Thread.current.threadDictionary, was = d[name]; d[name] = Memo(s); defer { d[name] = was }; return try s.shelved(f) }
  func own(_ i: Int) throws -> [String: Data] {
    let e = scene.doc.edits[i]; if let r = records[i], r.edit == e { return r.f }
    let f = try scene.fields("NodeChange", scene.doc.bytes(i)); if records.count > 1000 { records.removeAll() }; records[i] = (e, f); return f }
  /// Takes these records apart on several cores before they are looked at one after the other.
  func fill(_ l: [Int]) {
    let e = scene.doc.edits, l = Array(Set(l.filter { i in records[i].map { $0.edit != e[i] } ?? true })); guard l.count > 3 else { return }; let s = scene
    var out = [(f: [String: Data], over: [Change]?, drawn: [Change]?)?](repeating: nil, count: l.count)
    out.withUnsafeMutableBufferPointer { b in nonisolated(unsafe) let b = b; DispatchQueue.concurrentPerform(iterations: l.count) { k in autoreleasepool {
      guard let f = try? s.fields("NodeChange", s.doc.bytes(l[k])) else { return }
      b[k] = (f, Self.worth(f["symbolData"]) ? try? s.changes(s.fields("SymbolData", f["symbolData"]!)["symbolOverrides"]) : nil, Self.worth(f["derivedSymbolData"]) ? try? s.changes(f["derivedSymbolData"]) : nil) } } }
    if records.count + l.count > 1000 { records.removeAll() }
    for (i, r) in zip(l, out) { guard let r else { continue }; records[i] = (e[i], r.f); if let o = r.over { keep(\.over, r.f["symbolData"]!, o) }; if let d = r.drawn { keep(\.drawn, r.f["derivedSymbolData"]!, d) } } }
  /// Keeps lists that were just written, so that they need not be read again.
  func wrote(_ over: (Data, [Change])?, _ drawn: (Data, [Change])?) { if let (d, l) = over, Self.worth(d) { keep(\.over, d, l) }; if let (d, l) = drawn, Self.worth(d) { keep(\.drawn, d, l) } }
  /// When each record was last written, and which texts of a copy were arranged with that write.
  private var clock = 0, written: [Int: Int] = [:], arranged: [Int: (at: Int, paths: Set<[GUID]>)] = [:]
  func touched(_ i: Int) { clock += 1; written[i] = clock }
  func arranged(_ i: Int, _ l: [[GUID]]) { arranged[i] = (written[i] ?? 0, Set(l)) }
  /// Records were written that this doesn't know about.
  func forget() { arranged = [:] }
  var knowsTexts: Bool { !arranged.isEmpty }
  /// Whether a text in copy `h` has been arranged since anything it comes from changed: its own record, and the copies around it.
  func isArranged(_ n: Node, _ at: Spot) -> Bool {
    guard let a = arranged[at.host.index], written[at.host.index] == a.at, a.paths.contains(at.path), written[n.index] ?? 0 <= a.at else { return false }
    var k = n.nearest; while let c = k, c !== at.host { if written[c.index] ?? 0 > a.at { return false }; k = c.nearest }; return true }
  static func worth(_ d: Data?) -> Bool { (d?.count ?? 0) > 200 }
  /// The newest lists, up to 48 MB of them.
  fileprivate func keep(_ k: ReferenceWritableKeyPath<Memo, [(from: Data, l: [Change])]>, _ d: Data, _ l: [Change]) {
    self[keyPath: k].append((d, l)); held += d.count; guard self[keyPath: k].count > 767 || held > 24 << 20 else { return }
    self[keyPath: k].removeFirst(self[keyPath: k].count / 2); held = (over + drawn).reduce(0) { $0 + $1.from.count } }
  private var held = 0
}
extension Scene {
  /// The list in `d` if this thread keeps lists, nil if it doesn't.
  func memo(_ k: ReferenceWritableKeyPath<Memo, [(from: Data, l: [Change])]>, _ d: Data?) throws -> [Change]? {
    guard let d, Memo.worth(d), let m = Memo.of(self) else { return nil }
    if let i = m[keyPath: k].lastIndex(where: { $0.from.count == d.count && $0.from == d }) { return m[keyPath: k][i].l }
    let l = try changes(k == \Memo.over ? fields("SymbolData", d)["symbolOverrides"] : d); m.keep(k, d, l); return l }
}
extension Scene {
  /// Texts that are alike are arranged once while `f` runs.
  func shelved<T>(_ f: () throws -> T) rethrows -> T { guard shelf == nil else { return try f() }; shelf = Shelf(); defer { shelf = nil }; return try f() }
}
