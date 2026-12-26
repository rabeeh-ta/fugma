import Foundation
import CoreText

/// What many texts have in common while one piece of work goes through them: the same words in the same look are arranged once.
/// Everything is found by what it was made from, so nothing in here is ever out of date. Used from several threads.
final class Shelf: @unchecked Sendable {
  /// What decides how a text is arranged. Its colours don't.
  private struct Laid: Hashable {
    let m: TextModel
    init(_ q: TextModel) {
      var m = TextModel(); m.chars = q.chars; m.ids = q.ids; m.base = q.base; m.styles = q.styles; m.base.color = nil; for (k, v) in m.styles where v.color != nil { m.styles[k]!.color = nil }
      m.alignH = q.alignH; m.alignV = q.alignV; m.autoSize = q.autoSize; m.box = CGSize(width: q.autoSize == 1 ? 0 : q.box.width, height: q.autoSize == 0 ? q.box.height : 0)
      m.paragraphGap = q.paragraphGap; m.indent = q.indent; m.maxLines = q.maxLines; m.truncates = q.truncates; m.paras = q.paras; m.snug = q.snug; m.listGap = q.listGap; m.hangsMarks = q.hangsMarks; m.hangsList = q.hangsList; self.m = m }
    /// The same text in any box.
    init(shapeOf q: TextModel) { var m = Laid(q).m; m.box = .zero; m.autoSize = 0; m.alignH = 0; m.alignV = 0; m.maxLines = 0; m.truncates = false; m.paragraphGap = 0; m.indent = 0; m.snug = false; m.listGap = nil; m.hangsMarks = false; m.hangsList = false; self.m = m }
    static func == (a: Laid, b: Laid) -> Bool { let a = a.m, b = b.m
      return a.chars == b.chars && a.ids == b.ids && a.base == b.base && a.styles == b.styles && a.alignH == b.alignH && a.alignV == b.alignV && a.autoSize == b.autoSize && a.box == b.box && a.paragraphGap == b.paragraphGap && a.indent == b.indent && a.maxLines == b.maxLines && a.truncates == b.truncates && a.paras == b.paras && a.snug == b.snug && a.listGap == b.listGap && a.hangsMarks == b.hangsMarks && a.hangsList == b.hangsList }
    func hash(into h: inout Hasher) { h.combine(m.chars.count); for c in m.chars.prefix(24) { h.combine(c.value) }; h.combine(m.base.size); h.combine(m.base.style); h.combine(m.box.width); h.combine(m.box.height) }
  }
  private let lock = NSLock(); private var laid: [Laid: TextLayout?] = [:], letters = 0, shapes: [Laid: TextLayout.Shaped] = [:]
  /// What the step before used. While something is dragged each step needs most of it again.
  private var before: Shelf?
  init(after s: Shelf? = nil) { before = s }
  /// At the end of a step: what the next one may use, or nil if there is nothing or far too much.
  func left() -> Shelf? { lock.lock(); defer { lock.unlock() }; before = nil; return laid.isEmpty || letters > 60_000 ? nil : self }
  private struct Facts: Hashable { let old: Data?, used: [String], sizes: [CGFloat], axes: [[TextStyle.Axis]] }
  private var facts: [Facts: Data] = [:]
  private var looks: [Int: (edit: Data?, f: [String: Data])] = [:]
  /// Texts of frames that arrange their layers, as they are in the file.
  private var models: [Int: (edit: Data?, style: Int, styleEdit: Data?, m: TextModel?)] = [:]

