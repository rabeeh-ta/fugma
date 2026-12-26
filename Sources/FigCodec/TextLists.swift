import Foundation
import CoreText

/// One paragraph: whether it is an item of a list, and how deep.
public struct TextParagraph: Equatable {
  /// 0 plain, 1 numbered, 2 with a bullet. Higher ones are kinds of lines that can't be laid out here.
  public var kind = 0, level = 0
  /// How far the numbers start after one, and whether a list begins here.
  var start = 0, first = false
  /// Which way it runs. 0: as its first letter does, 1: left to right, 2: right to left.
  public var side = 0
  /// The entry as written in the file. nil for a new one.
  var raw: Data?
  init() {}
  /// What a line break in this paragraph makes: another item of the same list.
  var next: TextParagraph { var p = self; p.first = false; p.start = 0; p.raw = kind == 0 && level == 0 ? raw : nil; return p }
}

extension TextModel {
  /// The paragraph that holds character `i`.
  public func paragraph(at i: Int) -> Int { chars.prefix(i).reduce(0) { $0 + ($1 == "\n" ? 1 : 0) } }
  /// The paragraphs a selection touches. A selection that ends just after a line break does not reach the next one.
  public func paragraphs(_ r: Range<Int>?) -> ClosedRange<Int> {
    guard let r else { return 0...(paras.count - 1) }
    let a = paragraph(at: r.lowerBound); return a...max(a, min(paragraph(at: r.count > 1 && chars[r.upperBound - 1] == "\n" ? r.upperBound - 1 : r.upperBound), paras.count - 1)) }
  /// The kind of list a stretch is, or nil when it is several.
  public func list(_ r: Range<Int>?) -> Int? { let k = Set(paras[paragraphs(r)].map(\.kind)); return k.count == 1 ? k.first : nil }

  /// How far in a paragraph stands, in a list or not.
  public func level(_ r: Range<Int>?) -> Int { paras[paragraphs(r).lowerBound].level }

  /// Marks where each list begins.
  mutating func number() {
    for i in paras.indices {
      var first = paras[i].kind != 0
      if first { var k = i - 1; while k >= 0, paras[k].kind != 0, paras[k].level > paras[i].level { k -= 1 }
        if k >= 0, paras[k].kind == paras[i].kind, paras[k].level == paras[i].level { first = false } }
      if paras[i].first != first { paras[i].first = first; paras[i].raw = nil } }
  }
  /// What stands in front of each paragraph.
  func markers() -> [String] {
    var at: [Int: Int] = [:]
    return paras.map { p in
      guard p.kind == 1 || p.kind == 2, p.level > 0 else { at = [:]; return "" }
      for k in at.keys where k > p.level { at[k] = nil }
      if p.kind == 2 { at[p.level] = nil; return "\u{2022}" }
      let n = p.first || at[p.level] == nil ? 1 + p.start : at[p.level]! + 1; at[p.level] = n
      return Self.count(n, p.level) + "." }
  }
  /// The numbers and dots in front of the paragraphs, for tests.
  public var marks: [String] { markers() }
  /// What typing these letters and a space begins: 1 a numbered list, 2 one with dots.
  public static func listStart(_ s: String) -> (kind: Int, from: Int)? {
    if s == "-" || s == "*" || s == "•" { return (2, 1) }; guard let e = s.last, e == "." || e == ")", s.count < 7, s.dropLast().allSatisfy({ $0.isASCII && $0.isNumber }), let n = Int(s.dropLast()) else { return nil }; return (1, n) }
  /// 1, 2, 3, then a, b, c, then i, ii, iii.
  static func count(_ n: Int, _ level: Int) -> String {
    guard n > 0 else { return String(n) }
    switch (level - 1) % 3 {
    case 1: var k = n, s = ""; while k > 0 { k -= 1; s = String(UnicodeScalar(UInt8(97 + k % 26))) + s; k /= 26 }; return s
    case 2: guard n < 4000 else { return String(n) }; var k = n, s = ""
      for (v, t) in [(1000, "m"), (900, "cm"), (500, "d"), (400, "cd"), (100, "c"), (90, "xc"), (50, "l"), (40, "xl"), (10, "x"), (9, "ix"), (5, "v"), (4, "iv"), (1, "i")] { while k >= v { s += t; k -= v } }; return s
    default: return String(n) }
  }
}

extension Scene {
  private func value(_ v: Int) -> Data { encoded(v) }
  private func signed(_ v: Int) -> Data { encoded(v < 0 ? ~v << 1 | 1 : v << 1) }

