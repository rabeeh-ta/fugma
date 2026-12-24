import Foundation

extension Scene {
  /// For tests: which fields differ between two versions of a record, and for a copy how many of its entries, by the names of their fields. Never says what is in them.
  public func fieldsApart(_ i: Int, _ a: Data?, _ b: Data?) -> String {
    guard let x = try? fields("NodeChange", a ?? doc.bytes(i)), let y = try? fields("NodeChange", b ?? doc.bytes(i)) else { return "?" }
    func entries(_ d: Data?) -> [[GUID]: Data] { guard let d, let l = try? changes(d) else { return [:] }; return Dictionary(l.map { ($0.path, $0.data) }, uniquingKeysWith: { a, _ in a }) }
    return Set(x.keys).union(y.keys).filter { x[$0] != y[$0] }.sorted().map { k in
      guard k == "derivedSymbolData" else { return k }; let p = entries(x[k]), q = entries(y[k]); var n: [String: Int] = [:]
      for g in Set(p.keys).union(q.keys) where p[g] != q[g] { let u = p[g].flatMap { try? fields("NodeChange", $0) } ?? [:], v = q[g].flatMap { try? fields("NodeChange", $0) } ?? [:]; for f in Set(u.keys).union(v.keys) where u[f] != v[f] { n[f, default: 0] += 1 } }
      // Bytes differ but no field does: the same entries, or the same fields inside an entry, in another order. Anything else is said as it is.
      if n.isEmpty { let l = (try? changes(x[k])) ?? [], m = (try? changes(y[k])) ?? []; func list(_ l: [Change]) -> [String] { l.map { c in let f = (try? parts("NodeChange", c.data).map { "\($0.name)" }.sorted()) ?? ["?"]; return "\(c.path) \(f) \(c.data.count)" }.sorted() }
        n[list(l) == list(m) ? "only the order" : "something else"] = 1 }
      return "\(k): " + n.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ") }.joined(separator: "; ") }
}
