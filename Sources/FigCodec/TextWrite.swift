import Foundation
import CoreText
import CryptoKit

/// One change to how text looks. Applies to a stretch of the text or to the whole layer.
public enum TextChange {
  /// Without a style, each stretch keeps the closest weight the new family has.
  case font(String, String?)
  /// Slanted, or else bold, or not any more. Over a text style, which stays.
  case emphasis(italic: Bool, on: Bool)
  /// Only the parts whose font is not on this Mac get the new family.
  case replaceMissing(String)
  case size(CGFloat), line(TextStyle.Measure), spacing(TextStyle.Measure), decoration(Int), color([CGFloat]), textCase(Int)
  /// On the line, subscript or superscript.
  case position(Int)
  /// 0 plain, 1 numbered, 2 bullets. How many levels deeper. A web address or a layer, or nil for no link.
  case list(Int), indent(Int), link(LinkGoal?)
  /// Opening quotation marks, or bullets and numbers, outside the box.
  case hangMarks(Bool), hangList(Bool)
  /// The number a list begins with.
  case listFrom(Int)
  /// No bullet or number any more, as far in as it was.
  case bare
  /// Cutting off with dots, and after how many lines. Zero lines is where the box ends.
  case truncate(Bool), maxLines(Int)
  case alignH(Int), alignV(Int), autoSize(Int)
  /// Another shape of letters the font has, by its tag, on or off. Leaving out the room above capitals and below the last line.
  case feature(String, Bool), trim(Bool)
  /// Room between paragraphs, before the first line of each, and between list items. One axis of a font that can be varied, by its tag.
  case paragraphGap(CGFloat), firstLine(CGFloat), listGap(CGFloat), axis(Int, CGFloat)
  /// Where lines end: 0 as usual, 1 balanced, 2 pretty. The way paragraphs run: 0 by their letters, 1 left to right, 2 right to left.
  case wrap(Int), side(Int)
  /// The line under letters: 0 solid, 1 dotted, 2 wavy. How thick and how far down, in pixels or in per cent of the font size, or nil for what the font says. Leaving gaps where letters cross it. Its color, or nil for the color of the letters.
  case lineKind(Int), lineThickness(TextStyle.Measure?), lineOffset(TextStyle.Measure?), lineSkips(Bool), lineColor([CGFloat]?)
}

private func uint(_ v: Int) -> Data { var w = Writer(); w.uint(v); return w.d }
private func int(_ v: Int) -> Data { uint(v < 0 ? ~v << 1 | 1 : v << 1) }
private func float(_ v: CGFloat) -> Data { var w = Writer(); w.float(v); return w.d }
private func floats(_ v: CGFloat...) -> Data { var w = Writer(); for x in v { w.float(x) }; return w.d }
private func many(_ v: [Data]) -> Data { var d = uint(v.count); for x in v { d.append(x) }; return d }
private func string(_ s: String) -> Data { var w = Writer(); w.string(s); return w.d }
private func measure(_ m: TextStyle.Measure) -> Data { float(m.value) + uint(m.units) }

extension Scene {
  private func has(_ type: String, _ field: String) -> Bool { (try? fieldID(type, field)) != nil }
  private func code(_ type: String, _ name: String) -> Int { doc.schema.index[type].flatMap { doc.schema.defs[$0].id(name) } ?? 0 }
  /// Writes messages of one type. Fields this file's schema does not have are left out.
  private func maker(_ type: String) -> ([(String, Data)]) -> Data {
    let def = doc.schema.index[type].map { doc.schema.defs[$0] }
    return { v in var w = Writer(); for (k, d) in v { if let i = def?.id(k) { w.uint(i); w.d.append(d) } }; w.uint(0); return w.d }
  }

