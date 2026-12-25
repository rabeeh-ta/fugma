import AppKit
import FigCodec

extension Editor {
  /// Sizes and distances of text in a scaled instance can't be changed yet. Says so before anything is typed over it, and is true then.
  func tooSoon(_ c: TextChange, _ l: [Node], quiet: Bool = false) -> Bool {
    guard c.isLength, let root, l.contains(where: { abs($0.grown - 1) > 1e-6 }) else { return false }
    if !quiet { Toast.show(Scene.sized.message, .info, in: root) }; return true }
}
