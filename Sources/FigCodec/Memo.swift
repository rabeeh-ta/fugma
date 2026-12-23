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
    let d = Thread.current.threadDictionary, was = d[name]; d[name] = Memo(s); defer { d[name] = was }; return try f() }
  func own(_ i: Int) throws -> [String: Data] {
    let e = scene.doc.edits[i]; if let r = records[i], r.edit == e { return r.f }
    let f = try scene.fields("NodeChange", scene.doc.bytes(i)); if records.count > 64 { records.removeAll() }; records[i] = (e, f); return f }
}
extension Scene {
  /// The list in `d` if this thread keeps lists, nil if it doesn't.
  func memo(_ k: ReferenceWritableKeyPath<Memo, [(from: Data, l: [Change])]>, _ d: Data?) throws -> [Change]? {
    guard let d, d.count > 200, let m = Memo.of(self) else { return nil }
    if let i = m[keyPath: k].lastIndex(where: { $0.from.count == d.count && $0.from == d }) { return m[keyPath: k][i].l }
    let l = try changes(k == \Memo.over ? fields("SymbolData", d)["symbolOverrides"] : d); if m[keyPath: k].count > 95 { m[keyPath: k].removeFirst(48) }; m[keyPath: k].append((d, l)); return l }
}
