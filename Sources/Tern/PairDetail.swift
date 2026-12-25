import AppKit
import FigCodec

extension UI {
  /// What is new in a comparison, and the grounds of lines of code that came and went.
  static let added = pair(c(0, 118, 60), c(121, 210, 151)), addedGround = pair(c(222, 245, 230), c(33, 66, 46)), goneGround = pair(c(255, 230, 225), c(80, 41, 35))
}
extension Differing.Kind {
  /// As layers are labeled where two designs are compared.
  var label: String { switch self { case .added: "Added"; case .removed: "Deleted"; case .changed: "Edited" } }
  var shade: NSColor { switch self { case .added: UI.added; case .removed: UI.danger; case .changed: UI.accent } }
}
extension SpecRow {
  /// The value as Inspect says it, in the unit that is chosen there.
  var said: String { lengths.isEmpty ? value : lengths.map(Handover.length).joined(separator: ", ") }
  var shade: NSColor? { color.map { NSColor(srgbRed: $0[0], green: $0[1], blue: $0[2], alpha: $0.count > 3 ? $0[3] : 1) } }
}

/// What differs in one layer: its code line by line, and its values, old and new.
final class PairDetail: NSView {
  struct Subject { var name: String, type: String, kind: Differing.Kind, inside = 0, values: [ValuePair] = [], old: String? = nil, new: String? = nil, note: String? = nil }
  /// The language or the unit is another one.
  var again: () -> Void = {}
  /// Rows of a file that is compared stand in a narrow panel, where the name is in the list already.
  var named = true
  private let scroll = PanelScroll(), body = TopView(); private var rows: NSStackView?; private(set) var subject: Subject?, words = ""
  override var isFlipped: Bool { true }
  init() {
    super.init(frame: .zero); scroll.documentView = body; scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.verticalScroller = SlimScroller(); scroll.scrollerStyle = .overlay; scroll.automaticallyAdjustsContentInsets = false; addSubview(scroll) }
  required init?(coder: NSCoder) { nil }
  override func layout() { super.layout(); if scroll.frame != bounds { let wide = scroll.frame.width; scroll.frame = bounds; if wide != bounds.width { fill() } else { settle() } } }
  private func settle() { guard let s = rows else { return }; body.frame = NSRect(x: 0, y: 0, width: bounds.width, height: max(s.fittingSize.height, bounds.height)); body.layoutSubtreeIfNeeded() }

  /// Without a subject it says `w`.
  func show(_ s: Subject?, _ w: String = "") { let same = s?.name == subject?.name && s?.type == subject?.type; subject = s; words = w; fill(); if !same { body.scroll(.zero) } }
  private func fill() {
    rows?.removeFromSuperview(); rows = nil; guard bounds.width > 40 else { return }; let w = bounds.width; var out: [NSView] = []
    func text(_ t: String, _ c: NSColor = UI.dim) -> NSTextField { let l = label(t, 11, c); l.lineBreakMode = .byWordWrapping; l.maximumNumberOfLines = 0; l.preferredMaxLayoutWidth = w - 32; return l }
    if let s = subject {
      if named { out.append(PairHead(s)) }
      if let n = s.note { out.append(text(n)) }
      if s.old != nil || s.new != nil {
        let d = CodeDiff(s.old, s.new), l = Handover.language, box = DiffBox(d); let word = WordMenu(l.rawValue, help: "Language") { [weak self] in self?.languages() ?? [] }, copy = Button("", icon: "doc.on.doc", .ghost, help: s.new == nil ? "Copy the old code" : "Copy the new code") { Share.copy(s.new ?? s.old ?? "") }
        out.append(head("Code", [word, copy])); out.append(d.isSame ? text("The code is the same.") : box) }
      if !s.values.isEmpty {
        out.append(head("Properties", [])); var last = ""; for v in s.values { if v.section != last { last = v.section; let t = label(last, 11, UI.ink, .medium); out.append(t) }
          if s.kind == .changed { out.append(PairRow(v, w - 32)) } else if let r = v.new ?? v.old { out.append(ValueRow(r.name, r.said, tint: r.shade)) } } }
    } else if !words.isEmpty { out.append(text(words)) }
    let s = NSStackView(views: out); s.orientation = .vertical; s.alignment = .leading; s.spacing = 8; s.edgeInsets = NSEdgeInsets(top: !named ? 12 : subject == nil ? 16 : 0, left: 16, bottom: 16, right: 16); s.translatesAutoresizingMaskIntoConstraints = false; body.addSubview(s)
    for (a, b) in zip(out, out.dropFirst()) where a is ValueRow && b is ValueRow { s.setCustomSpacing(0, after: a) }
    for v in out { v.widthAnchor.constraint(equalToConstant: w - 32).isActive = true }; NSLayoutConstraint.activate([s.leadingAnchor.constraint(equalTo: body.leadingAnchor), s.topAnchor.constraint(equalTo: body.topAnchor), s.widthAnchor.constraint(equalToConstant: w)]); rows = s
    body.frame = NSRect(x: 0, y: 0, width: w, height: 10); s.layoutSubtreeIfNeeded(); settle() }
  private func head(_ t: String, _ tools: [NSView]) -> NSView { let l = label(t, 11, UI.ink, .semibold); l.setAccessibilityRole(.staticText); let s = NSStackView(views: [l, NSView()] + tools); s.spacing = 8; s.heightAnchor.constraint(equalToConstant: 32).isActive = true; return s }
  /// As in Inspect, where the choice is the same one.
  private func languages() -> [MenuEntry] {
    let now = Handover.language, u = Handover.unit(now), then = { [weak self] in self?.again() }
    return Specs.Code.allCases.map { c in MenuEntry(Handover.title(c), checked: c == now) { Handover.language = c; then() } } + [.separator, .header("Unit")] + now.units.map { n in MenuEntry(Handover.title(unit: n), checked: n == u.name) { Handover.choose(n, for: now); then() } } }
  /// For the test driver.
  var told: String {
    guard let s = subject else { return words }; let d = CodeDiff(s.old, s.new).lines, n = { (k: CodeDiff.Side) in d.filter { $0.side == k }.count }
    return "\(s.kind.label) \(s.name)" + (s.note.map { " (\($0))" } ?? "") + " | code =\(n(.both)) -\(n(.old)) +\(n(.new)) | " + s.values.map { "\($0.section).\($0.name): \($0.old?.said ?? "none") > \($0.new?.said ?? "none")" }.joined(separator: "; ") }
}

