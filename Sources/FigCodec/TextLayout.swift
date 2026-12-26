import Foundation
import CoreText

/// Text arranged into lines, in the layer's own coordinates with y down. Positions in the text count Unicode scalars.
public struct TextLayout {
  struct Shape { let font: CTFont, glyph: CGGlyph }
  struct Mark { var shape: Shape?, at: CGPoint, size: CGFloat, char: Int?, advance: CGFloat, style: Int, emoji: [Int] = [], lead = false }     // `lead`: a bullet or number, which stands before `char`
  public struct Line {
    /// Characters on this line. `next` is where the following line starts, after a line break.
    public var range: Range<Int>, next: Int, x: CGFloat, baseline: CGFloat, width: CGFloat, top: CGFloat, height: CGFloat, tall: CGFloat, ascent: CGFloat, rtl = false
    /// The left edge and width of each character, from the start of the line.
    public var spots: [(x: CGFloat, width: CGFloat)] = []
  }
  var marks: [Mark] = [], decorations: [(rects: [CGRect], style: Int)] = [], links: [(rect: CGRect, link: Data)] = []
  public private(set) var lines: [Line] = []
  /// Size of the laid out text, and the size the layer should have.
  public private(set) var content = CGSize.zero, size = CGSize.zero
  /// How many of `marks` show when the text is cut short, and the height that shows.
  private(set) var shown = -1, shownHeight: CGFloat = -1
  private(set) var paragraphs: [Bool] = []
  var isRTL: Bool { paragraphs.contains(true) }
  /// An empty last line has a height but is not listed.
  var listed: ArraySlice<Line> { lines.last?.range.isEmpty == true ? lines.dropLast() : lines[...] }

