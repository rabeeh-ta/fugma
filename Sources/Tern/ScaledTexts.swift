import AppKit
import FigCodec

extension Editor {
  /// Not every look can be given to a text in a scaled instance yet. Says so before anything is typed over it, and is true then.
  func tooSoon(_ c: TextChange, _ l: [Node], quiet: Bool = false) -> Bool {
    guard let g = engine, let root, let why = g.sync({ l.lazy.compactMap { g.scene.unfit($0, c) }.first }) else { return false }
    if !quiet { Toast.show(why.message, .info, in: root) }; return true }
}
