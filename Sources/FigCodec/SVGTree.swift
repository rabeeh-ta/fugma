import CoreGraphics
import Foundation

/// One element of an SVG with what it holds. Words between elements are elements of their own, named "#text".
final class SVGElement {
  let tag: String; var a: [String: String], kids: [SVGElement] = [], text = ""
  /// The attributes with what the style rules and the style attribute say, worked out once.
  var look: [String: String]?
  weak var up: SVGElement?
  init(_ t: String, _ a: [String: String] = [:]) { tag = t; self.a = a }
  subscript(_ k: String) -> String? { look?[k] ?? a[k] }
  var link: String? { a["href"] ?? a["xlink:href"] }
  /// How much there is to read in it.
  lazy var long: Int = a.reduce(16) { $0 + (tag == "image" && $1.key.hasSuffix("href") ? 0 : $1.value.utf8.count) }
}

/// What an SVG says, read once and kept as a tree: things may be used before they are described.
/// It comes from outside, so everything has a limit, and nothing is ever fetched.
final class SVGTree: NSObject, XMLParserDelegate {
  static let largest = 8_000_000, deepest = 200, most = 60_000
  static let tooLarge = Refusal(message: "This SVG is too large. Import it in smaller parts"), tooDeep = Refusal(message: "This SVG has too many layers inside each other")
  static let foreign = Refusal(message: "This is not an SVG drawing"), broken = Refusal(message: "This SVG can't be read")
  private(set) var root: SVGElement!, named: [String: SVGElement] = [:]
  private var open: [SVGElement] = [], css = "", count = 0, off = 0, why: Refusal?, prefix = "", styles = SVGStyles("")

  init(_ s: String) throws {
    super.init(); guard s.utf8.count < Self.largest else { throw Self.tooLarge }
    guard let from = s.range(of: "<svg", options: .caseInsensitive) ?? s.range(of: "<[A-Za-z]+:svg[\\s>]", options: .regularExpression), let to = s.range(of: "</([A-Za-z]+:)?svg\\s*>", options: [.regularExpression, .caseInsensitive, .backwards]) ?? s.range(of: "/>", options: .backwards), from.lowerBound < to.lowerBound else { throw Self.foreign }
    // What stands in front goes, and with it every way to have more read than there is. Short words declared there are put in by hand.
    let body = Self.filled(String(s[from.lowerBound..<to.upperBound]), Self.words(in: String(s[..<from.lowerBound].suffix(100_000)))); guard body.utf8.count < Self.largest else { throw Self.tooLarge }
    let p = XMLParser(data: Data(body.utf8)); p.shouldResolveExternalEntities = false; p.delegate = self; let done = p.parse(); if let why { throw why }
    guard root != nil, root.tag == "svg", done || !root.kids.isEmpty else { throw Self.broken }
    if !css.isEmpty { styles = SVGStyles(css) }
  }
  /// What an element looks like: its attributes, over them the rules for it, and over those its own style.
  func look(_ e: SVGElement) -> SVGElement { if e.look == nil, !styles.isEmpty || e.a["style"] != nil { e.look = styles.look(e) }; return e }
  func find(_ link: String?) -> SVGElement? { guard let l = link?.trimmingCharacters(in: .whitespacesAndNewlines), l.hasPrefix("#") else { return nil }; return named[String(l.dropFirst())].map(look) }

  func parser(_ p: XMLParser, didStartElement tag: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
    func stop(_ r: Refusal) { why = r; p.abortParsing() }
    let part = tag.split(separator: ":", maxSplits: 1).map(String.init); if root == nil { prefix = part.count == 2 ? part[0] : "" }
    // Notes other programs keep for themselves are not part of the drawing.
    if off > 0 || part.count == 2 && part[0] != prefix && part[0] != "svg" { off += 1; if off > 2000 { stop(Self.tooDeep) }; return }
    count += 1; guard count <= Self.most else { return stop(Self.tooLarge) }; guard open.count < Self.deepest else { return stop(Self.tooDeep) }
    let e = SVGElement(part.last ?? tag, a); e.up = open.last; if let q = open.last { q.kids.append(e) } else if root == nil { root = e } else { return }
    open.append(e); if let id = a["id"], !id.isEmpty, named[id] == nil { named[id] = e } }
  func parser(_ p: XMLParser, didEndElement tag: String, namespaceURI: String?, qualifiedName: String?) { if off > 0 { off -= 1 } else if !open.isEmpty { open.removeLast() } }
  func parser(_ p: XMLParser, foundCharacters s: String) {
    guard off == 0, let e = open.last else { return }; if e.tag == "style" { if e.a["type"].map({ $0.contains("css") }) ?? true { css += s }; return }
    guard e.tag == "text" || open.contains(where: { $0.tag == "text" }) else { return }
    if let l = e.kids.last, l.tag == "#text" { l.text += s } else { let t = SVGElement("#text"); t.text = s; e.kids.append(t) } }
  func parser(_ p: XMLParser, foundCDATA d: Data) { parser(p, foundCharacters: String(decoding: d, as: UTF8.self)) }