  // MARK: Reading and writing paragraphs
  func paragraphs(_ lines: Data?, _ need: Int) throws -> [TextParagraph] {
    var out = try items("TextLineData", lines).prefix(need).map { d -> TextParagraph in
      let f = try fields("TextLineData", d); var p = TextParagraph(); p.raw = d
      if let v = f["lineType"] { p.kind = try read(v) { try $0.varuint() } }; if let v = f["indentationLevel"] { p.level = try read(v) { try $0.varint() } }
      if let v = f["listStartOffset"] { p.start = try read(v) { try $0.varint() } }; if let v = f["isFirstLineOfList"] { p.first = v == Data([1]) }; if let v = f["sourceDirectionality"] { p.side = min(try read(v) { try $0.varuint() }, 2) }; return p }
    while out.count < need { out.append(TextParagraph()) }
    return out
  }
  func line(_ p: TextParagraph) throws -> Data {
    if let r = p.raw { return r }
    let auto = doc.schema.index["SourceDirectionality"].flatMap { doc.schema.defs[$0].fields.first { $0.name == ["AUTO", "LTR", "RTL"][p.side] }?.id } ?? 0
    let f: [String: Data?] = ["lineType": value(p.kind), "styleId": signed(0), "indentationLevel": signed(p.level), "sourceDirectionality": value(auto), "listStartOffset": signed(p.start), "isFirstLineOfList": Data([p.first ? 1 : 0]), "directionality": p.side == 0 ? nil : value(p.side - 1), "directionalityIntent": p.side == 0 ? nil : value(1)]
    return try rewrite("TextLineData", Data([0]), f.filter { (try? fieldID("TextLineData", $0.key)) != nil })
  }

  // MARK: Changes that leave a shared style in place
  public func adornment(_ m: inout TextModel, _ r: Range<Int>?, _ c: TextChange) throws -> Bool { try adorn(&m, r, c) }
  /// Lists, lines under or through letters, links and cutting off. nil when the change is not one of those.
  func adorn(_ m: inout TextModel, _ r: Range<Int>?, _ c: TextChange) throws -> Bool {
    switch c {
    case .list(let k): for i in m.paragraphs(r) { m.paras[i].kind = k; m.paras[i].level = k == 0 ? 0 : max(1, m.paras[i].level); m.paras[i].start = 0; m.paras[i].raw = nil }; m.number()
    case .listFrom(let n): for i in m.paragraphs(r).prefix(1) where m.paras[i].kind == 1 { m.paras[i].start = n - 1; m.paras[i].raw = nil }; m.number()
    // "Delete the counter, but keep the same level of indentation": https://help.figma.com/hc/en-us/articles/360040449773
    case .bare: for i in m.paragraphs(r) { m.paras[i].kind = 0; m.paras[i].start = 0; m.paras[i].raw = nil }; m.number()
    case .indent(let by):
      for i in m.paragraphs(r) where m.paras[i].kind != 0 || by < 0 && m.paras[i].level > 0 { let l = m.paras[i].level + by; if l < 1 { m.paras[i].kind = 0 }; m.paras[i].level = min(max(l, 0), 5); m.paras[i].raw = nil }; m.number()
    case .side(let v): turn(&m, r, v)
    case .link(let to):
      let link = try to.map(link(to:))
      if link == nil, m.base.link != nil { m.base.link = nil; m.layer["hyperlink"] = .some(nil) }
      let under = m.base.decoration, all = r ?? 0..<m.chars.count
      try cover(&m, all) { old, s, _ in
        if link == nil, s.link != nil { s.decoration = under } else if link != nil { s.decoration = 1 }; s.link = link
        return ["hyperlink": link, "textDecoration": link != nil ? value(1) : old["hyperlink"] == nil ? old["textDecoration"] : nil] }
    case .decoration(let v):
      guard m.sharesStyle else { return false }
      let under = m.base.decoration, all = r ?? 0..<m.chars.count
      try cover(&m, all) { _, s, _ in s.decoration = v; return ["textDecoration": v == 0 && under == 0 ? nil : value(v)] }
    case .emphasis(let italic, let on): return try emphasize(&m, r ?? 0..<m.chars.count, italic: italic, on)
    case .truncate(let on):
      m.truncates = on; m.layer["textTruncation"] = .some(on ? value(1) : nil); if !on { m.maxLines = 0; m.layer["maxLines"] = .some(nil) } else if m.autoSize != 0, m.maxLines == 0 { m.maxLines = 1; m.layer["maxLines"] = .some(signed(1)) }
    case .maxLines(let n): m.truncates = true; m.layer["textTruncation"] = .some(value(1)); m.maxLines = max(n, 0); m.layer["maxLines"] = .some(n > 0 ? signed(n) : nil)
    default: return false }
    return true
  }
  /// Gives a stretch some values on top of the shared style it has, the way the format writes it: the style stays, and the entry says it goes over it.
  /// `write` gets the entry as it is, how the letters look, which it changes, and the shared style they have.
  func cover(_ m: inout TextModel, _ r: Range<Int>, _ write: ([String: Data], inout TextStyle, Data?) throws -> [String: Data?]) throws {
    guard !r.isEmpty else { return }
    for id in Set(m.ids[r]).sorted() {
      var s = m.style(id); let old = m.raw[id] ?? Data([0]), f = try fields("NodeChange", old); var own = f["styleIdForText"] ?? (m.sharesStyle ? m.sharedID : nil); if let d = own, try read(d, { try style(&$0) }).map({ $0 == Self.noStyle }) ?? true { own = nil }; var ch = try write(f, &s, own)
      let mine = id != 0 && !m.ids.indices.contains { m.ids[$0] == id && !r.contains($0) }, to = mine ? id : (m.raw.keys.max() ?? 0) + 1
      if let own, has("NodeChange", "isOverrideOverTextStyle") { ch["styleIdForText"] = own; ch["isOverrideOverTextStyle"] = Data([1]) }
      ch["styleID"] = encoded(to); let raw = try rewrite("NodeChange", old, ch), left = try fields("NodeChange", raw)
      // Nothing of its own any more: the letters go back to the layer's style.
      if left.keys.allSatisfy({ ["styleID", "isOverrideOverTextStyle", "styleIdForText"].contains($0) }), left["styleIdForText"] == nil || left["styleIdForText"] == m.sharedID {
        for i in r where m.ids[i] == id { m.ids[i] = 0 }; if mine { m.raw[id] = nil; m.styles[id] = nil }; continue }
      m.raw[to] = raw; m.styles[to] = s; if !mine { m.fresh.insert(to); for i in r where m.ids[i] == id { m.ids[i] = to } }
    }
  }
  private func has(_ type: String, _ field: String) -> Bool { (try? fieldID(type, field)) != nil }
  /// Where a link goes, as people would type it.
  public func address(_ s: TextStyle) -> String? {
    guard let d = s.link, let f = try? fields("Hyperlink", d) else { return nil }
    if let u = f["url"] { return try? read(u) { try $0.string() } }; return f.isEmpty ? nil : "" }
}