  func layout(_ m: TextModel) -> TextLayout? {
    let k = Laid(m), q = Laid(shapeOf: m); lock.lock(); let known = laid[k], old = before; var shape = shapes[q]; lock.unlock(); if let known { return known }
    var l: TextLayout?; if let old { old.lock.lock(); l = old.laid[k] ?? nil; if shape == nil { shape = old.shapes[q] }; old.lock.unlock() }
    if l == nil { let used = shape; used?.busy.lock(); l = TextLayout(m, known: used) { shape = $0 }; used?.busy.unlock() }; lock.lock(); defer { lock.unlock() }
    letters += m.chars.count; if letters > 150_000 { laid = [:]; shapes = [:]; letters = m.chars.count }; laid[k] = .some(l); if let shape { shapes[q] = shape }; return l }
  /// Texts in instances, with the records each was read from. While something is dragged every step begins with the same ones, so they are read once.
  private var insides: [UInt64: (from: [Data?], m: TextModel?)] = [:]
  func inside(_ n: Node, _ s: Scene, _ f: () -> TextModel?) -> TextModel? {
    // What a variable decides can change without any of these records.
    guard n.p.binds?.isEmpty != false, s.modes.reads || !s.sawLinks else { return f() }
    var deps = [n.index], key = PathKey(), k = n.nearest; key.append(s.guid(of: n.index)); while let c = k { deps.append(c.index); key.append(s.guid(of: c.index)); k = c.insideInstance ? c.nearest : nil }
    if let i = n.p.textStyle.flatMap({ s.byGUID[$0] }) { guard (try? s.load(i))?.binds?.isEmpty != false else { return f() }; deps.append(i) }
    let now = deps.map { s.doc.edits[$0] }; lock.lock(); let old = before; var known = insides[key.bits]; lock.unlock(); if known == nil, let old { old.lock.lock(); known = old.insides[key.bits]; old.lock.unlock() }
    let m = known.map { $0.from == now } == true ? known!.m : f(); lock.lock(); if insides.count > 4000 { insides = [:] }; insides[key.bits] = (now, m); lock.unlock(); return m }
  /// The text fields of a shared style.
  func look(_ i: Int, _ s: Scene) throws -> [String: Data] {
    let e = s.doc.edits[i]; lock.lock(); let known = looks[i]; lock.unlock(); if let known, known.edit == e { return known.f }
    let f = try s.fields("NodeChange", s.doc.bytes(i)).filter { Scene.textFields.contains($0.key) }; lock.lock(); looks[i] = (e, f); lock.unlock(); return f }
  func facts(_ old: Data?, _ used: [TextStyle], _ f: () throws -> Data) rethrows -> Data {
    let k = Facts(old: old, used: used.flatMap { [$0.family, $0.style] }, sizes: used.map(\.size), axes: used.map(\.variations)); lock.lock(); let known = facts[k]; lock.unlock(); if let known { return known }
    let d = try f(); lock.lock(); if facts.count > 2000 { facts = [:] }; facts[k] = d; lock.unlock(); return d }
  func model(_ i: Int, _ s: Scene, _ f: () -> TextModel?) -> TextModel? {
    let e = s.doc.edits[i]; lock.lock(); let known = models[i]; lock.unlock()
    if let known, known.edit == e, known.style < 0 || s.doc.edits[known.style] == known.styleEdit { return known.m }
    let m = f(), style = s.textStyle(of: i) ?? -1; lock.lock(); if models.count > 4000 { models = [:] }; models[i] = (e, style, style < 0 ? nil : s.doc.edits[style], m); lock.unlock(); return m }
}

/// Bytes being put together. Faster than `Writer` for the thousands of small numbers of a text.
struct Bytes {
  var b: [UInt8] = []
  mutating func uint(_ v: Int) { var n = v; repeat { let c = UInt8(n & 127); n >>= 7; b.append(n > 0 ? c | 128 : c) } while n > 0 }
  mutating func int(_ v: Int) { uint(v < 0 ? ~v << 1 | 1 : v << 1) }
  mutating func float(_ v: CGFloat) {
    let q = Float(v).bitPattern, r = q >> 23 | q << 9
    if r & 255 == 0 { b.append(0) } else { b.append(UInt8(truncatingIfNeeded: r)); b.append(UInt8(truncatingIfNeeded: r >> 8)); b.append(UInt8(truncatingIfNeeded: r >> 16)); b.append(UInt8(truncatingIfNeeded: r >> 24)) } }
}
/// What is worked out from a text, written but for the numbers of the letters' outlines. Those depend on what else was written before.
struct Draft { var b: [UInt8] = [], holes: [(at: Int, shape: TextLayout.Shape)] = [], silent = false }