/// The layer's name, and what happened to it.
private final class PairHead: NSView {
  private let s: PairDetail.Subject
  init(_ s: PairDetail.Subject) { self.s = s; super.init(frame: .zero); toolTip = s.name; setAccessibilityElement(true); setAccessibilityRole(.staticText); setAccessibilityValue(s.name + ", " + words) }
  required init?(coder: NSCoder) { nil }
  private var words: String { s.kind.label + (s.inside > 0 ? " with \(s.inside.formatted()) inside" : "") }
  override var isFlipped: Bool { true }
  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 60) }
  override func draw(_ r: NSRect) {
    let cut = NSMutableParagraphStyle(); cut.lineBreakMode = .byTruncatingTail; UI.symbol(SearchPanel.icon(s.type), 12, UI.dim)?.paint(in: NSRect(x: -4, y: 12, width: 24, height: 24))
    NSAttributedString(string: s.name, attributes: [.font: UI.font(13, .semibold), .foregroundColor: UI.ink, .paragraphStyle: cut]).draw(in: NSRect(x: 24, y: 16, width: bounds.width - 24, height: 17))
    NSAttributedString(string: words, attributes: [.font: UI.font(11, .medium), .foregroundColor: s.kind.shade, .paragraphStyle: cut]).draw(in: NSRect(x: 24, y: 36, width: bounds.width - 24, height: 15)) }
}

/// One value, old and new, beside each other or one under the other when they are long. A click copies the new one.
final class PairRow: Control {
  private let pair: ValuePair, stacked: Bool; private var copied = false; private static let none = "None"
  init(_ p: ValuePair, _ wide: CGFloat) {
    pair = p; let half = (wide - 28) / 2; func need(_ r: SpecRow?) -> CGFloat { r.map { ceil(($0.said as NSString).size(withAttributes: [.font: UI.font(11)]).width) + ($0.color == nil ? 0 : 20) } ?? 0 }; stacked = max(need(p.old), need(p.new)) > half; super.init(frame: .zero)
    let a = p.old?.said ?? Self.none, b = p.new?.said ?? Self.none; toolTip = "Old: \(a.prefix(300))\nNew: \(b.prefix(300))\nClick to copy the new value"; setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel("\(p.name), \(a) became \(b), copy") }
  required init?(coder: NSCoder) { nil }
  override var isFlipped: Bool { true }
  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: stacked ? 56 : 38) }
  override func draw(_ r: NSRect) {
    let box = bounds.insetBy(dx: -4, dy: 0); if hovering || pressed { (pressed ? UI.fieldDown : UI.field).setFill(); NSBezierPath(roundedRect: box, xRadius: UI.radius, yRadius: UI.radius).fill() }
    if focused { UI.accent.setStroke(); let l = NSBezierPath(roundedRect: box.insetBy(dx: 0.75, dy: 0.75), xRadius: UI.radius, yRadius: UI.radius); l.lineWidth = 1.5; l.stroke() }
    let cut = NSMutableParagraphStyle(); cut.lineBreakMode = .byTruncatingTail
    func write(_ s: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ c: NSColor) { NSAttributedString(string: s, attributes: [.font: UI.font(11), .foregroundColor: c, .paragraphStyle: cut]).draw(in: NSRect(x: x, y: y, width: w, height: 15)) }
    func value(_ v: SpecRow?, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ c: NSColor) { var x = x, w = w
      if let t = v?.shade { let q = NSRect(x: x + 0.5, y: y + 0.5, width: 14, height: 14), p = NSBezierPath(roundedRect: q, xRadius: 3, yRadius: 3); Checker.split(t, p, q); UI.lineHover.setStroke(); p.stroke(); x += 20; w -= 20 }
      write(v?.said ?? Self.none, x, y, w, v == nil ? UI.faint : c) }
    let w = bounds.width; write(copied ? "Copied" : pair.name, 0, 3, w, copied ? UI.accent : UI.dim); let arrow = UI.symbol("arrow.right", 10, UI.faint)
    if stacked { value(pair.old, 20, 19, w - 20, UI.dim); arrow?.paint(in: NSRect(x: -4, y: 34, width: 20, height: 20)); value(pair.new, 20, 37, w - 20, UI.ink) }
    else { let half = (w - 28) / 2; value(pair.old, 0, 20, half, UI.dim); arrow?.paint(in: NSRect(x: half + 4, y: 17, width: 20, height: 20)); value(pair.new, half + 28, 20, half, UI.ink) } }
  override var acceptsFirstResponder: Bool { takesFocus }
  override func keyDown(with e: NSEvent) { if [36, 49, 76].contains(e.keyCode) { press() } else { super.keyDown(with: e) } }
  override func mouseDown(with e: NSEvent) { settle(); pressed = true }
  override func mouseUp(with e: NSEvent) { guard pressed else { return }; pressed = false; if bounds.contains(convert(e.locationInWindow, from: nil)) { press() } }
  override func accessibilityPerformPress() -> Bool { press(); return true }
  private func press() { Share.copy((pair.new ?? pair.old)?.said ?? ""); copied = true; needsDisplay = true; DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in self?.copied = false; self?.needsDisplay = true } }
}

