import Foundation

/// The first halves of all ids in a file, also of what is no layer: properties of components, tracks of grids, guides, links, modes and categories of notes have ids of their own.
/// New ids take a number that none of them has. Counting only layers gave a property the id of another one, in a file that was saved and opened again.
final class UsedIDs: @unchecked Sendable {
  private let message: Data, nodes: Spans, plan: Plan, def: Int, lock = NSLock(); private var found: Set<Int>?
  init(_ message: Data, _ nodes: Spans, _ plan: Plan, _ def: Int) { self.message = message; self.nodes = nodes; self.plan = plan; self.def = def }
  /// Looks beforehand, so that nobody waits for it later.
  func start() { DispatchQueue.global(qos: .utility).async { _ = self.all } }
  /// Whoever comes while it looks waits for the rest of it. Several scenes can share one of these.
  var all: Set<Int> { lock.lock(); defer { lock.unlock() }; if let found { return found }; let l = Self.look(message, nodes, plan, def); found = l; return l }

  private static func look(_ message: Data, _ nodes: Spans, _ plan: Plan, _ def: Int) -> Set<Int> {
    let parts = nodes.count < 2_000 ? 1 : 32, lock = NSLock(); var out = Set<Int>()
    message.withUnsafeBytes { raw in guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }; nonisolated(unsafe) let base2 = base
      DispatchQueue.concurrentPerform(iterations: parts) { k in var s = Seen()
        for i in nodes.count * k / parts..<nodes.count * (k + 1) / parts { let r = nodes[i]; _ = try? plan.ids(in: def, base2 + r.lowerBound, base2 + r.upperBound, &s, 0) }
        lock.lock(); out.formUnion(s.all); lock.unlock() } }
    return out }
  /// The same in records that aren't in the file yet.
  static func inside(_ l: Dictionary<Int, Data>.Values, _ plan: Plan, _ def: Int) -> Set<Int> {
    var s = Seen(); for d in l where !d.isEmpty { d.withUnsafeBytes { raw in if let b = raw.bindMemory(to: UInt8.self).baseAddress { _ = try? plan.ids(in: def, b, b + raw.count, &s, 0) } } }; return s.all }
  struct Seen { private(set) var all = Set<Int>(); private var last = -1; @inline(__always) mutating func note(_ v: Int) { if v != last { last = v; all.insert(v) } } }
}
extension Plan {
  /// Goes through a message and notes the first half of every id in it.
  func ids(in def: Int, _ start: Ptr, _ end: Ptr, _ seen: inout UsedIDs.Seen, _ depth: Int) throws -> Ptr {
    guard depth < Self.maxDepth else { throw FigError.badSchema("nesting") }; var p = start
    while true { let id = try Self.varuint(&p, end); if id == 0 { return p }; p = try ids(op(def, id), p, end, &seen, depth + 1) } }
  private func ids(_ o: Op, _ start: Ptr, _ end: Ptr, _ seen: inout UsedIDs.Seen, _ depth: Int) throws -> Ptr {
    guard o.holds else { return try skip(o, start, end, depth) }; var p = start, n = 1
    if o.array { n = try Self.varuint(&p, end); guard n <= end - p else { throw FigError.truncated } }
    for _ in 0..<n {
      if o.kind == .varuints { seen.note(try Self.varuint(&p, end)); _ = try Self.varuint(&p, end) }
      else if o.kind == .message { p = try ids(in: Int(o.n), p, end, &seen, depth) }
      else { guard depth < Self.maxDepth else { throw FigError.badSchema("nesting") }; try each(Int(o.n)) { p = try ids($0, p, end, &seen, depth + 1) } } }
    return p }
}
extension Scene {
  /// The first halves of all ids the file had when it was opened.
  public func idNumbers() -> Set<Int> { doc.used.all }
}
extension Scene {
  /// A layer that is not in the file yet, for the list of layers.
  public static func unwritten(_ type: String, _ name: String, in p: Node) -> Node { Node.unwritten(type, name, in: p) }
}
