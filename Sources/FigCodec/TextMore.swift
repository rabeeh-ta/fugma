import Foundation
import CoreText

/// One direction in which a font can be varied: its weight, width, slant and so on.
public struct FontAxis: Equatable { public let tag: Int, name: String, low, high, usual, now: CGFloat }

extension Fonts {
  /// What can be varied in the font of a style, and where it stands. Axes the font itself hides are left out.
  public static func axes(_ s: TextStyle) -> [FontAxis] {
    guard let f = font(s) else { return [] }; let set = CTFontCopyVariation(f) as? [Int: CGFloat] ?? [:]
    return (CTFontCopyVariationAxes(f) as? [[CFString: Any]] ?? []).compactMap { a in
      guard let t = a[kCTFontVariationAxisIdentifierKey] as? Int, let lo = a[kCTFontVariationAxisMinimumValueKey] as? CGFloat, let hi = a[kCTFontVariationAxisMaximumValueKey] as? CGFloat, hi > lo, a[kCTFontVariationAxisHiddenKey] as? Bool != true else { return nil }
      let usual = a[kCTFontVariationAxisDefaultValueKey] as? CGFloat ?? lo
      return FontAxis(tag: t, name: a[kCTFontVariationAxisNameKey] as? String ?? "", low: lo, high: hi, usual: usual, now: s.variations.first { $0.tag == t }?.value ?? set[t] ?? usual) } }
}

extension Scene {
  /// Sets one axis. Every axis is written out, so the text looks the same wherever it is opened.
  func turned(_ s: inout TextStyle, _ tag: Int, _ v: CGFloat) throws -> [String: Data?] {
    let all = Fonts.axes(s); guard let a = all.first(where: { $0.tag == tag }) else { return [:] }
    s.variations = all.map { TextStyle.Axis(tag: $0.tag, value: $0.tag == tag ? min(max(v, a.low), a.high) : $0.now) }
    let names = Dictionary(all.map { ($0.tag, $0.name) }) { a, _ in a }
    return ["fontVariations": encoded(list: try s.variations.map { x in try rewrite("FontVariation", Data([0]), ["axisTag": encoded(x.tag), "axisName": encoded(text: names[x.tag] ?? ""), "value": encoded(x.value)]) })]
  }
  /// Changes that belong to the whole layer, never to some of its letters.
  func spaced(_ m: inout TextModel, _ c: TextChange) throws -> Bool {
    let field: String, value: CGFloat, variable: String?; var bytes: Data?
    switch c {
    case .hangMarks(let on): m.hangsMarks = on; value = 0; bytes = Data([on ? 1 : 0]); field = "hangingPunctuation"; variable = nil
    case .wrap(let v):
      guard (try? fieldID("NodeChange", "textWrapStyle")) != nil else { throw Refusal(message: "This file is too old for a wrap style") }
      m.base.wrap = v; value = 0; bytes = encoded(v); field = "textWrapStyle"; variable = nil
      for (k, d) in m.raw { m.styles[k]?.wrap = v; if try fields("NodeChange", d)[field] != nil { m.raw[k] = try rewrite("NodeChange", d, [field: nil as Data?]) } }
    case .hangList(let on): m.hangsList = on; value = 0; bytes = Data([on ? 1 : 0]); field = "hangingList"; variable = nil
    case .paragraphGap(let v): value = max(v, 0); m.paragraphGap = value; field = "paragraphSpacing"; variable = "PARAGRAPH_SPACING"
    case .firstLine(let v): value = max(v, 0); m.indent = value; field = "paragraphIndent"; variable = "PARAGRAPH_INDENT"
    case .listGap(let v): value = max(v, 0); m.listGap = value; field = "listSpacing"; variable = nil
    default: return false }
    if m.sharesStyle { for (k, v) in m.shared { m.layer[k] = v }; m.layer["styleIdForText"] = .some(nil); m.sharesStyle = false }
    m.layer[field] = .some(bytes ?? encoded(value)); if let variable { m.unlinked.insert(variable) }; return true
  }
}

extension TextModel {
  /// Room between list items. Without a value of its own it is the room between paragraphs.
  public var listRoom: CGFloat { listGap ?? paragraphGap }
  public var hasList: Bool { paras.contains { $0.kind != 0 } }
}

extension Fonts {
  /// The next heavier or lighter style of a family, upright or slanted as it is now.
  public static func heavier(_ s: TextStyle, _ d: Int) -> String? {
    let all = styles(s.family); guard let now = all.first(where: { $0.name.filter { $0 != " " }.lowercased() == s.style.filter { $0 != " " }.lowercased() }) else { return nil }
    let l = all.filter { $0.italic == now.italic && (d > 0 ? $0.weight > now.weight : $0.weight < now.weight) }; return (d > 0 ? l.min { $0.weight < $1.weight } : l.max { $0.weight < $1.weight })?.name }
  /// How tall a line is when the font decides.
  public static func lineHeight(_ s: TextStyle) -> CGFloat { font(s).map { CTFontGetAscent($0) + CTFontGetDescent($0) + CTFontGetLeading($0) } ?? s.size * 1.2 }
}
extension Scene {
  /// A change that depends on how each stretch looks now. Where all of them come to the same, it is one change.
  public func nudge(_ m: inout TextModel, _ r: Range<Int>?, _ f: (TextStyle) -> TextChange?) throws {
    let all = r.map { $0.isEmpty ? 0..<m.chars.count : $0 } ?? 0..<m.chars.count
    guard !all.isEmpty, Set(m.ids[all].map { m.style($0).look }).count > 1 else { if let c = f(m.looks(r)[0]) { try restyle(&m, r, c) }; return }
    if case .alignH? = f(m.looks(r)[0]) { try restyle(&m, r, f(m.looks(r)[0])!); return }
    var runs: [(Range<Int>, TextStyle)] = [], at = all.lowerBound
    while at < all.upperBound { let id = m.ids[at]; var end = at; while end < all.upperBound, m.ids[end] == id { end += 1 }; runs.append((at..<end, m.style(id))); at = end }
    for (q, s) in runs { if let c = f(s) { try restyle(&m, q, c) } } }
  public func nudge(_ l: [Node], _ f: (TextStyle) -> TextChange?) throws -> Step {
    var seen = Set<ObjectIdentifier>(); let up = l.compactMap(\.parent).filter { seen.insert(ObjectIdentifier($0)).inserted }
    return try step { s in watch(up, s); for n in l { var m = try textModel(n); let k = n.grown; note(n, s); try nudge(&m, nil) { f($0.enlarged(by: k))?.written(at: k) }; try write(n, m) }; try refit(up, s) } }
}
private extension TextStyle { var look: String { "\(family)|\(style)|\(size)|\(line)|\(spacing)" } }