  /// `script`: letters made smaller and moved, for superscript and subscript the font has no glyphs for.
  fileprivate struct Face { var font: CTFont; let up: CGFloat, down: CGFloat, line: CGFloat, spacing: CGFloat, natural: CGFloat, ascent: CGFloat; var script: TextScript? }
  private static func face(_ s: TextStyle) -> Face? {
    guard let f = Fonts.font(s) else { return nil }
    let a = CTFontGetAscent(f), d = CTFontGetDescent(f), g = CTFontGetLeading(f), natural = a + d + g
    let line = s.line.units == 0 ? (s.line.value * s.size).rounded() : s.line.units == 1 ? s.line.value : (s.line.value / 100 * natural).rounded()
    // Extra line height goes half above and half below the letters.
    let up = (line - natural) / 2 + a + g / 2
    return Face(font: f, up: up, down: line - up, line: line, spacing: s.spacing.units == 1 ? s.spacing.value : s.spacing.value / 100 * s.size, natural: natural, ascent: a)
  }
  /// The letters of a text and how wide they are, which doesn't depend on where its lines end. While a layer is dragged wider or narrower only the lines are cut anew.
  /// Core Text lets only one thread at a time use what is in here, so whoever does holds `busy`.
  final class Shaped { let busy = NSLock(); fileprivate var faces: [Int: Face] = [:], paragraphs: [Paragraph] = [] }
  /// nil when a font it needs is not on this Mac.
  public init?(_ m: TextModel) { self.init(m, known: nil) }
  /// `known`: from the same text in another box. `keep` gets what can serve again.
  init?(_ m: TextModel, known: Shaped?, keep: (Shaped) -> Void = { _ in }) {
    var faces: [Int: Face] = known?.faces ?? [:]; let made = Shaped()
    if known == nil { for id in Set(m.ids).union([0]) { if let f = Self.face(m.style(id)) { faces[id] = f } else if id != 0 || m.ids.isEmpty || m.ids.contains(0) { return nil } }
      for (id, k) in TextScript.needed(m) { if let f = k.font(m.style(id)) { faces[id]?.script = k; faces[id]?.font = f } } }
    guard let any = faces[0] ?? faces.values.first else { return nil }
    func face(_ i: Int) -> Face { m.ids.indices.contains(i) ? faces[m.ids[i]] ?? any : m.ids.last.flatMap { faces[$0] } ?? any }
    let wrap = m.autoSize == 1 ? CGFloat.infinity : m.box.width
    var y: CGFloat = 0, start = 0, wide: CGFloat = 0
    var at = 0; let signs = m.paras.contains { $0.kind != 0 } ? m.markers() : []
    while start <= m.chars.count, !m.chars.isEmpty {
      let end = m.chars[start...].firstIndex(of: "\n") ?? m.chars.count
      let p = known.flatMap { $0.paragraphs.indices.contains(at) ? $0.paragraphs[at] : nil } ?? Self.shape(m, start..<end, faces, any, side: m.para(at).side); if known == nil { made.paragraphs.append(p) }; let para: TextParagraph = m.para(at), listed: Bool = para.kind != 0 && at > 0 && m.para(at - 1).kind != 0
      let top = m.ids.indices.contains(start) ? m.ids[start] : m.ids.last ?? 0, out = Self.out(m, para, m.style(top).size), inset = Self.inset(para, m.style(top).size) - (p.rtl ? 0 : out)
      // Marks that hang start as far before the edge as they are wide.
      let marks0 = p.rtl ? 0 : Self.hanging(m, start..<end, para), indent = (para.kind == 0 && m.alignH == 0 ? m.indent : 0) - (marks0 > 0 ? p.line(start..<(start + marks0 + 1)).spots[marks0].x : 0)
      let gap: CGFloat = listed ? (m.listGap ?? m.paragraphGap) : m.paragraphGap, sign: String = signs.indices.contains(at) ? signs[at] : ""; at += 1
      paragraphs.append(p.rtl)
      // The line that ends in an ellipsis fills up letter by letter, not word by word.
      let tall = any.line, room = !m.truncates ? 0 : m.autoSize == 0 ? max(1, Int((m.box.height - (lines.last.map { $0.top + $0.height } ?? 0)) / max(tall, 1) + 0.5)) : m.maxLines > 0 ? m.maxLines - lines.count : 0
      for (k, r) in p.breaks(max(wrap - inset, 1), indent, tight: room > 0 ? room - 1 : nil, style: m.style(top).wrap).enumerated() {
        let laid = p.line(r)
        // The first line sits by its own height; each later one is its line height below the one before. An empty line takes the style of its line break.
        var cap: CGFloat = 0, up = -CGFloat.infinity, step: CGFloat = 0, tall: CGFloat = 0, rise: CGFloat = 0
        for i in r.isEmpty ? r.lowerBound..<(r.lowerBound + 1) : r { let f = face(i); up = max(up, f.up); cap = max(cap, CTFontGetCapHeight(f.font)); step = max(step, f.line); tall = max(tall, f.natural, f.line); rise = max(rise, f.ascent) }
        y = lines.isEmpty ? (m.snug ? cap : up) : y + step + (k == 0 ? gap : 0)
        var l = Line(range: r, next: r.upperBound, x: inset + (k == 0 ? indent : 0), baseline: y, width: laid.width, top: y - up, height: step, tall: tall, ascent: rise.rounded(.down), rtl: p.rtl)
        l.spots = laid.spots
        if k == 0, !sign.isEmpty {
          let f: Face = faces[top] ?? any, front: [Mark] = Self.marker(sign, para.kind, inset: inset + (p.rtl ? 0 : out), font: f.font, size: m.style(top).size, char: r.lowerBound, style: top)
          marks += Self.placed(front, l, inset, p.rtl, out: p.rtl ? 0 : out)
          if p.rtl { l.x = 0 } }
        for var g in laid.marks { g.at.y += l.baseline; marks.append(g) }
        let hang = r.reversed().prefix { m.chars[$0] == " " }.count      // spaces at the very end take no room
        wide = max(wide, l.x + (hang == 0 ? l.width : l.spots.dropLast(hang).last.map { $0.x + $0.width } ?? 0)); lines.append(l)
      }
      if end < m.chars.count { lines[lines.count - 1].next = end + 1 }
      start = end + 1
    }
    let deep = lines.last.map { m.snug ? $0.baseline : $0.top + $0.height } ?? any.line
    // Widths and heights go up to whole pixels.
    // Widths and heights are whole numbers, never too small. Only a text trimmed to its capitals takes the nearest one.
    func whole(_ v: CGFloat) -> CGFloat { (v - 0.001).rounded(.up) }
    content = CGSize(width: m.autoSize == 1 ? whole(wide) : m.box.width, height: m.autoSize == 0 ? m.box.height : m.snug ? deep.rounded() : whole(deep)); size = content
    align(m); if m.truncates { shorten(m, faces, any) }
    decorate(m, faces, any); if known == nil { made.faces = faces; keep(made) }
  }
  private mutating func align(_ m: TextModel) {
    let room = m.autoSize == 1 ? content.width : m.box.width, low = lines.isEmpty ? nil : lines[(visible(m) ?? lines.count) - 1], dy = m.autoSize == 0 && low != nil ? (m.box.height - (m.snug ? low!.baseline : low!.top + low!.height)) * [0, 0.5, 1][min(m.alignV, 2)] : 0
    var k = 0
    for i in lines.indices {
      let l = lines[i], last = i + 1 == lines.count || l.next > l.range.upperBound
      // Spaces at the end of a line hang outside it.
      let tail = l.range.reversed().prefix { m.chars[$0] == " " }.reduce(CGFloat(0)) { $0 + l.spots[$1 - l.range.lowerBound].width }, free = room - l.width + (last ? 0 : tail) - l.x
      let side = m.alignH == 3 ? (l.rtl ? 2 : 0) : m.alignH == 0 && l.rtl ? 0 : m.alignH
      let dx = side == 1 ? free / 2 : side == 2 ? free : 0
      let from = k; while k < marks.count, let c = marks[k].char, c < l.range.upperBound || marks[k].lead && c <= l.range.lowerBound { k += 1 }
      for j in from..<k { marks[j].at.x += l.x + dx; marks[j].at.y += dy }
      lines[i].x += dx; lines[i].baseline += dy; lines[i].top += dy
      if m.alignH == 3, !last, free > 0 { justify(i, from..<k, free, m) }
    }
  }
  private mutating func justify(_ i: Int, _ r: Range<Int>, _ free: CGFloat, _ m: TextModel) {
    let base = lines[i].range.lowerBound, end = lines[i].range.reversed().first { m.chars[$0] != " " } ?? base
    let gaps = lines[i].range.filter { m.chars[$0] == " " && $0 < end }; guard !gaps.isEmpty, !lines[i].rtl else { return }
    let each = free / CGFloat(gaps.count)
    func push(_ c: Int) -> CGFloat { each * CGFloat(gaps.prefix { $0 < c }.count) }
    for j in r { marks[j].at.x += push(marks[j].char ?? 0) }
    for c in lines[i].range { lines[i].spots[c - base].x += push(c); if gaps.contains(c) { lines[i].spots[c - base].width += each } }
    lines[i].width += free
  }
  /// How many lines show, or nil if all do.
  private func visible(_ m: TextModel) -> Int? {
    guard m.truncates, !lines.isEmpty else { return nil }
    let keep = m.autoSize != 0 ? (m.maxLines > 0 ? m.maxLines : lines.count) : max(1, lines.filter { $0.top - lines[0].top + $0.height / 2 <= m.box.height }.count)
    return keep < lines.count ? keep : nil
  }
  /// Ends the last line that fits with an ellipsis. The rest stays in the list, as the format expects.
  private mutating func shorten(_ m: TextModel, _ faces: [Int: Face], _ any: Face) {
    guard let keep = visible(m) else { return }
    let l = lines[keep - 1], id = m.ids[max(l.range.lowerBound, l.range.upperBound - 1)], f = faces[id] ?? any
    var c: UniChar = 0x2026, g: CGGlyph = 0; guard CTFontGetGlyphsForCharacters(f.font, &c, &g, 1) else { return }
    let a = Fonts.widths(f.font, [g])[0]
    let room = m.autoSize == 1 ? content.width : m.box.width
    let first = marks.firstIndex { !$0.lead && ($0.char ?? 0) >= l.range.lowerBound } ?? marks.count
    var cut = marks.firstIndex { ($0.char ?? 0) >= l.range.upperBound && !($0.lead && $0.char == l.range.lowerBound) } ?? marks.count
    // Drop letters, and a space before the dots, until the dots fit.
    var x = l.x + l.width
    while cut > first { let q = marks[cut - 1], blank = q.char.map { m.chars[$0] == " " } ?? false; if !blank, x + a.width <= room + 0.01 { break }; cut -= 1; x = q.at.x }
    let size = m.style(id).size * (f.script?.scale ?? 1)
    marks.insert(Mark(shape: Shape(font: f.font, glyph: g), at: CGPoint(x: x, y: l.baseline - (f.script?.rise ?? 0) * m.style(id).size), size: size, char: nil, advance: a.width / size, style: id), at: cut)
    shown = cut + 1; shownHeight = m.snug ? l.baseline.rounded() : (l.top + l.height - lines[0].top - 0.001).rounded(.up)
    if m.autoSize != 0 { self.size.height = shownHeight }
  }
  private mutating func decorate(_ m: TextModel, _ faces: [Int: Face], _ any: Face) {
    for id in Set(m.ids).sorted() { let s = m.style(id), f = faces[id] ?? any
      var rects: [CGRect] = []
      for l in lines { for r in runs(l, { m.ids[$0] == id }) {
        if s.decoration > 0 { let k = s.decoration == 1 ? s.under.place(Self.rule(f.font, false), s.size) : Self.rule(f.font, true), whole = CGRect(x: r.x, y: l.baseline.rounded() + k.y, width: r.width, height: k.height)
          rects += s.decoration == 1 && s.under.skips ? gaps(whole, l) : [whole] }
        if let k = s.link { links.append((CGRect(x: r.x, y: l.baseline - f.ascent, width: r.width, height: f.natural), k)) } } }
      if !rects.isEmpty { decorations.append((rects, id)) } }
  }
  /// Where the line under or through the text runs, from the baseline, and how thick it is.
  private static func rule(_ f: CTFont, _ through: Bool) -> (y: CGFloat, height: CGFloat) {
    let u = CTFontGetUnderlineThickness(f)
    if through, let t = CTFontCopyTable(f, CTFontTableTag(kCTFontTableOS2), []) as Data?, t.count >= 30 {
      func at(_ i: Int) -> CGFloat { CGFloat(Int16(bitPattern: UInt16(t[t.startIndex + i]) << 8 | UInt16(t[t.startIndex + i + 1]))) * CTFontGetSize(f) / CGFloat(CTFontGetUnitsPerEm(f)) }
      if at(28) > 0 { return (-at(28), at(26) > 0 ? at(26) : u) }
    }
    return through ? (-CTFontGetXHeight(f) / 2 - u / 2, u) : (-CTFontGetUnderlinePosition(f) + u / 2, u)
  }
  /// Stretches of a line, left to right as drawn, made of characters that are wanted. Letter spacing between them is covered.
  private func runs(_ l: Line, _ want: (Int) -> Bool) -> [(x: CGFloat, width: CGFloat)] {
    let order = l.range.sorted { l.spots[$0 - l.range.lowerBound].x < l.spots[$1 - l.range.lowerBound].x }
    var out: [(x: CGFloat, width: CGFloat)] = [], joined = false
    for i in order { guard want(i) else { joined = false; continue }
      let s = l.spots[i - l.range.lowerBound], x = l.x + s.x
      if joined { out[out.count - 1].width = x + s.width - out[out.count - 1].x } else { out.append((x, s.width)) }; joined = true }
    return out
  }