  // MARK: Changing how text looks
  /// Fields to write for a change, and the style after it.
  private func written(_ c: TextChange, _ s: inout TextStyle) throws -> (fields: [String: Data?], links: Set<String>) {
    switch c {
    case .font(let family, let style):
      let now = style ?? Fonts.nearest(family, to: s.style, of: s.family) ?? s.style
      s.family = family; s.style = now; s.postscript = ""; s.variations = []
      return (["fontName": string(family) + string(now) + string(""), "fontVersion": string(""), "fontVariations": nil as Data?], ["FONT_FAMILY", "FONT_STYLE", "FONT_VARIATIONS"])
    case .emphasis(let italic, let on): guard Fonts.has(s, italic: italic) != on, let to = Fonts.toggled(s, italic: italic) else { return ([:], []) }; return try written(.font(s.family, to), &s)
    case .replaceMissing(let family): return s.missing ? try written(.font(family, nil), &s) : ([:], [])
    case .size(let v):
      s.size = v; var f: [String: Data?] = ["fontSize": float(v)]; if s.spacing.units == 1 { f["textTracking"] = float(s.spacing.value / max(v, 0.01)) }; return (f, ["FONT_SIZE"])
    case .line(let v): s.line = v; return (["lineHeight": measure(v)], ["LINE_HEIGHT"])
    case .spacing(let v): s.spacing = v; return (["letterSpacing": measure(v), "textTracking": float(v.units == 1 ? v.value / max(s.size, 0.01) : v.value / 100)], ["LETTER_SPACING"])
    case .decoration(let v): s.decoration = v; return (["textDecoration": uint(v)], [])
    case .color(let c):
      s.color = c + (c.count < 4 ? [1] : [])
      return (["fillPaints": many([try solid(c)]), "styleIdForFill": nil as Data?], [])
    case .textCase(let v): s.textCase = v; s.features["smcp"] = v == 4 || v == 5 ? 1 : nil; s.features["c2sc"] = v == 5 ? 1 : nil; return (["textCase": uint(v)], [])
    case .position(let v):
      guard has("NodeChange", "fontVariantPosition") else { throw Refusal(message: "This file is too old for superscript and subscript") }; s.position = v; var f: [String: Data?] = ["fontVariantPosition": uint(v)]
      // Older versions of this app switched the font's own glyphs on instead.
      if s.features["sups"] != nil || s.features["subs"] != nil { s.features["sups"] = nil; s.features["subs"] = nil; f["toggledOnOTFeatures"] = switched(s, 1) }
      return (f, [])
    case .feature(let tag, let on):
      let usual = Lettering(tag: tag, name: "").isUsual; s.features[tag] = on == usual ? nil : on ? 1 : 0; if on, let other = Fonts.against[tag] { s.features[other] = nil }
      var f: [String: Data?] = ["toggledOnOTFeatures": switched(s, 1), "toggledOffOTFeatures": switched(s, 0)]; if on, let k = ["liga": "fontVariantCommonLigatures", "calt": "fontVariantContextualLigatures"][tag] { f[k] = Data([1]) }
      // Kinds of figures aren't in those lists: the format has a field for each pair. And what such a field switched on has to go off there too.
      for (k, one, two) in [("fontVariantNumericSpacing", "pnum", "tnum"), ("fontVariantNumericFigure", "lnum", "onum"), ("fontVariantNumericFraction", "frac", "afrc")] where tag == one || tag == two { f[k] = uint(s.features[two] == 1 ? 2 : s.features[one] == 1 ? 1 : 0) }
      if !on, let k = ["zero": "fontVariantSlashedZero", "ordn": "fontVariantOrdinal", "dlig": "fontVariantDiscretionaryLigatures", "hlig": "fontVariantHistoricalLigatures"][tag] { f[k] = Data([0]) }
      return (f.filter { has("NodeChange", $0.key) }, [])
    case .alignH, .alignV, .autoSize, .list, .listFrom, .bare, .indent, .link, .truncate, .maxLines, .trim, .paragraphGap, .firstLine, .listGap, .hangMarks, .hangList, .wrap, .side, .lineKind, .lineThickness, .lineOffset, .lineSkips, .lineColor: return ([:], [])
    case .axis(let tag, let v): return (try turned(&s, tag, v), ["FONT_VARIATIONS"]) }
  }
  /// The font's features that are on, or off, as the format lists them.
  private func switched(_ s: TextStyle, _ v: Int) -> Data { many(s.features.filter { $0.value == v && !["smcp", "c2sc"].contains($0.key) }.keys.sorted().compactMap { let c = code("OpenTypeFeature", $0.uppercased()); return c > 0 || $0 == "pcap" ? uint(c) : nil }) }
  func lineInk(_ c: [CGFloat]) throws -> Data { try solid(c) }
  private func solid(_ c: [CGFloat]) throws -> Data { try rewrite("Paint", Data([0]), ["type": Data([0]), "color": floats(c[0], c[1], c[2], 1), "opacity": float(c.count > 3 ? c[3] : 1), "visible": Data([1]), "blendMode": Data([1])]) }
  /// Drops links to variables for fields that now have a value of their own.
  private func unlink(_ f: [String: Data], _ gone: Set<String>) throws -> [String: Data?] {
    var out: [String: Data?] = [:]; guard !gone.isEmpty else { return out }
    let ids = Set(gone.map { code("VariableField", $0) }.filter { $0 > 0 })
    for k in ["variableConsumptionMap", "parameterConsumptionMap"] { guard let v = f[k] else { continue }
      let all = try items("VariableDataMapEntry", fields("VariableDataMap", v)["entries"]), keep = try all.filter { try fields("VariableDataMapEntry", $0)["variableField"].map { !ids.contains(try read($0) { try $0.varuint() }) } ?? true }
      if keep.count != all.count { out[k] = .some(keep.isEmpty ? nil : try rewrite("VariableDataMap", v, ["entries": many(keep)])) } }
    return out
  }
  /// An override that no longer follows a shared text style: the values it had from the style become its own.
  private func detached(_ raw: Data) throws -> Data {
    let f = try fields("NodeChange", raw); guard let s = f["styleIdForText"], let g = try read(s, { try style(&$0) }), byGUID[g] != nil else { return raw }
    var ch: [String: Data?] = ["styleIdForText": nil as Data?, "isOverrideOverTextStyle": nil as Data?, "semanticWeight": nil as Data?, "semanticItalic": nil as Data?]; for (k, v) in try settled(f) { ch[k] = v }
    return try rewrite("NodeChange", raw, ch)
  }
  /// Changes the look of part of the text, or of all of it when `r` is nil.
  public func restyle(_ m: inout TextModel, _ r: Range<Int>?, _ c: TextChange) throws {
    // A caret stands for its own paragraph in lists, and for the whole text in the rest.
    let lists: Bool; switch c { case .list, .listFrom, .bare, .indent, .side: lists = true; default: lists = false }
    if try adorn(&m, r?.isEmpty == true && !lists ? nil : r, c) { return }; if try spaced(&m, c) { return }; if try underline(&m, r?.isEmpty == true ? nil : r, c) { return }
    switch c {
    case .alignH(let v): m.alignH = v; m.layer["textAlignHorizontal"] = uint(v); return
    case .alignV(let v): m.alignV = v; m.layer["textAlignVertical"] = uint(v); return
    case .autoSize(let v): m.autoSize = v; m.layer["textAutoResize"] = uint(v); return
    case .trim(let on):
      if m.sharesStyle { for (k, v) in m.shared { m.layer[k] = v }; m.layer["styleIdForText"] = .some(nil); m.sharesStyle = false }
      m.snug = on; m.layer["leadingTrim"] = uint(on ? 1 : 0); return
    default: break }
    var isColor = false; if case .color = c { isColor = true }
    if let r, !r.isEmpty, r != 0..<m.chars.count {
      for id in Set(m.ids[r]).sorted() {
        var s = m.style(id); let was = s; let (f, gone) = try written(c, &s); if f.isEmpty || s == was { continue }
        let mine = id != 0 && !m.ids.indices.contains { m.ids[$0] == id && !r.contains($0) }, to = mine ? id : (m.raw.keys.max() ?? 0) + 1
        var raw = m.raw[id] ?? maker("NodeChange")([])
        raw = isColor ? raw : try detached(raw)
        // Over a shared style, a stretch says so and spells out all of its own values.
        if !isColor, m.sharesStyle, try fields("NodeChange", raw)["styleIdForText"] == nil { var own: [String: Data?] = m.shared.mapValues { .some($0) }; for (k, v) in try fields("NodeChange", raw) where Self.textFields.contains(k) { own[k] = v }
          own["styleIdForText"] = maker("StyleId")([("guid", uint(0xffffffff) + uint(0xffffffff))]); raw = try rewrite("NodeChange", raw, own) }
        raw = try rewrite("NodeChange", raw, f.merging(try unlink(fields("NodeChange", raw), gone)) { $1 }.merging(["styleID": uint(to)]) { $1 })
        m.raw[to] = raw; m.styles[to] = s; if !mine { m.fresh.insert(to); for i in r where m.ids[i] == id { m.ids[i] = to } }
      }
      return
    }
    // The whole layer: change its own style, and the same thing in every stretch that had its own value.
    var changes = true; if case .replaceMissing = c { changes = m.base.missing }
    if !isColor, changes, m.sharesStyle { for (k, v) in m.shared { m.layer[k] = v }; m.layer["styleIdForText"] = .some(nil); m.sharesStyle = false }
    let old = m.base; let (f, gone) = try written(c, &m.base)
    if isColor { m.layer["fillPaints"] = try recolored(m.paints, m.base.color!); m.layer["styleIdForFill"] = .some(nil) } else { for (k, v) in f { m.layer[k] = v } }
    m.unlinked.formUnion(gone)
    for id in m.styles.keys {
      var s = m.styles[id]!, raw = m.raw[id]!; let own = try fields("NodeChange", raw)
      switch c {
      case .font, .replaceMissing, .emphasis:
        if own["fontName"] == nil, own["styleIdForText"] == nil { if s.fontName == old.fontName { (s.family, s.style, s.postscript, s.variations) = (m.base.family, m.base.style, m.base.postscript, m.base.variations) } }
        else { let (g, gone) = try written(c, &s); if g.isEmpty { continue }; raw = try detached(raw); raw = try rewrite("NodeChange", raw, g.merging(try unlink(fields("NodeChange", raw), gone)) { $1 }) }
      default:
        let (g, gone) = try written(c, &s); if case .color = c { s.color = nil }
        if own["styleIdForText"] != nil, !isColor { raw = try detached(raw); raw = try rewrite("NodeChange", raw, g.merging(try unlink(fields("NodeChange", raw), gone)) { $1 }) }
        else if g.keys.contains(where: { own[$0] != nil }) { raw = try rewrite("NodeChange", raw, g.mapValues { _ in nil as Data? }) } }
      m.styles[id] = s; m.raw[id] = raw
    }
  }
  /// The layer's paints with the first solid one in a new colour, or a new solid one.
  private func recolored(_ paints: Data?, _ c: [CGFloat]) throws -> Data {
    var all = try items("Paint", paints); let at = try all.firstIndex { try fields("Paint", $0)["type"].map { try read($0) { try $0.varuint() } == 0 } ?? true }
    if let at { all[at] = try rewrite("Paint", all[at], ["color": floats(c[0], c[1], c[2], 1), "opacity": float(c[3]), "colorVar": nil as Data?, "authoredColor": nil as Data?]) } else { all.append(try solid(c)) }
    return many(all)
  }

