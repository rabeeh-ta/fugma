import Foundation

/// A font in one of its styles, as files name it.
public struct FontFace: Hashable, Sendable, Comparable {
  public let family: String, style: String
  public init(_ f: String, _ s: String) { family = f; style = s }
  public var name: String { family + " " + style }
  public var isHere: Bool { Fonts.has(family, style) }
  public static func < (a: FontFace, b: FontFace) -> Bool { (a.family, a.style) < (b.family, b.style) }
}
extension TextStyle { public var face: FontFace { FontFace(family, style) } }

/// A font that isn't on this Mac, with the layers that ask for it. https://help.figma.com/hc/en-us/articles/360039956994
public struct FontGap: Sendable {
  public let face: FontFace; public internal(set) var count = 0
  /// The ways down to its layers, by the place of their page among the pages, in the order of the file.
  public internal(set) var ways: [Int: [[Int]]] = [:] }

extension SwapFinder {
  private func lacking(_ live: @escaping () -> Bool) -> [Raw] {
    // Asking for a font takes a moment, and files ask for the same few again and again.
    let gate = NSLock(); var known: [FontFace: Bool] = [:], raw: [Raw] = []
    func lost(_ f: FontFace) -> Bool { guard !f.family.isEmpty else { return false }; gate.lock(); if let k = known[f] { gate.unlock(); return k }; gate.unlock(); let k = !f.isHere; gate.lock(); known[f] = k; gate.unlock(); return k }
    scan(nil, [], lost, only: nil, live: live) { l in gate.lock(); raw += l; gate.unlock() }
    return raw.filter(\.sure).sorted { $0.host < $1.host } }
  /// Copies can hold changes to layers that are gone by now, so each of theirs is looked at. `found` returning false ends it.
  private func copies(_ l: [Raw], in g: Engine, _ live: @escaping () -> Bool, _ found: ([Place]) -> Bool) {
    var i = 0; let s = g.scene, map = Dictionary(l.flatMap(\.faces).map { ($0, $0) }) { a, _ in a }
    while i < l.count, live() { let part = Array(l[i..<min(l.count, i + 60)]); i += part.count
      if !found(g.shared { pause in defer { s.lighten() }; return live() ? Memo.during(s) { check(part, .faces(map)) { pause() && live() } } : [] }) { return } } }
  /// Whether anything asks for a font that isn't here. Runs away from the main thread, like `find`.
  public func lacks(in g: Engine, live: @escaping () -> Bool) -> Bool {
    let l = lacking(live); if l.contains(where: { $0.path.isEmpty && $0.prop == nil }) { return true }
    var hit = false; copies(l, in: g, live) { hit = hit || !$0.isEmpty; return !hit }; return hit }
  /// Every font that isn't here, by name.
  public func gaps(in g: Engine, live: @escaping () -> Bool) -> [FontGap] {
    let l = lacking(live), own = l.filter { $0.path.isEmpty && $0.prop == nil }; var out: [FontFace: FontGap] = [:]
    func note(_ faces: [FontFace], _ page: Int, _ way: [Int]) { for f in faces { out[f, default: FontGap(face: f)].count += 1; out[f]!.ways[page, default: []].append(way) } }
    for r in own { if let p = way(r.host) { note(r.faces, p.page, p.way) } }
    copies(l.filter { !($0.path.isEmpty && $0.prop == nil) }, in: g, live) { for p in $0 { note(p.faces, p.page, p.trail) }; return true }
    return live() ? out.values.sorted { $0.face < $1.face } : [] }
}

extension Scene {
  /// How many records there are. It grows when layers are added.
  public var recordCount: Int { heads.count }
  /// Puts other fonts in place of the ones that aren't here, in the whole file, as one step. Text styles of this file get the new font too, and what follows them keeps doing so.
  /// `progress` returning false takes everything back.
  public func replaceFonts(_ map: [FontFace: FontFace], _ f: FileSearch, progress: @escaping (Int) -> Bool = { _ in true }) throws -> (step: Step, result: SwapResult) {
    let map = map.filter { $0.key != $0.value }; if let b = map.values.first(where: { !$0.isHere }) { throw Refusal(message: "\(b.name) isn't on this Mac") }
    var out = SwapResult(); let own = try sharedStyles(.text).filter { $0.isOwn }.compactMap { st in try map[textModel(st.node).base.face].map { (st, $0) } }, before = own.isEmpty ? 0 : SwapFinder(self, f).all(map).filter { !$0.quiet }.count
    let step = try recorded {
      for (st, b) in own { _ = try change(st, .text(.font(b.family, b.style))) }
      // What follows a style has its font by now, and doesn't have to be touched.
      if !own.isEmpty { finishStyles() }; let l = SwapFinder(self, f).all(map); if !own.isEmpty { out.layers = max(0, before - l.filter { !$0.quiet }.count) }
      let r = try swap(l, .faces(map), progress: progress); out.layers += r.result.layers; out.hits = r.result.hits; out.refused = r.result.refused; out.kept = r.result.kept; out.loose = r.result.loose; out.done = r.result.done }
    loosen(step); return (step, out) }
}
