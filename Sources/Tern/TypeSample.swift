import AppKit
import FigCodec

/// At the top of the type settings: a few words in the font as it is set now, or what the setting under the pointer does.
/// https://help.figma.com/hc/en-us/articles/360039956634
final class TypeSample: NSView {
  /// What to show for a setting. The number is the choice that is pointed at.
  enum Show: Equatable { case align(Int), line(Int), letters(Int), trim(Int), list(Int), level, listGap, gap, indent, cut(Int), wrap(Int), under(Underline), position(Int), hangMarks(Bool), hangList(Bool), feature(String, Bool), axis(FontAxis) }
  var style: TextStyle? { didSet { needsDisplay = true } }
  var show: Show? { didSet { guard show != oldValue else { return }; clock?.invalidate(); clock = nil; if case .axis = show, !UI.calm { from = CACurrentMediaTime(); let t = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] _ in self?.needsDisplay = true }; RunLoop.main.add(t, forMode: .common); clock = t }; needsDisplay = true } }
  private var clock: Timer?, from = 0.0
  init() { super.init(frame: .zero); heightAnchor.constraint(equalToConstant: 112).isActive = true; setAccessibilityElement(true); setAccessibilityRole(.staticText); setAccessibilityLabel("Preview") }
  required init?(coder: NSCoder) { nil }
  deinit { clock?.invalidate() }
  override var isFlipped: Bool { true }
  override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window == nil { show = nil } }

  private static let block = "Good type is felt before it is seen. It sets the pace, leaves room between ideas and lets the words do their work."
  private func words(_ t: String, _ s: TextStyle, _ size: CGFloat, _ f: (NSMutableParagraphStyle) -> Void = { _ in }) -> NSMutableAttributedString {
    let p = NSMutableParagraphStyle(); p.lineBreakMode = .byClipping; f(p); var a: [NSAttributedString.Key: Any] = [.font: Fonts.sample(s, size) ?? UI.font(size), .foregroundColor: UI.ink, .paragraphStyle: p]
    if s.decoration == 1 { a[.underlineStyle] = NSUnderlineStyle.single.rawValue }; if s.decoration == 2 { a[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }; if s.spacing.units == 2 { a[.kern] = size * s.spacing.value / 100 }
    return NSMutableAttributedString(string: s.textCase == 1 ? t.uppercased() : s.textCase == 2 ? t.lowercased() : s.textCase == 3 ? t.capitalized : t, attributes: a) }     // small caps come with the font: see `Fonts.sample`
  /// One line in the middle, smaller when it wouldn't fit.
  @discardableResult private func line(_ t: String, _ s: TextStyle, _ size: CGFloat = 24, at x: CGFloat = 16, wide: CGFloat? = nil) -> NSRect {
    let room = wide ?? bounds.width - 32; var l = words(t, s, size), z = l.size(); if z.width > room { l = words(t, s, max(size * room / z.width, 11)); z = l.size() }
    let at = NSPoint(x: x, y: ((bounds.height - z.height) / 2).rounded()); l.draw(at: at); return NSRect(origin: at, size: z) }
  /// Several lines, in the middle of the height.
  private func lines(_ l: NSAttributedString) {
    let r = l.boundingRect(with: NSSize(width: bounds.width - 32, height: 1000), options: [.usesLineFragmentOrigin, .usesFontLeading]), h = min(r.height.rounded(.up), bounds.height - 16); l.draw(with: NSRect(x: 16, y: ((bounds.height - h) / 2).rounded(), width: bounds.width - 32, height: h), options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine]) }

  override func draw(_ r: NSRect) {
    UI.field.setFill(); NSBezierPath(roundedRect: bounds, xRadius: UI.radius, yRadius: UI.radius).fill(); guard let s = style else { return }
    NSGraphicsContext.saveGraphicsState(); defer { NSGraphicsContext.restoreGraphicsState() }; NSBezierPath(rect: bounds.insetBy(dx: 12, dy: 0)).addClip(); var plain = s; plain.decoration = 0; plain.textCase = 0; let small: CGFloat = 11
    switch show {
    case nil: if s.decoration == 1, s.under != Underline() { lined("Preview", s, s.under) } else { line("Preview", s) }
    case .line(let i): var q = s; q.decoration = i; line("Preview", q)
    case .letters(let i): var q = s; q.textCase = i; q.features["smcp"] = i == 4 ? 1 : nil; q.features["c2sc"] = nil; line("Preview", q)
    case .align(let i): lines(words(Self.block, plain, small) { $0.alignment = [.left, .center, .right, .justified][min(i, 3)]; $0.lineBreakMode = .byWordWrapping })
    case .gap: lines(words("Good type is felt before it is seen.\nIt leaves room between ideas.", plain, small) { $0.paragraphSpacing = 14; $0.lineBreakMode = .byWordWrapping })
    case .indent: lines(words(Self.block + "\n" + "It is quiet when it has to be.", plain, small) { $0.firstLineHeadIndent = 18; $0.lineBreakMode = .byWordWrapping })
    case .cut(let i): let l = words(Self.block + " " + Self.block + " " + Self.block, plain, small) { $0.lineBreakMode = .byWordWrapping }
      l.draw(with: NSRect(x: 16, y: 22, width: bounds.width - 32, height: 68), options: i == 1 ? [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine] : [.usesLineFragmentOrigin, .usesFontLeading])
    case .wrap(let i): set("Good type is felt before it is seen, and it sets the pace of the whole page", plain, 14) { $0.base.wrap = i }
    case .under(let u): lined("Typography", s, u)
    case .list(let i): list(["First", "Second", "Third"], i, [0, 0, 0], plain, 0)
    case .level: list(["First", "One deeper", "Second"], 1, [0, 1, 0], plain, 0)
    case .listGap: list(["First", "Second", "Third"], 1, [0, 0, 0], plain, 8)
    case .trim(let i):
      let f = Fonts.sample(plain, 32) ?? UI.font(32), b = line("Preview", plain, 32), base = b.minY + f.ascender, top = i == 1 ? base - f.capHeight : b.minY, foot = i == 1 ? base : b.maxY
      UI.brand.setFill(); for y in [top, foot] { NSRect(x: 12, y: y.rounded(), width: bounds.width - 24, height: 1).fill() }
    case .position(let i):
      let l = words("X", plain, 24), n = words("2", plain, i == 0 ? 24 : 15); if i > 0 { n.addAttribute(.baselineOffset, value: i == 2 ? 9 : -4, range: NSRange(location: 0, length: n.length)) }; l.append(n); let z = l.size(); l.draw(at: NSPoint(x: 16, y: ((bounds.height - z.height) / 2).rounded()))
    case .hangMarks(let on): beside(["\u{201C}Type is what", "language looks like.\u{201D}"], ["\u{201C}", ""], on, plain)
    case .hangList(let on): beside(["•  First", "•  Second", "•  Third"], ["•  ", "•  ", "•  "], on, plain)
    case .feature(let tag, let on): var q = plain; q.features[tag] = on ? 1 : 0; line(Fonts.sample(of: tag, s), q)
    case .axis(let a):
      func turned(_ v: CGFloat) -> TextStyle { var q = plain; q.variations.removeAll { $0.tag == a.tag }; q.variations.append(.init(tag: a.tag, value: v)); return q }
      if UI.calm { let w = (bounds.width - 40) / 2; line("Preview", turned(a.low), 18, at: 16, wide: w); line("Preview", turned(a.high), 18, at: 24 + w, wide: w) }
      else { let t = (CACurrentMediaTime() - from) / 2.4, k = (1 - cos(t * 2 * .pi)) / 2; line("Preview", turned(a.low + (a.high - a.low) * CGFloat(k))) } } }
  /// Words with a line under them. A thickness in pixels grows as the words do.
  private func lined(_ t: String, _ s: TextStyle, _ u: Underline) {
    set(t, s, 28) { $0.base.decoration = 1; $0.base.under = u; if let k = [u.thickness, u.offset].compactMap({ $0 }).first(where: { $0.units == 1 }), k.value > 0 { let f = 28 / max(s.size, 1); if u.thickness?.units == 1 { $0.base.under.thickness!.value *= f }; if u.offset?.units == 1 { $0.base.under.offset!.value *= f } } } }
  /// Words set by our own layout, the way the canvas shows them.
  private func set(_ t: String, _ s: TextStyle, _ size: CGFloat, _ f: (inout TextModel) -> Void) {
    var m = TextModel(); m.base = s; m.base.size = size; m.base.line = .init(100, 2); let c = UI.ink.usingColorSpace(.sRGB) ?? .black; m.base.color = [c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent]; f(&m); m.autoSize = 2; m.box = CGSize(width: bounds.width - 32, height: 10); m.replace(0..<0, with: t, style: 0)
    guard let l = TextLayout(m), let g = NSGraphicsContext.current?.cgContext else { line("Preview", s); return }; g.saveGState(); g.translateBy(x: 16, y: ((bounds.height - l.size.height) / 2).rounded()); l.draw(g, m); g.restoreGState() }
  /// Lines at an edge that shows, with what stands before it.
  private func beside(_ l: [String], _ front: [String], _ on: Bool, _ s: TextStyle) {
    let x: CGFloat = 48, all = l.map { words($0, s, 14) }, high = all.map { $0.size().height }.reduce(0, +), top = ((bounds.height - high) / 2).rounded(); var y = top
    UI.brand.setFill(); NSRect(x: x, y: top - 4, width: 1, height: high + 8).fill()
    for (i, w) in all.enumerated() { w.draw(at: NSPoint(x: x - (on ? words(front[i], s, 14).size().width : 0), y: y)); y += w.size().height } }
  private func list(_ l: [String], _ kind: Int, _ levels: [Int], _ s: TextStyle, _ gap: CGFloat) {
    let out = NSMutableAttributedString(); var n = 0
    for (i, w) in l.enumerated() { let deep = CGFloat(levels[i]) * 16; if levels[i] == 0 { n += 1 }; let mark = kind == 0 ? "" : kind == 1 ? "•\t" : "\(n).\t"
      out.append(words(mark + w + (i < l.count - 1 ? "\n" : ""), s, 13) { p in p.tabStops = [NSTextTab(textAlignment: .left, location: 16 + deep)]; p.firstLineHeadIndent = deep; p.headIndent = 16 + deep; p.paragraphSpacing = gap }) }
    lines(out) }
}

extension Setting {
  /// Tells the sample what this row does while the pointer is over it. `f` gets the choice pointed at, or nil for the row itself.
  func shows(on s: TypeSample, _ f: @escaping (Int?) -> TypeSample.Show?) -> Setting {
    let parts = arrangedSubviews.compactMap { $0 as? Segmented }.first
    pointed = { [weak s, weak parts] on in s?.show = on ? f(parts?.isEnabled == true ? parts?.hot : nil) : nil }; parts?.looked = { [weak self] in self?.pointed?(true) }; return self }
}