  // MARK: Writing a layer
  /// How far a layer moves when its text makes it wider: centred text grows both ways, right aligned text to the left. Not inside a frame that places its own contents.
  public func shift(_ m: TextModel, from old: CGSize, to new: CGSize, in parent: Node?) -> CGPoint {
    guard m.autoSize == 1, (parent?.p.stack ?? 0) == 0 else { return .zero }
    return CGPoint(x: (old.width - new.width) * [0, 0.5, 1, 0][min(m.alignH, 3)], y: 0)
  }
  /// Writes changed text: the characters and their styles, and everything that is worked out from them. Other fields are copied as they were.
  /// A component's text keeps its property, whose default words follow. So copies with their own words keep those.
  public func write(_ n: Node, _ m: TextModel) throws {
    try offPath(n); guard n.p.type == "TEXT" else { throw FigError.badSchema("text") }; try open(toWords: n)
    if let r = recorder { note(n, r) }
    let big = m.enlarged(by: n.grown); guard let l = laid(big) else { throw m.missingFonts.first.map { Refusal(message: "\($0) isn't on this Mac, so this text can't be changed") as Error } ?? FigError.badSchema("font") }
    let f = try worded(n); try write(n, m, f, work(m, l, f, try textModel(f), drawn: big))
    if m.maxLines > 0, !n.insideInstance, n.limits(1).most != nil { try setFlow(n, .limits(1, least: nil, most: 0)) }     // never both
  }
  /// What was changed in a text by hand: its words, and how they look.
  func said(_ m: TextModel, _ f: [String: Data], _ was: TextModel) throws -> [String: Data?] {
    let changed = was.chars != m.chars; var ch = m.layer
    if changed || was.ids != m.ids || was.raw != m.raw || was.paras != m.paras { ch["textData"] = try textData(m, f["textData"] ?? Data([0]), was) }
    for (k, v) in try unlink(f, m.unlinked) { ch[k] = v }; if changed { for (k, v) in try unworded(f, ch) { ch[k] = v } }; return ch }
  /// What a changed text comes to, without changing anything. `f` is the layer as it is. Can run on any thread while nothing changes.
  /// `drawn` is the text as large as it is drawn, which `l` was made from, where that is not `m` itself.
  func work(_ m: TextModel, _ l: TextLayout, _ f: [String: Data], _ was: TextModel, drawn: TextModel? = nil) throws -> TextWork {
    let changed = was.chars != m.chars; var ch = try said(m, f, was)
    if l.isRTL, has("NodeChange", "hasHadRTLText") { ch["hasHadRTLText"] = Data([1]) }
    if f["strokeGeometry"] != nil { ch["strokeGeometry"] = .some(nil) }; if f["fillGeometry"] != nil { ch["fillGeometry"] = .some(nil) }
    return TextWork(ch: ch, draft: try draft(drawn ?? m, l, fontFacts(drawn ?? m, f["derivedTextData"])), size: l.size, changed: changed, was: changed ? was.text : "", name: changed && (f["autoRename"].map { $0 != Data([0]) } ?? false) ? Self.name(m.text) : nil, autoSize: m.autoSize, alignH: m.alignH)
  }
  /// Everything there is to write for a layer after `work`.
  func write(_ n: Node, _ m: @autoclosure () -> TextModel, _ f: @autoclosure () throws -> [String: Data], _ w: TextWork) throws {
    if w.changed, !n.insideInstance, let d = linked(n, "TEXT_DATA"), let t = w.ch["textData"], let t { try setDefault(d, of: n.index, from: w.was, to: t) }
    let all = placed(n, w)
    if n.insideInstance { return try writeInside(n, m(), f(), all, w.changed) }
    try patch(n.index, all)
    try refresh(n)
  }
  /// The fields of a changed text, with its letters and where they put the layer.
  func placed(_ n: Node, _ w: TextWork) -> [String: Data?] {
    var ch = w.ch; ch["derivedTextData"] = finished(w.draft); if let s = w.name { ch["name"] = string(s) }
    let old = n.p.size ?? .zero, by = w.shift(from: old, in: n.parent)
    if w.size != old { ch["size"] = floats(w.size.width, w.size.height) }
    if by != .zero, var t = n.p.transform { let q = by.applying(CGAffineTransform(a: t.a, b: t.b, c: t.c, d: t.d, tx: 0, ty: 0)); t.tx += q.x; t.ty += q.y; ch["transform"] = floats(t.a, t.c, t.tx, t.b, t.d, t.ty) }
    return ch.filter { $0.value == nil || has("NodeChange", $0.key) }
  }
  /// The same for a layer in a component copy: words and styles go in the copy's changes, or in the property that decides them. What is worked out goes beside.
  private func writeInside(_ n: Node, _ m: TextModel, _ f: [String: Data], _ ch: [String: Data?], _ changed: Bool) throws {
    making?.flow?.stir(n); let s = try spot(n); var (over, drawn) = try parted(ch, f); try wordsOnly(n, over)
    if let t = ch["textData"], let t, changed, let d = linked(n, "TEXT_DATA") { try assign(s.near, d, .text(m.text), rich: t); over["textData"] = .some(nil) }
    try relist(s.host.index) { a, b in try set(&a, s.path, over); try set(&b, s.path, drawn) }
    try renew(s.host)
  }
  /// What goes in a copy's changes, and what goes beside them.
  func parted(_ ch: [String: Data?], _ f: [String: Data]) throws -> (over: [String: Data?], drawn: [String: Data?]) {
    let worked: Set<String> = ["derivedTextData", "size", "transform", "fillGeometry", "strokeGeometry"]
    var over = ch.filter { !worked.contains($0.key) && $0.key != "name" }
    if let v = over["fillPaints"], v != nil, over["styleIdForFill"] != nil { over["styleIdForFill"] = .some(f["styleIdForFill"] == nil ? nil : maker("StyleId")([("guid", encoded(guid: Self.noStyle))])) }
    // A text style on the component would win over the copy's own size and font.
    if let st = over["styleIdForText"], st == nil, f["styleIdForText"] != nil { over["styleIdForText"] = maker("StyleId")([("guid", encoded(guid: Self.noStyle))]) }
    return (over, ch.filter { worked.contains($0.key) })
  }
  /// Arranges the letters of a layer in a copy again, for the words and styles it has now. False if a font isn't there.
  /// `into` takes what would be written, so that many texts of one copy can be written together.
  @discardableResult func relay(_ n: Node, into: ((Int, [GUID], [String: Data?]) -> Void)? = nil) throws -> Bool {
    try open(toWords: n); let f = try worded(n), m = try textModel(f).enlarged(by: n.grown); guard let l = relaid(m) else { return false }
    if n.insideInstance { making?.flow?.stir(n) }; let s = try spot(n); let ch = moved(n, m.box, l.size, m, finished(try draft(m, l, fontFacts(m, f["derivedTextData"]))))
    if let into { into(s.host.index, s.path, ch); return true }
    try relist(s.host.index) { _, b in try set(&b, s.path, ch) }; return true
  }
  /// The lines of a text that is arranged again as it is, or nil if that can't be done here.
  func relaid(_ m: TextModel) -> TextLayout? { guard m.missingFonts.isEmpty, !m.hasLists, !m.trims else { return nil }; return laid(m) }
  func moved(_ n: Node, _ old: CGSize, _ new: CGSize, _ m: TextModel, _ letters: Data) -> [String: Data?] {
    var ch: [String: Data?] = ["derivedTextData": letters]; guard abs(new.width - old.width) > 1e-4 || abs(new.height - old.height) > 1e-4 else { return ch }; ch["size"] = floats(new.width, new.height)
    let by = shift(m, from: old, to: new, in: n.parent); if by != .zero, var t = n.p.transform { let q = by.applying(CGAffineTransform(a: t.a, b: t.b, c: t.c, d: t.d, tx: 0, ty: 0)); t.tx += q.x; t.ty += q.y; ch["transform"] = floats(t.a, t.c, t.tx, t.b, t.d, t.ty) }
    return ch }
  /// Text without styles, one line entry per paragraph.
  func plainWords(_ s: String) throws -> Data { var m = TextModel(); m.replace(0..<0, with: s, style: 0); return try textData(m, Data([0]), TextModel()) }
  public func textModel(_ n: Node) throws -> TextModel { try textModel(worded(n)) }
  /// A layer named after its text: one line, single spaces.
  public static func name(_ s: String) -> String { let t = s.split(whereSeparator: \.isWhitespace).joined(separator: " "); return t.isEmpty ? "Text" : t }
  func refresh(_ n: Node) throws { var p = try load(n.index); if let f = styled(p.fillStyle) { p.fills = f }; if let f = styled(p.strokeStyle) { p.strokes = f }; n.p = p; n.dirty() }
  /// Adds a text layer on top of `parent`.
  public func createText(_ m: TextModel, in parent: Node, at o: CGPoint) throws -> Node {
    guard let l = laid(m) else { throw FigError.badSchema("font") }
    let n = try create("TEXT", name: Self.name(m.text), in: parent, frame: CGRect(origin: o, size: l.size))
    do {
      let s = m.base, on = Data([1])
      let f: [String: Data?] = ["fontName": string(s.family) + string(s.style) + string(""), "fontSize": float(s.size), "lineHeight": measure(s.line), "letterSpacing": measure(s.spacing), "textTracking": float(s.spacing.units == 1 ? s.spacing.value / s.size : s.spacing.value / 100), "fontVersion": string(""),
        "textAlignHorizontal": uint(m.alignH), "textAlignVertical": uint(m.alignV), "textAutoResize": uint(m.autoSize), "autoRename": on, "fontVariantCommonLigatures": on, "fontVariantContextualLigatures": on, "fontVariations": Data([0]),
        "textUserLayoutVersion": uint(5), "textExplicitLayoutVersion": uint(1), "textBidiVersion": uint(1), "emojiImageSet": uint(code("EmojiImageSet", "APPLE")), "textDecorationSkipInk": on, "strokeAlign": uint(code("StrokeAlign", "OUTSIDE")), "fillPaints": many([try solid(s.color ?? [0.1, 0.1, 0.1, 1])])]
      try patch(n.index, f.filter { has("NodeChange", $0.key) }); try refresh(n)
      var q = m; if var t = n.p.transform { t.tx = o.x; t.ty = o.y }; q.layer = m.layer; try write(n, q); return n
    } catch { _ = try? remove(n); throw error }
  }
  /// Gives a text layer a new size. Its lines are arranged again to fit.
  public func resizeText(_ n: Node, _ s: CGSize) throws {
    var m = try textModel(n); let old = n.p.size ?? .zero, tall = abs(s.height - old.height) > 0.005
    m.box = CGSize(width: max(s.width, 1), height: max(s.height, 1))
    if tall { try restyle(&m, nil, .autoSize(0)) } else if m.autoSize == 1 { try restyle(&m, nil, .autoSize(2)) }
    // "If this node is a text node with a missing font, the text node will be resized but the text will not re-layout": https://developers.figma.com/docs/plugins/api/properties/nodes-resize/
    if !n.insideInstance, !m.missingFonts.isEmpty { try offPath(n); var ch: [String: Data?] = ["size": encoded(m.box.width, m.box.height)]; if let v = m.layer["textAutoResize"] { ch["textAutoResize"] = v }; try patch(n.index, ch); try refresh(n); return }
    try write(n, m)
  }

