import Foundation
import CoreGraphics

/// Replacing in many texts at once. Layers are looked at one after the other, their new lines are worked out on all cores,
/// and what comes of it is written one after the other again, so the file is the same as if each had been done by itself.
final class Swapping {
  /// How many texts are worked out together. Few enough that stopping is quick and little memory is held.
  static let step = 384
  /// A text to work out: its fields as they are, and the records they came from.
  struct Job { let node: Node, f: [String: Data], stamp: [(i: Int, edit: Data?)], spot: Spot?, k: CGFloat }
  struct Ready { let hits: Int, m: TextModel, why: String?, work: TextWork? }
  struct Laid { let m: TextModel, old: CGSize, size: CGSize, draft: Draft? }
  private let s: Scene, what: Swap, step: Step
  /// The copy whose changes are being collected.
  private(set) var host = -1
  private var node: Node?, waiting: [(p: Place, hits: Int, path: [GUID], over: [String: Data?], drawn: [String: Data?])] = []
  /// Copies written since they were looked at.
  private var written = Set<Int>()
  init(_ s: Scene, _ w: Swap, _ p: Step) { self.s = s; what = w; step = p }

  func job(_ n: Node) throws -> Job {
    try s.open(toWords: n); let f = try s.worded(n); var from = [n.index], spot: Spot?
    if n.insideInstance { spot = try s.spot(n); var k = n.nearest; while let c = k { from.append(c.index); k = c.insideInstance ? c.nearest : nil } }
    if let g = try f["styleIdForText"].flatMap({ try s.read($0) { try self.s.style(&$0) } }), let i = s.byGUID[g] { from.append(i) }
    return Job(node: n, f: f, stamp: from.map { ($0, s.doc.edits[$0]) }, spot: spot, k: n.grown) }
  /// Whether the records a job came from are still the same.
  func holds(_ j: Job) -> Bool { j.stamp.allSatisfy { !written.contains($0.i) && s.doc.edits[$0.i] == $0.edit } }
  func touched(_ i: Int) { written.insert(i) }

  private func each<T>(_ jobs: [Job?], _ f: (Job) -> T) -> [T?] {
    _ = s.letterFields; written = []; var out = [T?](repeating: nil, count: jobs.count); let size = 8, parts = (jobs.count + size - 1) / size
    out.withUnsafeMutableBufferPointer { b in nonisolated(unsafe) let b = b; DispatchQueue.concurrentPerform(iterations: parts) { c in autoreleasepool { for i in c * size..<min(jobs.count, (c + 1) * size) { if let j = jobs[i] { b[i] = f(j) } } } } }
    return out }
  /// The changed texts. nil inside means that nothing changes.
  func prepare(_ jobs: [Job?]) -> [Result<Ready?, Error>?] {
    each(jobs) { [s, what] j in Result {
      var m = try s.textModel(j.f, colours: false); let was = m, k = try s.swapped(&m, what); guard k > 0, !m.same(as: was) else { return nil }
      if let why = s.stuck(nil, m, m.missingFonts) { return Ready(hits: k, m: m, why: why, work: nil) }
      let big = m.enlarged(by: j.k); guard let l = s.laid(big) else { throw FigError.badSchema("font " + m.missingFonts.joined(separator: ", ")) }
      return Ready(hits: k, m: m, why: nil, work: try s.work(m, l, j.f, was, drawn: big)) } } }
  /// The same texts as they are, with their lines arranged again. No draft means that this can't be done here.
  func arrange(_ jobs: [Job?]) -> [Laid?] {
    each(jobs) { [s] j -> Laid? in guard let m = try? s.textModel(j.f, colours: false).enlarged(by: j.k) else { return nil }
      guard let l = s.relaid(m) else { return Laid(m: m, old: m.box, size: m.box, draft: nil) }
      return Laid(m: m, old: m.box, size: l.size, draft: try? s.draft(m, l, s.fontFacts(m, j.f["derivedTextData"]))) }.map { $0 ?? nil } }

  /// Whether a text in a copy has to be written by itself: its words are a property's, another change to the same layer waits,
  /// or it is right in the copy, which may then get another size.
  func alone(_ j: Job, _ r: Ready) -> Bool { j.node.parent === j.spot!.host && j.spot!.host.arranges || r.work!.changed && s.linked(j.node, "TEXT_DATA") != nil || waiting.contains { $0.path == j.spot!.path } }
  func add(_ p: Place, _ j: Job, _ r: Ready) throws {
    host = p.host; node = j.spot!.host; s.note(j.node, step); let (over, drawn) = try s.parted(s.placed(j.node, r.work!), j.f); try s.wordsOnly(j.node, over); waiting.append((p, r.hits, j.spot!.path, over, drawn)) }
  /// Writes all changes to one copy together. Returns the places that have to be tried one by one, because the copy couldn't be written.
  func flush() throws -> [(p: Place, hits: Int)] {
    let l = waiting, i = node?.index; waiting = []; host = -1; defer { node = nil }; guard let h = node, let i, !l.isEmpty else { return [] }
    do { try s.relist(i) { a, b in for w in l { try s.set(&a, w.path, w.over); try s.set(&b, w.path, w.drawn) } } } catch { return l.map { ($0.p, $0.hits) } }
    written.insert(i); try s.renew(h); return [] }
}
