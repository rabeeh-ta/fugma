import Foundation
import CoreGraphics
import CoreText

/// The words of a text over its shapes in a PDF, where nobody sees them. "You won't be able to edit any text in the final PDF. You can still select and copy text when viewing the PDF":
/// https://help.figma.com/hc/en-us/articles/13402894554519
/// `last`: where the last letter begins, and how many characters come before it.
struct Whisper { var words: String, at: CGPoint, size: CGFloat, last: (x: CGFloat, before: Int) }

extension VectorWalk {
  /// The words line by line, each stretch of one size by itself. Pictures of faces and the like are left out, and so are texts along a line, whose letters turn.
  func whispers(_ n: Node) -> [Whisper] {
    guard n.p.type == "TEXT", let gs = n.p.glyphs, !gs.isEmpty, let text = n.p.text, gs.allSatisfy({ $0.rotation == 0 }) else { return [] }
    let m = (try? n.isScaled ? painter.scene.drawnModel(n) : painter.scene.textModel(n)).flatMap { $0.text == text ? $0 : nil }, chars = Array(text.unicodeScalars)
    var lines: [[Glyph]] = []; for g in gs.sorted(by: { ($0.char, $0.position.x) < ($1.char, $1.position.x) }) where g.char >= 0 && g.char < chars.count { if let l = lines.last?.last, abs(l.position.y - g.position.y) < 0.01, l.size == g.size { lines[lines.count - 1].append(g) } else { lines.append([g]) } }
    func said(_ r: Range<Int>) -> String {
      guard let m else { var s = String.UnicodeScalarView(); s.append(contentsOf: chars[r]); return String(s) }; var out = "", i = r.lowerBound
      while i < r.upperBound { var j = i + 1; let id = m.ids.indices.contains(i) ? m.ids[i] : 0; while j < r.upperBound, m.ids.indices.contains(j), m.ids[j] == id { j += 1 }; out += Self.cased(m, i..<j, m.style(id).textCase); i = j }; return out }
    var out: [Whisper] = []
    for (k, l) in lines.enumerated() {
      // The number or dot of a list counts as its first letter, so what comes last there is that letter.
      let l = l.indices.filter { $0 + 1 == l.count || l[$0 + 1].char != l[$0].char }.map { l[$0] }, first = l[0], last = l[l.count - 1], cut = k + 1 == lines.count && m?.truncates == true && last.char + 1 < chars.count
      var end = max(cut ? last.char : k + 1 < lines.count ? lines[k + 1][0].char : chars.count, first.char); while end > first.char, chars[end - 1].properties.isWhitespace { end -= 1 }
      func plain(_ r: Range<Int>) -> String { said(r).filter { !$0.unicodeScalars.contains { $0.properties.isEmojiPresentation || $0.value == 0xFE0F } && !$0.isNewline } }
      let words = plain(first.char..<end) + (cut ? "\u{2026}" : ""), before = plain(first.char..<min(max(last.char, first.char), end)).utf16.count, x = l.map(\.position.x).min()!
      if !words.isEmpty { out.append(Whisper(words: words, at: CGPoint(x: x, y: first.position.y), size: first.size, last: (last.position.x, before))) } }
    return out }
}

extension PDFPen {
  /// Always in a font every Mac has, made as wide as the letters that show, so that marking the words covers those. The font of the design stays out of the file.
  func whisper(_ l: [Whisper]) {
    guard !l.isEmpty else { return }; c.saveGState(); defer { c.restoreGState() }; c.setTextDrawingMode(.invisible)
    for w in l where w.size > 0 {
      let line = CTLineCreateWithAttributedString(NSAttributedString(string: w.words, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica" as CFString, w.size, nil)])), own = CTLineGetOffsetForStringIndex(line, w.last.before, nil), far = w.last.x - w.at.x
      let k = own > 0.01 && far > 0.01 ? min(max(far / own, 0.2), 5) : 1; c.textMatrix = CGAffineTransform(a: k, b: 0, c: 0, d: -1, tx: w.at.x, ty: w.at.y); CTLineDraw(line, c) } }
}