  func textData(_ m: TextModel, _ old: Data, _ was: TextModel) throws -> Data {
    let table = m.raw.keys.sorted().filter { !m.fresh.contains($0) || m.ids.contains($0) }.map { m.raw[$0]! }
    // One entry per paragraph. The ones that say the same as before stay as they are.
    let lines = try m.paras.map(line)
    var ch: [String: Data?] = ["characters": string(m.text), "characterStyleIDs": m.ids.contains { $0 != 0 } ? many(m.ids.map(uint)) : nil, "styleOverrideTable": table.isEmpty ? nil : many(table), "lines": many(lines)]
    // Older files keep a copy of the layout here, which would now be wrong.
    for k in ["layoutSize", "baselines", "glyphs", "decorations", "blockquotes", "fontMetaData", "hyperlinkBoxes", "truncationStartIndex", "truncatedHeight", "logicalIndexToCharacterOffsetMap", "mentionBoxes", "derivedLines", "minContentHeight", "fallbackFonts"] { ch[k] = .some(nil) }
    return try rewrite("TextData", old, ch)
  }
  /// Everything worked out from a text, with the outlines of new letters added to the file.
  func derived(_ m: TextModel, _ l: TextLayout, _ old: Data?) throws -> Data { finished(try draft(m, l, fontFacts(m, old))) }
  func linkBoxes(_ l: TextLayout) throws -> Data {
    let box = maker("HyperlinkBox"); var seen: [Data] = []
    return many(try l.links.map { k in
      let id = seen.firstIndex(of: k.link) ?? seen.count; if id == seen.count { seen.append(k.link) }
      let h = try fields("Hyperlink", k.link); return box([("bounds", floats(k.rect.minX, k.rect.minY, k.rect.width, k.rect.height))] + ["url", "guid", "cmsTarget", "openInNewTab"].compactMap { f in h[f].map { (f, $0) } } + [("hyperlinkID", int(id + 1))]) })
  }
  /// Facts about each font of a text. Ones already in the file are kept.
  func fontFacts(_ m: TextModel, _ old: Data?) throws -> Data {
    let had = try old.flatMap { try fields("DerivedTextData", $0)["fontMetaData"] }, used = m.used
    return try shelf?.facts(had, used) { try fontFacts(used, had) } ?? fontFacts(used, had) }
  private func fontFacts(_ used: [TextStyle], _ old: Data?) throws -> Data {
    var known: [String: Data] = [:]
    for d in try items("FontMetaData", old) { if let k = try fields("FontMetaData", d)["key"] { known[try read(k) { try $0.string() + "\n" + $0.string() }] = d } }
    let meta = maker("FontMetaData"); var done = Set<String>(), all: [Data] = []
    for s in used { let k = s.family + "\n" + s.style; guard done.insert(k).inserted, let f = Fonts.font(s) else { continue }
      let same = try known[k].flatMap { d in try fields("FontMetaData", d)["fontDigest"].map { $0.dropFirst() } }.map { $0 == Fonts.digest(f) } ?? false
      if same, let d = known[k] { all.append(d); continue }
      all.append(meta([("key", string(s.family) + string(s.style) + string("")), ("fontLineHeight", float((CTFontGetAscent(f) + CTFontGetDescent(f) + CTFontGetLeading(f)) / max(s.size, 0.01)))] + (Fonts.digest(f).map { [("fontDigest", uint($0.count) + $0)] } ?? [])
        + [("fontStyle", uint(CTFontGetSymbolicTraits(f).contains(.traitItalic) ? code("FontStyle", "ITALIC") : 0)), ("fontWeight", int(Fonts.weight(f)))])) }
    return many(all)
  }
  /// An outline as the format stores it: one em high, y up.
  static func record(_ p: CGPath?, _ unit: CGFloat) -> Data {
    var d = Data()
    func put(_ q: CGPoint) { for v in [q.x, q.y] { withUnsafeBytes(of: Float(v / unit).bitPattern.littleEndian) { d.append(contentsOf: $0) } } }
    p?.applyWithBlock { e in let q = e.pointee.points
      switch e.pointee.type {
      case .moveToPoint: d.append(1); put(q[0])
      case .addLineToPoint: d.append(2); put(q[0])
      case .addQuadCurveToPoint: d.append(3); put(q[0]); put(q[1])
      case .addCurveToPoint: d.append(4); put(q[0]); put(q[1]); put(q[2])
      case .closeSubpath: d.append(0)
      @unknown default: break } }
    if d.isEmpty { d.append(0) }
    return uint(d.count) + d
  }
}