  /// Short words a file declares at its start, as some programs do for the addresses they use. Words made of other words are not taken.
  private static func words(in s: String) -> [String: String] {
    guard s.contains("<!ENTITY"), let r = try? NSRegularExpression(pattern: "<!ENTITY\\s+([A-Za-z_][\\w.-]*)\\s+(?:\"([^\"&%<]{0,1000})\"|'([^'&%<]{0,1000})')\\s*>") else { return [:] }; var out: [String: String] = [:]; let t = s as NSString
    for m in r.matches(in: s, range: NSRange(location: 0, length: t.length)).prefix(200) { let v = m.range(at: 2).location == NSNotFound ? m.range(at: 3) : m.range(at: 2); if v.location != NSNotFound { out[t.substring(with: m.range(at: 1))] = t.substring(with: v) } }
    return out }
  /// Puts those words in, once. Any other word nobody declared would end the reading, so it goes.
  private static func filled(_ s: String, _ words: [String: String]) -> String {
    guard s.utf8.contains(38) else { return s }; let b = Array(s.utf8), plain: Set<String> = ["amp", "lt", "gt", "quot", "apos"], more = ["nbsp": " ", "copy": "©", "reg": "®", "mdash": "—", "ndash": "–", "hellip": "…"]
    var out: [UInt8] = [], i = 0; out.reserveCapacity(b.count)
    while i < b.count { guard b[i] == 38 else { out.append(b[i]); i += 1; continue }
      var j = i + 1; while j < b.count, j - i < 64, b[j] != 59, b[j] > 32, b[j] != 38, b[j] != 60 { j += 1 }
      let name = String(decoding: b[(i + 1)..<j], as: UTF8.self); guard j < b.count, b[j] == 59, !name.isEmpty else { out.append(contentsOf: Array("&amp;".utf8)); i += 1; continue }
      if plain.contains(name) || name.hasPrefix("#") { out.append(contentsOf: b[i...j]) } else { out.append(contentsOf: Array((words[name] ?? more[name] ?? "").utf8)); if out.count > largest { break } }
      i = j + 1 }
    return String(decoding: out, as: UTF8.self) }
}

/// The rules of a drawing's `<style>`: names of elements, classes and ids, alone, together ("path.a") or in lists. Other kinds of rules are passed over.
final class SVGStyles {
  private struct Rule { var tag: String?, id: String?, classes: [String], weight: Int, order: Int, say: [Said] }
  struct Said { let k: String, v: String, strong: Bool }
  private var ids: [String: [Rule]] = [:], classes: [String: [Rule]] = [:], tags: [String: [Rule]] = [:], count = 0
  /// Many elements have the same name and classes, so what the rules say about those is put together once.
  private var work = 0, ready: [String: (weak: [String: String], strong: [String: String])] = [:]
  /// What a style may say. Everything else has no meaning for a drawing that stands still.
  private static let known = Set("background background-image backdrop-filter -webkit-backdrop-filter fill fill-opacity fill-rule stroke stroke-width stroke-opacity stroke-linecap stroke-linejoin stroke-miterlimit stroke-dasharray opacity color display visibility font-family font-size font-weight font-style text-anchor letter-spacing transform transform-origin clip-path clip-rule mask mask-type filter mix-blend-mode stop-color stop-opacity flood-color flood-opacity color-interpolation-filters overflow marker marker-start marker-mid marker-end vector-effect x y width height cx cy r rx ry".split(separator: " ").map(String.init))
  var isEmpty: Bool { count == 0 }