/// A changed text, worked out as far as that is possible without changing anything.
struct TextWork {
  var ch: [String: Data?], draft: Draft, size: CGSize, changed: Bool, was: String, name: String?, autoSize: Int, alignH: Int
  /// The same way `Scene.shift` says it.
  func shift(from old: CGSize, in parent: Node?) -> CGPoint {
    guard autoSize == 1, (parent?.p.stack ?? 0) == 0 else { return .zero }; return CGPoint(x: (old.width - size.width) * [0, 0.5, 1, 0][min(alignH, 3)], y: 0) }
}

/// Numbers of the fields that say where letters are, so that they are looked up once. nil: this file's schema has no such field.
final class LetterFields {
  let size, baselines, glyphs, decorations, links, offsets, lines, meta, cut, tall: Int?
  let position, width, lineY, lineHeight, ascent, first, end: Int?
  let blob, at, style, fontSize, char, advance, emoji, emojiSet, turn: Int?
  let rects, decoStyle, direction: Int?
  let apple, ltr, rtl: Int
  init(_ s: Schema) {
    func f(_ t: String) -> (String) -> Int? { let d = s.index[t].map { s.defs[$0] }; return { d?.id($0) } }
    let d = f("DerivedTextData"), b = f("Baseline"), g = f("Glyph"), o = f("Decoration"), w = f("Directionality")
    size = d("layoutSize"); baselines = d("baselines"); glyphs = d("glyphs"); decorations = d("decorations"); links = d("hyperlinkBoxes"); offsets = d("logicalIndexToCharacterOffsetMap"); lines = d("derivedLines"); meta = d("fontMetaData"); cut = d("truncationStartIndex"); tall = d("truncatedHeight")
    position = b("position"); width = b("width"); lineY = b("lineY"); lineHeight = b("lineHeight"); ascent = b("lineAscent"); first = b("firstCharacter"); end = b("endCharacter")
    blob = g("commandsBlob"); at = g("position"); style = g("styleID"); fontSize = g("fontSize"); char = g("firstCharacter"); advance = g("advance"); emoji = g("emojiCodePoints"); emojiSet = g("emojiImageSet"); turn = g("rotation")
    rects = o("rects"); decoStyle = o("styleID"); direction = f("DerivedTextLineData")("directionality"); apple = f("EmojiImageSet")("APPLE") ?? 0; ltr = w("LTR") ?? 0; rtl = w("RTL") ?? 0 }
}

extension Scene {
  /// Arranges a text, or takes the arrangement of an equal one.
  func laid(_ m: TextModel) -> TextLayout? { shelf?.layout(m) ?? (shelf == nil ? TextLayout(m) : nil) }
  /// The record of the shared style a text follows.
  func textStyle(of i: Int) -> Int? {
    let def = doc.schema.index["NodeChange"]!, want = doc.schema.defs[def].id("styleIdForText") ?? -1, plan = doc.schema.plan; var g: GUID?
    try? record(i) { r in while true { let id = try r.varuint(); if id == 0 { return }; if id == want { g = try self.style(&r); return }; try r.skip(plan, plan.op(def, id)) } }
    return g.flatMap { byGUID[$0] } }