  // MARK: Shaping one paragraph
  fileprivate struct Paragraph {
    /// Where lines may end, and how much room each letter takes. Worked out once, when the first line has to be cut.
    final class Cuts { private let lock = NSLock(); private var made: (gap: [CGFloat], stops: [Int])?
      func get(_ f: () -> (gap: [CGFloat], stops: [Int])) -> (gap: [CGFloat], stops: [Int]) { lock.lock(); defer { lock.unlock() }; if let made { return made }; let q = f(); made = q; return q } }
    let cuts = Cuts()
    let setter: CTTypesetter, chars: Range<Int>, m: TextModel, faces: [Int: Face], any: Face, rtl: Bool
    let source: [Int]        // UTF-16 position in the shaped string -> character
    let first: [Int]         // character, from the paragraph's start -> UTF-16 position
    let string: NSString
    private static func grid(_ v: CGFloat, _ size: CGFloat) -> CGFloat { size > 0 ? (v / size * 1024).rounded(.toNearestOrAwayFromZero) * size / 1024 : v }
    private func spacing(_ c: Int) -> CGFloat { (faces[m.ids[c]] ?? any).spacing }
    func line(_ r: Range<Int>) -> (marks: [Mark], width: CGFloat, spots: [(x: CGFloat, width: CGFloat)]) {
      guard !r.isEmpty else { return ([], 0, []) }
      let from = first[r.lowerBound - chars.lowerBound], to = first[r.upperBound - chars.lowerBound]
      let l = CTTypesetterCreateLine(setter, CFRange(location: from, length: to - from))
      var out: [Mark] = [], spots = [(x: CGFloat, width: CGFloat)](repeating: (.nan, 0), count: r.count), push: CGFloat = 0, end: CGFloat = 0
      for run in CTLineGetGlyphRuns(l) as! [CTRun] {
        let n = CTRunGetGlyphCount(run), a = CTRunGetAttributes(run) as! [CFString: Any], font = a[kCTFontAttributeName] as! CTFont, back = CTRunGetStatus(run).contains(.rightToLeft)
        var gs = [CGGlyph](repeating: 0, count: n), ps = [CGPoint](repeating: .zero, count: n), ks = [CFIndex](repeating: 0, count: n), ad = [CGSize](repeating: .zero, count: n), plain = ad; let all = CFRange()
        CTRunGetGlyphs(run, all, &gs); CTRunGetPositions(run, all, &ps); CTRunGetStringIndices(run, all, &ks); CTRunGetAdvances(run, all, &ad); CTFontGetAdvancesForGlyphs(font, .horizontal, &gs, &plain, n)
        let color = CTFontGetSymbolicTraits(font).contains(.traitColorGlyphs), limits = CTRunGetStringRange(run)
        let shaped = plain; if !color { plain = Fonts.widths(font, gs) }
        if color { let f = CTFontCreateCopyWithAttributes(font, 64, nil, nil), k = CTFontGetSize(font) / 64; CTFontGetAdvancesForGlyphs(f, .horizontal, &gs, &plain, n); for i in 0..<n { plain[i].width *= k } }   // macOS widens small emoji, the format does not
        var k = 0
        while k < n {
          // Glyphs that share a place in the text form one unit; so do characters joined into one glyph.
          var e = k + 1; while e < n, ks[e] == ks[k] { e += 1 }
          let after = back ? (k == 0 ? limits.location + limits.length : ks[k - 1]) : (e < n ? ks[e] : limits.location + limits.length)
          let c0 = source[ks[k]], cs = c0..<max(c0 + 1, after < source.count ? source[after] : r.upperBound), id = m.ids[c0], script = faces[id]?.script, size = m.style(id).size * (script?.scale ?? 1), rise = (script?.rise ?? 0) * m.style(id).size
          // The format's letter widths are whole 1024ths of the font size, one letter at a time, so long lines only match if ours are too.
          let exact = (k..<e).reduce(CGFloat(0)) { $0 + ad[$1].width }, w = (k..<e).reduce(CGFloat(0)) { $0 + Self.grid(plain[$1].width, size) + Self.grid(ad[$1].width - shaped[$1].width, size) }
          let x0 = (k..<e).map { ps[$0].x }.min()! + push
          for g in k..<e where gs[g] != 0xFFFF { let em = color ? cs.map { Int(m.chars[$0].value) } : []
            out.append(Mark(shape: Shape(font: font, glyph: gs[g]), at: CGPoint(x: ps[g].x + push, y: -ps[g].y - rise), size: size, char: c0, advance: plain[g].width / size, style: id, emoji: em)) }
          let part = w / CGFloat(cs.count)
          for (q, c) in cs.enumerated() where r.contains(c) { spots[c - r.lowerBound] = (x0 + part * CGFloat(back ? cs.count - 1 - q : q), part) }
          end = max(end, x0 + w); push += w - exact + spacing(c0); k = e
        }
      }
      var x: CGFloat = 0; for i in spots.indices { if spots[i].x.isNaN { spots[i].x = x }; x = spots[i].x + spots[i].width }
      return (out.sorted { rtl ? false : ($0.char ?? 0) < ($1.char ?? 0) }, end, spots)
    }
    /// Splits the paragraph so each part fits. Spaces at the end of a line may stick out.
    func breaks(_ wide: CGFloat, _ indent: CGFloat, tight: Int?, style: Int = 0) -> [Range<Int>] {
      guard wide.isFinite, !chars.isEmpty else { return [chars] }
      let lo = chars.lowerBound, (gap, stops) = cuts.get {
        let spots = line(chars).spots; var gap = [CGFloat](repeating: 0, count: chars.count)
        for c in chars { gap[c - lo] = spots[c - lo].width + spacing(c) }
        var stops: [Int] = []; let t = CFStringTokenizerCreate(nil, string, CFRange(location: 0, length: string.length), kCFStringTokenizerUnitLineBreak, nil)!
        while CFStringTokenizerAdvanceToNextToken(t) != [] { let r = CFStringTokenizerGetCurrentTokenRange(t), e = r.location + r.length; stops.append(e < source.count ? source[e] : chars.upperBound) }
        if stops.last != chars.upperBound { stops.append(chars.upperBound) }; return (gap, stops) }
      var out: [Range<Int>] = [], a = lo, x: CGFloat = indent, prev = lo
      func ink(_ r: Range<Int>) -> CGFloat { var e = r.upperBound; while e > r.lowerBound, m.chars[e - 1] == " " { e -= 1 }; guard e > r.lowerBound else { return 0 }; return (r.lowerBound..<e).reduce(0) { $0 + gap[$1 - lo] } - spacing(e - 1) }
      for s in stops where s > prev {
        if out.count == tight, x + ink(prev..<s) > wide + 0.02 {
          for c in prev..<s { if x + gap[c - lo] - spacing(c) > wide + 0.02, c > a { out.append(a..<c); a = c; x = 0 }; x += gap[c - lo] }
          prev = s; continue }
        if x + ink(prev..<s) > wide + 0.02, prev > a { out.append(a..<prev); a = prev; x = 0 }
        // A word wider than the layer breaks between letters.
        if x + ink(prev..<s) > wide + 0.02 { for c in prev..<s { if x + gap[c - lo] - spacing(c) > wide + 0.02, c > a, m.chars[c] != " " { out.append(a..<c); a = c; x = 0 }; x += gap[c - lo] } }
        else { x += (prev..<s).reduce(0) { $0 + gap[$1 - lo] } }
        prev = s
      }
      out.append(a..<chars.upperBound)
      guard style > 0, out.count > 1, tight.map({ out.count <= $0 + 1 }) ?? true else { return out }
      var from = lo; return LineBreaks(parts: stops.filter { $0 > lo }.map { s in defer { from = s }; return LineBreaks.Part(range: from..<s, all: (from..<s).reduce(0) { $0 + gap[$1 - lo] }, ink: ink(from..<s)) }, wide: wide, indent: indent).set(out, style)
    }
  }
  private static func shape(_ m: TextModel, _ r: Range<Int>, _ faces: [Int: Face], _ any: Face, side: Int) -> Paragraph {
    let s = NSMutableAttributedString(); var source: [Int] = [], first: [Int] = [], i = r.lowerBound
    while i < r.upperBound {
      let id = m.ids[i], st = m.style(id); var j = i, part = String.UnicodeScalarView()
      while j < r.upperBound, m.ids[j] == id {
        let c = m.chars[j]; first.append(source.count)
        var t = String(c)
        switch st.textCase { case 1: t = t.uppercased(); case 2: t = t.lowercased()
          case 3: if j == r.lowerBound || !(CharacterSet.alphanumerics.contains(m.chars[j - 1]) || m.chars[j - 1] == "'" || m.chars[j - 1] == "\u{2019}") { t = t.uppercased() }
          default: break }
        source.append(contentsOf: repeatElement(j, count: t.utf16.count)); part.append(contentsOf: t.unicodeScalars); j += 1
      }
      var look: [NSAttributedString.Key: Any] = [kCTFontAttributeName as NSAttributedString.Key: (faces[id] ?? any).font]; if st.features["kern"] == 0 { look[kCTKernAttributeName as NSAttributedString.Key] = 0 }     // the font setting alone doesn't switch it off
      s.append(NSAttributedString(string: String(part), attributes: look)); i = j
    }
    first.append(source.count); let rtl = side == 0 ? Self.rightToLeft(s.string) : side == 2
    if side > 0 { var way: CTWritingDirection = rtl ? .rightToLeft : .leftToRight
      let p = withUnsafePointer(to: &way) { q in [CTParagraphStyleSetting(spec: .baseWritingDirection, valueSize: MemoryLayout<CTWritingDirection>.size, value: q)].withUnsafeBufferPointer { CTParagraphStyleCreate($0.baseAddress, 1) } }
      s.addAttribute(kCTParagraphStyleAttributeName as NSAttributedString.Key, value: p, range: NSRange(location: 0, length: s.length)) }
    let setter = CTTypesetterCreateWithAttributedString(s)
    return Paragraph(setter: setter, chars: r, m: m, faces: faces, any: any, rtl: rtl, source: source, first: first, string: s.string as NSString)
  }
  /// The direction of the first letter that has one.
  static func rightToLeft(_ s: String) -> Bool {
    for u in s.unicodeScalars where u.properties.isAlphabetic { return isRTL(u) }
    return false
  }
  static func isRTL(_ u: Unicode.Scalar) -> Bool { (0x590...0x8FF).contains(u.value) || (0xFB1D...0xFDFF).contains(u.value) || (0xFE70...0xFEFF).contains(u.value) || (0x10800...0x10FFF).contains(u.value) || (0x1E800...0x1EFFF).contains(u.value) }

