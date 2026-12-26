import Foundation
import CoreText

/// Loading a font for the first time takes tens of milliseconds. That is done beside everything else as soon as layers with texts are selected, not with the first step of a drag.
public enum Warmth {
  private static let lock = NSLock(); nonisolated(unsafe) private static var known = Set<[String]>()
  /// The fonts of the texts in these layers, as far as the layers are there already. Goes through no more than a few thousand of them.
  public static func fonts(in l: [Node], most: Int = 3000) -> [[String]] {
    var out = Set<[String]>(), todo = l, n = 0
    while let k = todo.popLast(), n < most { n += 1; if k.p.type == "TEXT", let f = k.p.font, f.count > 1 { out.insert(Array(f.prefix(2))) } else if k.hasChildren, k.loaded { todo += k.children } }
    lock.lock(); defer { lock.unlock() }; return out.filter { !known.contains($0) } }
  /// Gets them ready. Can run on any thread, and does each font once.
  public static func load(_ l: [[String]]) {
    for f in l { lock.lock(); let new = known.insert(f).inserted; lock.unlock(); guard new else { continue }
      var m = TextModel(); m.base.family = f[0]; m.base.style = f[1]; m.autoSize = 2; m.box = CGSize(width: 60, height: 20); m.replace(0..<0, with: "Ready to go", style: 0); _ = TextLayout(m); if let q = Fonts.font(m.base) { _ = Fonts.digest(q) } } }
}