  init(_ css: String) {
    guard !css.isEmpty else { return }; let b = Array(Self.bare(css).utf8); var i = 0
    func text(_ r: Range<Int>) -> String { String(decoding: b[r], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) }
    while i < b.count, count < 3000 {
      let from = i; while i < b.count, b[i] != 123, b[i] != 59 { i += 1 }; guard i < b.count else { break }; let head = text(from..<i); if b[i] == 59 { i += 1; continue }     // "@import …;"
      i += 1; let start = i; var deep = 1; while i < b.count, deep > 0 { if b[i] == 123 { deep += 1 } else if b[i] == 125 { deep -= 1 }; i += 1 }
      if head.hasPrefix("@") || deep > 0 { continue }; let say = Self.said(text(start..<max(i - 1, start))); guard !say.isEmpty else { continue }
      for part in head.split(separator: ",").prefix(500) { guard var r = Self.rule(part.trimmingCharacters(in: .whitespacesAndNewlines)) else { continue }; count += 1; r.order = count; r.say = say
        if let k = r.id { ids[k, default: []].append(r) } else if let k = r.classes.first { classes[k, default: []].append(r) } else { tags[r.tag ?? "*", default: []].append(r) } } } }
  /// Without remarks.
  private static func bare(_ s: String) -> String { let b = Array(s.utf8); var out: [UInt8] = [], i = 0; out.reserveCapacity(b.count)
    while i < b.count { if b[i] == 47, i + 1 < b.count, b[i + 1] == 42 { i += 2; while i + 1 < b.count, !(b[i] == 42 && b[i + 1] == 47) { i += 1 }; i += 2; out.append(32) } else { out.append(b[i]); i += 1 } }
    return String(decoding: out, as: UTF8.self).replacingOccurrences(of: "<!--", with: " ").replacingOccurrences(of: "-->", with: " ") }
  private static func rule(_ s: String) -> Rule? {
    guard !s.isEmpty, !s.contains(where: { " >+~[:\n\t".contains($0) }) else { return nil }; var r = Rule(tag: nil, id: nil, classes: [], weight: 0, order: 0, say: []), kind: Character = " ", word = ""
    func take() -> Bool { if word.isEmpty { return kind == " " }; switch kind { case "#": r.id = word; r.weight += 10000; case ".": r.classes.append(word); r.weight += 100; default: if word != "*" { r.tag = word; r.weight += 1 } }; word = ""; return true }
    for c in s { if c == "." || c == "#" { guard take() else { return nil }; kind = c } else { word.append(c) } }; return take() ? r : nil }
  /// "fill: red; stroke: none" in parts.
  static func said(_ s: String) -> [Said] {
    var out: [Said] = [], from = s.startIndex, deep = 0, quote: Character?
    func add(_ p: Substring) { guard let c = p.firstIndex(of: ":") else { return }; let k = p[..<c].trimmingCharacters(in: .whitespacesAndNewlines).lowercased(); var v = p[p.index(after: c)...].trimmingCharacters(in: .whitespacesAndNewlines), strong = false; guard known.contains(k) else { return }
      if let i = v.range(of: "!important", options: [.caseInsensitive, .backwards]) { v = v[..<i.lowerBound].trimmingCharacters(in: .whitespaces); strong = true }; if !v.isEmpty { out.append(Said(k: k, v: v, strong: strong)) } }
    // An address in brackets or quotes may hold a semicolon.
    for i in s.indices { let c = s[i]; if let q = quote { if c == q { quote = nil } } else if c == "\"" || c == "'" { quote = c } else if c == "(" { deep += 1 } else if c == ")" { deep = max(deep - 1, 0) } else if c == ";", deep == 0 { add(s[from..<i]); from = s.index(after: i) } }
    add(s[from...]); return out }
  private func sum(_ l: [Rule]) -> (weak: [String: String], strong: [String: String]) { var w: [String: String] = [:], s = w; for r in l.sorted(by: { ($0.weight, $0.order) < ($1.weight, $1.order) }) { for q in r.say { if q.strong { s[q.k] = q.v } else { w[q.k] = q.v } } }; return (w, s) }
  /// The attributes, over them the rules, the more exact ones last, and over those the element's own style. What is marked important wins.
  func look(_ e: SVGElement) -> [String: String] {
    var v = e.a; let own = e.a["style"].map(Self.said) ?? []; var strong: [String: String] = [:]
    if count > 0 { let mine = (e.a["class"] ?? "").split(whereSeparator: \.isWhitespace).prefix(50).map(String.init), named = e.a["id"].flatMap { ids[$0] }
      func fits(_ r: Rule) -> Bool { (r.tag == nil || r.tag == e.tag) && r.classes.allSatisfy(mine.contains) }
      let key = e.tag + "|" + mine.joined(separator: " ")
      func l() -> [Rule] { var o: [Rule] = tags["*"] ?? []; o += tags[e.tag] ?? []; for c in mine { o += (classes[c] ?? []).filter(fits) }; return o }
      work += 1; if ready.count > 5000, ready[key] == nil { let any: Int = tags["*"]?.count ?? 0, own: Int = tags[e.tag]?.count ?? 0; work += any + own; for c in mine { work += classes[c]?.count ?? 0 }; if work > 5_000_000 { return v } }       // nobody writes that by hand
      let q: (weak: [String: String], strong: [String: String]); if let named { q = sum(l() + named.filter(fits)) } else if let r = ready[key] { q = r } else { q = sum(l()); ready[key] = q }
      v.merge(q.weak) { $1 }; strong = q.strong }
    for s in own where !s.strong { v[s.k] = s.v }; v.merge(strong) { $1 }; for s in own where s.strong { v[s.k] = s.v }; return v }
}