  func draft(_ m: TextModel, _ l: TextLayout, _ meta: Data) throws -> Draft {
    var o = Draft(), w = Bytes(); let f = letterFields; w.b.reserveCapacity(120 + l.marks.count * 40); o.holes.reserveCapacity(l.marks.count); o.silent = f.blob == nil || f.glyphs == nil
    func point(_ p: CGPoint) { w.float(p.x); w.float(p.y) }
    if let i = f.size { w.uint(i); w.float(l.content.width); w.float(l.content.height) }
    if !m.chars.isEmpty {
      if let i = f.baselines { let all = l.listed; w.uint(i); w.uint(all.count)
        for q in all { if let i = f.position { w.uint(i); point(CGPoint(x: q.x, y: q.baseline)) }; if let i = f.width { w.uint(i); w.float(q.width) }; if let i = f.lineY { w.uint(i); w.float(q.top) }; if let i = f.lineHeight { w.uint(i); w.float(q.tall) }
          if let i = f.ascent { w.uint(i); w.float(q.ascent) }; if let i = f.first { w.uint(i); w.uint(q.range.lowerBound) }; if let i = f.end { w.uint(i); w.uint(q.next) }; w.uint(0) } }
      if let i = f.glyphs { w.uint(i); w.uint(l.marks.count)
        for g in l.marks {
          if g.emoji.isEmpty, let s = g.shape { if let i = f.blob { w.uint(i) }; o.holes.append((w.b.count, s)) }
          if let i = f.at { w.uint(i); point(g.at) }; if g.char == nil || g.lead, let i = f.style { w.uint(i); w.uint(g.style) }
          if let i = f.fontSize { w.uint(i); w.float(g.size) }; if let c = g.char, !g.lead, let i = f.char { w.uint(i); w.uint(c) }
          if let i = f.advance { w.uint(i); w.float(g.advance) }
          if !g.emoji.isEmpty { if let i = f.emoji { w.uint(i); w.uint(g.emoji.count); g.emoji.forEach { w.uint($0) } }; if let i = f.emojiSet { w.uint(i); w.uint(f.apple) } }
          if let i = f.turn { w.uint(i); w.float(0) }; w.uint(0) } }
      else { for g in l.marks { if g.emoji.isEmpty, let s = g.shape { o.holes.append((w.b.count, s)) } } }
      if !l.decorations.isEmpty, let i = f.decorations { w.uint(i); w.uint(l.decorations.count)
        for d in l.decorations { if let i = f.rects { w.uint(i); w.uint(d.rects.count); for r in d.rects { w.float(r.minX); w.float(r.minY); w.float(r.width); w.float(r.height) } }; if let i = f.decoStyle { w.uint(i); w.uint(d.style) }; w.uint(0) } }
      if !l.links.isEmpty, let i = f.links { w.uint(i); w.b.append(contentsOf: try linkBoxes(l)) }
      if let i = f.offsets { let all = l.offsets; w.uint(i); w.uint(all.count); all.forEach { w.float($0) } }
      if let i = f.lines { w.uint(i); w.uint(l.paragraphs.count); for p in l.paragraphs { if let i = f.direction { w.uint(i); w.uint(p ? f.rtl : f.ltr) }; w.uint(0) } }
    }
    if let i = f.meta { w.uint(i); w.b.append(contentsOf: meta) }; if let i = f.cut { w.uint(i); w.int(l.shown) }; if let i = f.tall { w.uint(i); w.float(l.shownHeight) }
    w.uint(0); o.b = w.b; return o
  }
  /// Puts in the numbers of the outlines. New outlines are added to the file in the order the letters come.
  func finished(_ d: Draft) -> Data {
    var o = Bytes(); o.b.reserveCapacity(d.b.count + d.holes.count * 4); var from = 0
    d.b.withUnsafeBufferPointer { b in for h in d.holes { let n = outline(h.shape); if d.silent { continue }; o.b.append(contentsOf: UnsafeBufferPointer(rebasing: b[from..<h.at])); o.uint(n); from = h.at }; o.b.append(contentsOf: UnsafeBufferPointer(rebasing: b[from...])) }
    return Data(o.b)
  }
  /// The number of a letter's outline. Each outline is added to the file once.
  private func outline(_ s: TextLayout.Shape) -> Int {
    let id = ObjectIdentifier(s.font), f: LetterFont
    if let k = letterFonts[id] { f = k } else {
      let u = CGFloat(CTFontGetUnitsPerEm(s.font)), v = (CTFontCopyVariation(s.font) as? [Int: CGFloat] ?? [:]).sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ",")
      let name = "\(CTFontCopyPostScriptName(s.font))|\(Fonts.url(s.font)?.path ?? "")|\(v)|", n = letterNames[name] ?? letterNames.count; letterNames[name] = n
      // The font is kept, or another one could come to stand at the same address.
      f = LetterFont(font: s.font, number: n, big: CTFontCreateCopyWithAttributes(s.font, u, nil, nil), unit: u); if letterFonts.count > 300 { letterFonts = [:] }; letterFonts[id] = f }
    let key = f.number << 16 | Int(s.glyph); if let n = outlineNumbers[key] { return n }
    let n = doc.addBlob(record: Self.record(CTFontCreatePathForGlyph(f.big, s.glyph, nil), f.unit)); outlineNumbers[key] = n; return n
  }
}
struct LetterFont { let font: CTFont, number: Int, big: CTFont, unit: CGFloat }