extension Fonts {
  private static let guardDigests = NSLock()
  nonisolated(unsafe) private static var seen: [URL: Data] = [:]
  /// Identifies the font file, the way the format does: its SHA-1.
  static func digest(_ f: CTFont) -> Data? {
    guard let u = url(f) else { return nil }
    guardDigests.lock(); defer { guardDigests.unlock() }
    if let d = seen[u] { return d }
    // Collections of system fonts can be very large, and no other computer looks them up by this number.
    guard let n = try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize, n < 12 << 20, let data = try? Data(contentsOf: u, options: .mappedIfSafe) else { return nil }
    let d = Data(Insecure.SHA1.hash(data: data)); seen[u] = d; return d
  }
  /// Reads the files of these fonts in the background, so that writing the text doesn't wait for it.
  public static func prepare(_ s: [TextStyle]) { let f = s.compactMap { font($0) }; DispatchQueue.global(qos: .userInitiated).async { for x in f { _ = digest(x) } } }
  static func weight(_ f: CTFont) -> Int {
    if let v = CTFontCopyVariation(f) as? [Int: CGFloat], let w = v[0x77676874] { return Int(w.rounded()) }
    guard let t = CTFontCopyTable(f, CTFontTableTag(kCTFontTableOS2), []) as Data?, t.count > 5 else { return 400 }
    return Int(t[t.startIndex + 4]) << 8 | Int(t[t.startIndex + 5])
  }
}

