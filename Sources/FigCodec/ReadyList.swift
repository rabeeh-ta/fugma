import Foundation

/// All designs of the file with a status, for the list developers get.
extension Scene {
  /// One marked design. `page` counts the pages as they are listed. `canMark`: false for one inside a design that is marked itself, whose status can only be taken away.
  public struct Marked: Equatable, Sendable { public let index: Int, page: Int, name: String, kind: String, mark: HandoffMark, canMark: Bool }
  /// Page by page, and on a page from the top of the layer list down. Only the lists of the pages are read, no layers.
  /// nil when `pause` asked to stop.
  public func marked(_ pause: () -> Bool = { true }) -> [Marked]? {
    var out: [Marked] = []
    for (p, i) in pages.enumerated() {
      guard pause() else { return nil }; var of: [Data: Data] = [:]
      if let m = try? own(i)["handoffStatusMap"], let l = try? items("HandoffStatusMapEntry", fields("HandoffStatusMap", m)["entries"]) { for x in l { if let f = try? fields("HandoffStatusMapEntry", x), let g = f["guid"], let d = f["handoffStatus"] { of[g] = d } } }
      // Sections can lie in each other, but never as deep as this.
      func go(_ home: Int, _ free: Bool, _ deep: Int) -> Bool {
        for (n, k) in (kids[guid(of: home)] ?? []).reversed().enumerated() {
          if n % 256 == 255, !pause() { return false }; let section = kind(k) == "SECTION"; guard section || !of.isEmpty else { continue }
          let d = of[encoded(guid: guid(of: k))] ?? (section ? (try? own(k))?["sectionStatusInfo"] : nil), m = d.flatMap { try? mark($0) }, on = m.map { $0.status != .none } ?? false
          if on, let m { out.append(Marked(index: k, page: p, name: title(k), kind: kind(k), mark: m, canMark: free)) }
          if section, deep < 64, !go(k, free && !on, deep + 1) { return false } }
        return true }
      guard go(i, true, 0) else { return nil } }
    return out }
  /// A design as it stands on its page, with the variable modes of what is around it, but without the rest of the page. Keep both: the page goes when nobody holds it.
  public func alone(_ i: Int) throws -> (page: Node, design: Node)? {
    let way = way(to: i); guard let top = way.first, let up = parent(top), let p = pages.firstIndex(of: up) else { return nil }
    let (page, _) = try emptyPage(p); var n = try layer(top); page.children = [n]
    for k in way.dropFirst() { guard let c = n.children.first(where: { $0.index == k }) else { return nil }; n = c }; return (page, n) }
}
