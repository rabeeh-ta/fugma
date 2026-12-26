import AppKit
import FigCodec

/// Letters copied while typing, as long as they are what was copied last. Other apps get the plain words, which lie beside the ticket.
final class WordClip {
  static let kind = NSPasteboard.PasteboardType("local.tern.words"); private static var current: WordClip?, queue = DispatchQueue(label: "words")
  let ticket = UUID().uuidString, words: CopiedWords
  private init(_ w: CopiedWords) { words = w }
  static var ready: CopiedWords? { current.flatMap { TextEditing.board.string(forType: kind) == $0.ticket ? $0.words : nil } }
  /// Beside the plain words that are on the clipboard already.
  static func put(_ w: CopiedWords, _ g: Engine) { let c = WordClip(w); TextEditing.board.setString(c.ticket, forType: kind); current = c; queue.async { g.sync { try? w.pack(g.archive) } } }     // now, as the file may be closed by the time it is pasted
  static func settle() { queue.sync {} }
}

extension TextEditing {
  /// The look of the letters that were just copied.
  func keepLook() { guard let g = editor.engine, let w = try? g.sync({ try g.scene.copied(selection, of: model, in: node) }) else { return }; WordClip.put(w, g) }
  /// Puts copied letters in with their look. Several texts that change along take over the words only, as with typing. False when something else was copied last, or when it can't be done here.
  func pasteWords() -> Bool {
    guard let w = WordClip.ready, let g = editor.engine else { return false }; if !w.isFrom(g.scene) { WordClip.settle() }; let r = selection
    return exchange { s, m in try s.paste(w, into: &m, r, in: node, g.archive) } }
  /// Paste properties while typing: onto the letters that are selected, or those around the caret that look alike. Texts with the same words get it at the same letters.
  func wear(_ look: LayerLook) {
    guard let g = editor.engine else { return }; let r = selection
    alter { s, m, _ in let (k, came) = try s.ready(look, g.archive), q = r.isEmpty ? m.alike(at: r.lowerBound) : r, all = q == 0..<m.chars.count; try s.wear(k, &m, q, in: node); if let came { arrived.append(came) }
      for i in mates.indices { var o = told(mates[i]); guard all || o.chars == model.chars else { continue }; try s.wear(k, &o, all ? 0..<o.chars.count : q, in: mates[i].node); mates[i].model = o } } }
}