extension TextModel {
  /// True when nothing would be written.
  public func same(as o: TextModel) -> Bool { chars == o.chars && ids == o.ids && base == o.base && styles == o.styles && raw == o.raw && layer == o.layer && alignH == o.alignH && alignV == o.alignV && autoSize == o.autoSize && box == o.box && paras == o.paras }
  /// The first look that a stretch of text has, and what differs within it. nil means the whole text.
  public func looks(_ r: Range<Int>?) -> [TextStyle] {
    guard let r, !r.isEmpty else { return used }
    var out: [TextStyle] = []; for id in Set(ids[r]).sorted() { let s = style(id); if !out.contains(s) { out.append(s) } }; return out
  }
  public func color(_ s: TextStyle) -> [CGFloat] { s.color ?? base.color ?? [0, 0, 0, 1] }
}
extension TextLayout {
  /// Draws the letters that show, in the layer's own coordinates with y down.
  public func draw(_ c: CGContext, _ m: TextModel, _ profile: ColorProfile = .srgb) {
    func tint(_ q: [CGFloat]) -> CGColor { CGColor(colorSpace: profile.space, components: [q[0], q[1], q[2], q[3]])! }
    c.saveGState(); defer { c.restoreGState() }
    c.setShouldSmoothFonts(false); c.setShouldSubpixelPositionFonts(true); c.setShouldSubpixelQuantizeFonts(false); c.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
    var k = 0; let all = shown >= 0 ? marks.prefix(shown) : marks[...]
    while k < all.count {
      // Neighbours in the same font and style go in one call.
      let g = all[k]; var e = k, gs: [CGGlyph] = [], ps: [CGPoint] = []
      while e < all.count, all[e].style == g.style, all[e].shape?.font === g.shape?.font { if let s = all[e].shape { gs.append(s.glyph); ps.append(CGPoint(x: all[e].at.x, y: -all[e].at.y)) }; e += 1 }
      let q = m.color(m.style(g.style)); c.setFillColor(tint(q))
      if let f = g.shape?.font { CTFontDrawGlyphs(f, gs, ps, gs.count, c) }
      k = e
    }
    for d in decorations { let s = m.style(d.style), q = s.decoration == 1 ? s.under.color ?? m.color(s) : m.color(s); c.setFillColor(tint(q)); if s.decoration == 1, s.under.kind > 0 { c.addPath(Underline.path(d.rects, s.under.kind)); c.fillPath() } else { c.fill(d.rects) } }
  }
}