  /// Where each character starts on its line, as the format lists it.
  var offsets: [CGFloat] { lines.flatMap { l in l.spots.map(\.x) + (l.next > l.range.upperBound ? [l.spots.last.map { $0.x + $0.width } ?? 0] : []) } }

  // MARK: Caret and selection
  public func line(of i: Int) -> Int { max(0, (lines.lastIndex { $0.range.lowerBound <= i }) ?? 0) }
  /// Where the caret stands before character `i`.
  public func caret(_ i: Int, line n: Int? = nil) -> CGRect {
    guard !lines.isEmpty else { return CGRect(x: 0, y: 0, width: 0, height: max(size.height, 1)) }
    let l = lines[n ?? line(of: i)], k = i - l.range.lowerBound; var x = l.rtl ? l.width : 0
    if l.spots.indices.contains(k) { x = l.rtl ? l.spots[k].x + l.spots[k].width : l.spots[k].x } else if let s = l.spots.last { x = l.rtl ? s.x : s.x + s.width }
    return CGRect(x: l.x + x, y: l.top, width: 0, height: l.height)
  }
  public func position(at p: CGPoint) -> Int {
    guard let l = lines.first(where: { p.y < $0.top + $0.height }) ?? lines.last else { return 0 }
    let x = p.x - l.x; var best = l.range.lowerBound, near = CGFloat.infinity
    for (k, s) in l.spots.enumerated() { for (e, c) in [(s.x, l.rtl ? 1 : 0), (s.x + s.width, l.rtl ? 0 : 1)] where abs(e - x) < near { near = abs(e - x); best = l.range.lowerBound + k + c } }
    // The end of a wrapped line belongs to the next one, so stay before its last space.
    if best == l.range.upperBound, l.next == best, l !== lines.last! { best -= 1 }
    return best
  }
  public func boxes(_ r: Range<Int>) -> [CGRect] {
    lines.compactMap { l in
      let a = max(r.lowerBound, l.range.lowerBound), b = min(r.upperBound, l.next); guard a < b else { return nil }
      let q = runs(l) { r.contains($0) }, extra: CGFloat = r.upperBound > l.range.upperBound && l.next > l.range.upperBound ? 4 : 0      // show that the line break is selected
      let x0 = q.map(\.x).min() ?? l.x, x1 = q.map { $0.x + $0.width }.max() ?? l.x
      return CGRect(x: x0, y: l.top, width: x1 - x0 + extra, height: l.height) }
  }
}
private func !== (a: TextLayout.Line, b: TextLayout.Line) -> Bool { a.range != b.range }
