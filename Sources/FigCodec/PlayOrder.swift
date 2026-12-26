import CoreGraphics
import Foundation

/// The order in which the arrow keys go through the screens of a page: from the left to the right, then from the top.
/// https://help.figma.com/hc/en-us/articles/360040318013 (Frame ordering and navigation)
extension Scene {
  /// Only those with connections, if there are any on the page. `rest` is called between two screens, as reading the links takes a while.
  public func playOrder(_ page: Int, _ rest: () -> Void = {}) -> [Int] {
    var all: [(screen: Int, at: CGPoint)] = []
    func look(_ i: Int, _ o: CGPoint, _ deep: Int) { for k in inside(i) { guard let p = try? load(k), p.visible != false else { continue }; let at = CGPoint(x: o.x + (p.transform?.tx ?? 0), y: o.y + (p.transform?.ty ?? 0))
      switch kind(k) { case "FRAME" where (try? isSet(k)) != true, "SYMBOL", "INSTANCE": all.append((k, at)); case "SECTION" where deep < 4: look(k, at, deep + 1); default: break } } }
    look(page, .zero, 0); var linked = Set<Int>(); for (i, _) in all { rest(); let l = goals(of: i); if !l.isEmpty { linked.insert(i); linked.formUnion(l) } }
    let l = linked.isEmpty ? all : all.filter { linked.contains($0.screen) }; return l.sorted { ($0.at.x, $0.at.y, $0.screen) < ($1.at.x, $1.at.y, $1.screen) }.map(\.screen) }
  /// Where the flow starts that leads to this screen, or else the first flow. Without flows the first frame in the order of the canvas.
  public func flowStart(_ page: Int, around i: Int, _ starts: [Int], _ rest: () -> Void = {}) -> Int? {
    guard !starts.isEmpty else { return playOrder(page, rest).first }; var known: [Int: Set<Int>] = [:]
    for s in starts { var seen: Set<Int> = [s], todo = [s]; while let k = todo.popLast(), seen.count < 2000 { if k == i { return s }; rest(); let l = known[k] ?? goals(of: k); known[k] = l; for t in l where seen.insert(t).inserted { todo.append(t) } } }
    return starts.first }
  /// Whether a prototype can start at this frame. A set of variants is none.
  public func playable(_ i: Int) -> Bool { ["FRAME", "SYMBOL", "INSTANCE"].contains(kind(i)) && (try? isSet(i)) != true }
  /// How large a screen is in the design, whatever window it is laid out for.
  public func screenSize(_ i: Int) -> CGSize { (try? load(i))?.size ?? .zero }
  /// Whether a layer is still in the design: it and everything around it, up to a page.
  public func stands(_ i: Int) -> Bool { var k = i, n = 0; while n < 200 { if isGone(k) { return false }; if isPage(k) { return true }; guard let p = parent(k), p != k else { return false }; k = p; n += 1 }; return false }
}