/// Code with the lines that went and those that came, each on a ground of its own and with a sign in front.
final class DiffBox: NSView {
  private let lines: [CodeDiff.Line], view = NSTextView(); private var tall: CGFloat = 0; private static let mono = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular), side: CGFloat = 24
  override var isFlipped: Bool { true }
  init(_ d: CodeDiff) {
    lines = Array(d.lines.prefix(400)); super.init(frame: .zero); view.isEditable = false; view.isSelectable = true; view.drawsBackground = false; view.textContainerInset = .zero; view.textContainer?.lineFragmentPadding = 0; view.isVerticallyResizable = false; view.isHorizontallyResizable = false
    let all = NSMutableAttributedString(); for (i, l) in lines.enumerated() { let st = NSMutableParagraphStyle(); st.minimumLineHeight = 16; st.maximumLineHeight = 16; st.lineBreakMode = .byWordWrapping; st.headIndent = 12; all.append(NSAttributedString(string: l.text + (i < lines.count - 1 ? "\n" : ""), attributes: [.font: Self.mono, .foregroundColor: l.side == .both ? UI.dim : UI.ink, .paragraphStyle: st])) }
    view.textStorage?.setAttributedString(all); addSubview(view); setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Code, old and new"); view.setAccessibilityLabel(lines.map { ($0.side == .old ? "removed " : $0.side == .new ? "added " : "") + $0.text }.joined(separator: "\n")) }
  required init?(coder: NSCoder) { nil }
  override func setFrameSize(_ z: NSSize) { let old = frame.width; super.setFrameSize(z); guard old != z.width, z.width > Self.side + 30, let c = view.textContainer, let m = view.layoutManager else { return }
    let w = z.width - Self.side - 8; c.widthTracksTextView = false; c.containerSize = NSSize(width: w, height: 1e6); m.ensureLayout(for: c); let h = ceil(m.usedRect(for: c).height); view.frame = NSRect(x: Self.side, y: 8, width: w, height: h); if h != tall { tall = h; invalidateIntrinsicContentSize() }; needsDisplay = true }
  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: tall + 16) }
  override func draw(_ r: NSRect) {
    let box = NSBezierPath(roundedRect: bounds, xRadius: UI.radius, yRadius: UI.radius); UI.field.setFill(); box.fill(); guard let m = view.layoutManager else { return }; NSGraphicsContext.saveGraphicsState(); box.addClip(); defer { NSGraphicsContext.restoreGraphicsState() }; var at = 0
    for (i, l) in lines.enumerated() { let n = (l.text as NSString).length + (i < lines.count - 1 ? 1 : 0); defer { at += n }; guard l.side != .both else { continue }
      let g = m.glyphRange(forCharacterRange: NSRange(location: at, length: n), actualCharacterRange: nil); var q = n == 0 ? m.extraLineFragmentRect : m.lineFragmentRect(forGlyphAt: g.location, effectiveRange: nil); if n > 0 { m.enumerateLineFragments(forGlyphRange: g) { f, _, _, _, _ in q = q.union(f) } }
      (l.side == .old ? UI.goneGround : UI.addedGround).setFill(); NSRect(x: 0, y: q.minY + 8, width: bounds.width, height: q.height).fill()
      NSAttributedString(string: l.side == .old ? "−" : "+", attributes: [.font: Self.mono, .foregroundColor: l.side == .old ? UI.danger : UI.added]).draw(at: NSPoint(x: 9, y: q.minY + 9)) } }
}
