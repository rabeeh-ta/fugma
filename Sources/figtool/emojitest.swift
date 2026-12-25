import Foundation
import FigCodec

/// figtool folder emojitest : emoji found by their codes and keywords, and which colons begin one.
func emojiTest() -> Bool {
  var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let t0 = Date(), n = Emoji.all.count, ms = Date().timeIntervalSince(t0) * 1000; check("the table", n > 1800, "\(n)"); check("read quickly", ms < 200, "\(ms) ms")
  check("each has a sign, a code and a name", Emoji.all.allSatisfy { !$0.sign.isEmpty && !$0.codes[0].isEmpty && !$0.title.isEmpty }); check("codes stand for one each", Set(Emoji.all.flatMap(\.codes)).count == Emoji.all.flatMap(\.codes).count)
  check("by code", Emoji.named("heart")?.sign == "\u{2764}\u{FE0F}" && Emoji.named("TADA")?.sign == "\u{1F389}" && Emoji.named("+1")?.sign == "\u{1F44D}" && Emoji.named("nothing_like_it") == nil)
  func first(_ q: String) -> [String] { Emoji.search(q).prefix(6).map { $0.codes[0] } }; check("the closest first", first("heart").first == "heart", "\(first("heart"))"); check("the shortest code first", first("hea").first == "heart" && first("smi").first == "smile", "\(first("hea"))"); check("by keyword", Emoji.search("plus").contains { $0.codes.contains("heavy_plus_sign") }, "\(first("plus"))"); check("by the start", first("smi").allSatisfy { $0.hasPrefix("smi") }, "\(first("smi"))"); check("nothing for nonsense", Emoji.search("qqxz").isEmpty && Emoji.search("").isEmpty); check("not endless", Emoji.search("a").count == 40)
  var slow = 0.0; for q in ["a", "he", "heart", "zzz"] { let t = Date(); _ = Emoji.search(q); slow = max(slow, Date().timeIntervalSince(t) * 1000) }; check("fast enough to type along", slow < 120, "\(slow) ms")
  func code(_ s: String) -> String { var m = TextModel(); m.replace(0..<0, with: s, style: 0); return m.emojiCode(before: m.chars.count).map { "\($0.range) \($0.word)\($0.closed ? " closed" : "")" } ?? "none" }
  for (s, want) in [(":he", "0..<3 he"), ("I :heart", "2..<8 heart"), ("I :heart:", "2..<9 heart closed"), ("(:smile", "1..<7 smile"), ("line\n:fire:", "5..<11 fire closed"), (":+1", "0..<3 +1"), ("10:30", "none"), ("http:abc", "none"), (":", "none"), ("::", "none"), (":-", "none"), (": a", "none"), (":1", "none"), ("a: b", "none"), (":two words", "none")] { let now = code(s); check("“\(s)”", now == want, now) }
  print("emojitest: \(ok) checks passed, \(bad) failed"); return bad == 0 }
