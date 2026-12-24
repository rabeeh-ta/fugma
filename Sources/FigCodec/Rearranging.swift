import Foundation

/// Finds the copies that arranged a component's text for themselves, after that text changed. Reads records only, on several cores, so no layer has to be built for it.
final class Lines {
  /// The texts in components whose words or look changed.
  private(set) var texts = Set<Int>()
  private let s: Scene; private var keys: [GUID: [Data]] = [:]
  var isEmpty: Bool { texts.isEmpty }

  init(_ s: Scene, _ step: Step) throws {
    self.s = s; let text = try s.typeID("TEXT"), main = try s.typeID("SYMBOL")
    var inside: [Int: Bool] = [:]
    func held(_ i: Int) -> Bool { if let k = inside[i] { return k }; var k: Int? = i, n = 0, hit = false; while let c = k, n < 200 { if s.kindNumber(c) == main { hit = true; break }; k = s.parent(c); n += 1 }; inside[i] = hit; return hit }
    let l = step.records.keys.filter { s.kindNumber($0) == text && !s.isGone($0) && s.parent($0).map(held) == true }.sorted(); s.compare(l)
    for i in l where s.changed(i).words { texts.insert(i)
      // Words that a property decides are the copy's own once the copy sets it.
      let p = try s.load(i); keys[p.overrideKey ?? s.guid(of: i), default: []].append(p.refs?.first { $0.field == "TEXT_DATA" }.map { encoded(guid: $0.def) } ?? Data()) }
  }

  /// Every text with lines of its own in the copies in and under these layers.
  func places(in tops: [Int], _ page: Int) -> [Place] {
    guard let copy = try? s.typeID("INSTANCE") else { return [] }; var all: [(top: Int, i: Int)] = []
    for t in tops { for i in s.family(t) where s.kindNumber(i) == copy && !s.isGone(i) { all.append((t, i)) } }
    var out = [[Place]](repeating: [], count: all.count); let step = 32, parts = (all.count + step - 1) / step; guard parts > 0 else { return [] }
    out.withUnsafeMutableBufferPointer { b in nonisolated(unsafe) let b = b, s = s, keys = keys, l = all
      DispatchQueue.concurrentPerform(iterations: parts) { c in autoreleasepool { for k in c * step..<min(l.count, (c + 1) * step) { b[k] = (try? Self.look(s, l[k].i, keys))?.map { var p = Place(host: l[k].i, page: page, path: $0, prop: nil); p.trail = [l[k].top]; return p } ?? [] } } } }
    return out.flatMap { $0 }
  }
  private static func look(_ s: Scene, _ i: Int, _ keys: [GUID: [Data]]) throws -> [[GUID]] {
    let f = try s.fields("NodeChange", s.doc.bytes(i)); guard let d = f["derivedSymbolData"] else { return [] }; let set = f["componentPropAssignments"]
    var out: [[GUID]] = [], free = false
    for e in try s.changes(d) { guard let k = e.path.last, let refs = keys[k] else { continue }
      if refs.contains(where: { $0.isEmpty || set?.range(of: $0) == nil }) { free = true }
      if try s.parts("NodeChange", e.data).contains(where: { $0.name == "derivedTextData" }) { out.append(e.path) } }
    return free ? out : [] }
}
extension Scene {
  /// Works out on several cores how these records differ from the file.
  func compare(_ l: [Int]) {
    let l = l.filter { reshaped[$0] == nil && doc.edits[$0] != nil }; guard l.count > 8 else { return }; let e = doc.edits
    var out = [(words: Bool, shape: Bool)](repeating: (false, false), count: l.count); let step = 32
    out.withUnsafeMutableBufferPointer { b in nonisolated(unsafe) let b = b, s = self
      DispatchQueue.concurrentPerform(iterations: (l.count + step - 1) / step) { c in autoreleasepool { for k in c * step..<min(l.count, (c + 1) * step) { b[k] = s.differs(l[k], e[l[k]]!) } } } }
    for (i, r) in zip(l, out) { reshaped[i] = r } }
}
