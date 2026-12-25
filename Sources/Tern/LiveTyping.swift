import AppKit
import FigCodec

/// While someone types in a frame that lines up its layers, or in a group, everything around the text makes room for it at once.
/// Nothing is recorded until they are done: each try is taken back before the next one, and before the text is written.
final class LiveTyping {
  private unowned let text: TextEditing; private let editor: Editor, node: Node, around: [Node]; private var asked = false
  /// The size of the text that the design around it was last laid out for.
  private(set) var told: CGSize?
  private var cost = 0.0, timer: Timer?
  init?(_ t: TextEditing, _ e: Editor, _ n: Node?) {
    // Texts that change along are always drawn anew, also where nothing around them moves.
    guard let n else { return nil }; let l = t.mates.isEmpty ? [n.stirs].compactMap { $0 } : ([n] + t.mates.map(\.node)).map { $0.stirs ?? $0 }; guard !l.isEmpty else { return nil }; text = t; editor = e; node = n; around = l }

  /// Where the text stands now, with `size` as it is drawn. nil until something was tried.
  func place(_ m: TextModel, _ size: CGSize) -> CGAffineTransform? {
    guard let told, let s = editor.engine?.scene.shift(m, from: told, to: size, in: node.parent) else { return nil }; return node.toPage.translatedBy(x: s.x, y: s.y) }

  /// Called after every change to the text. Only another size moves anything, unless other texts change along.
  func follow(_ size: CGSize, from first: CGSize) {
    let last = told ?? first; guard !text.mates.isEmpty || abs(size.width - last.width) > 0.01 || abs(size.height - last.height) > 0.01 else { return }
    timer?.invalidate(); timer = nil
    // In a design where this takes long it waits for a pause, so the letters never do. Very many texts wait until typing ends.
    if cost > 0.25 { return }
    if cost > 0.012 { timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: false) { [weak self] _ in self?.go() } } else { go() } }
  private func go() {
    let n = node; asked = true; editor.hands.attempt(around) { [weak self] g in
      guard let self else { throw Refusal("Typing has ended") }; let m = text.model, size = text.drawn, t = CACurrentMediaTime()
      let t2 = text, s = t2.mates.isEmpty ? try g.scene.changeText(n) { try $0.write(n, m) } : try g.scene.changeTexts([(n, m)] + t2.mates.map { ($0.node, t2.told($0)) }); told = size; cost = CACurrentMediaTime() - t
      DispatchQueue.main.async { [weak self] in self?.text.settled() }; return s } }
  /// Puts the design back as it was before typing.
  func stop() { timer?.invalidate(); timer = nil; if asked { editor.hands.stop() } }
  var isTrying: Bool { told != nil && editor.hands.isTrying }
}