extension TextLayout {
  /// The room a list item keeps free on its left: one and a half times the size of its first letter for every level.
  static func inset(_ p: TextParagraph, _ size: CGFloat) -> CGFloat { 1.5 * size * CGFloat(max(p.level, 0)) }
  /// Bullets and numbers stand on the other side of text that runs from right to left.
  static func placed(_ front: [Mark], _ l: Line, _ inset: CGFloat, _ rtl: Bool, out: CGFloat = 0) -> [Mark] {
    front.map { g in var g = g; let wide = g.advance * g.size; g.at.x = rtl ? l.width + inset - g.at.x - wide : g.at.x - out - l.x; g.at.y += l.baseline; return g } }
  /// The bullet or number before a paragraph. A bullet stands in the middle of the free room, a number ends a third of the font size before the text.
  static func marker(_ text: String, _ kind: Int, inset: CGFloat, font: CTFont, size: CGFloat, char: Int, style: Int) -> [Mark] {
    let l = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [kCTFontAttributeName as NSAttributedString.Key: font])); var out: [Mark] = [], x: CGFloat = 0
    for run in CTLineGetGlyphRuns(l) as! [CTRun] {
      let n = CTRunGetGlyphCount(run), f = (CTRunGetAttributes(run) as! [CFString: Any])[kCTFontAttributeName] as! CTFont
      var gs = [CGGlyph](repeating: 0, count: n), ad = [CGSize](repeating: .zero, count: n), all = [CGSize](repeating: .zero, count: n); CTRunGetGlyphs(run, CFRange(), &gs); CTRunGetAdvances(run, CFRange(), &ad); CTFontGetAdvancesForGlyphs(f, .horizontal, &gs, &all, n); let own = Fonts.widths(f, gs)
      for k in 0..<n { out.append(Mark(shape: Shape(font: f, glyph: gs[k]), at: CGPoint(x: x, y: 0), size: size, char: char, advance: own[k].width / size, style: style, lead: true)); x += ((own[k].width + ad[k].width - all[k].width) / size * 1024).rounded(.toNearestOrAwayFromZero) * size / 1024 } }
    let from = kind == 2 ? inset - 0.75 * size - x / 2 : inset - size / 3 - x
    for k in out.indices { out[k].at.x += from }
    return out
  }
}
