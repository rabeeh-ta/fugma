import CoreGraphics
import Foundation

/// Sections as the place a connection leads to. The frame in it that was shown last opens again.
/// https://help.figma.com/hc/en-us/articles/16194160540567
extension Scene {
  /// The screen that opens for a link to this: itself or the one it is on. For a section the frame that was seen last, else the first one from the left, then from the top, which is the order Figma has for frames.
  public func opens(_ t: Int, seen: [Int]) -> Int? {
    guard kind(t) == "SECTION" else { return screen(of: t) }; var out: [(screen: Int, at: CGPoint)] = []
    func look(_ i: Int, _ o: CGPoint, _ deep: Int) { for k in inside(i) { guard let p = try? load(k), p.visible != false else { continue }; let at = CGPoint(x: o.x + (p.transform?.tx ?? 0), y: o.y + (p.transform?.ty ?? 0))
      switch kind(k) { case "FRAME" where (try? isSet(k)) != true, "SYMBOL", "INSTANCE": out.append((k, at)); case "SECTION" where deep < 4: look(k, at, deep + 1); default: break } } }
    look(t, .zero, 0); return seen.last { i in out.contains { $0.screen == i } } ?? out.min { ($0.at.x, $0.at.y) < ($1.at.x, $1.at.y) }?.screen }
  /// Whether a layer is somewhere in this section.
  public func isIn(_ t: Int, _ n: Node) -> Bool { var k: Int? = n.outer?.index ?? n.index; while let i = k, !isPage(i) { if i == t { return true }; k = parent(i) }; return false }
}
