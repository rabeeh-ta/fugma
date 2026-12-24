import AppKit
import FigCodec
import ImageIO

/// Small pictures of image fills for the panel, read away from the main thread and kept.
enum FillThumbs {
  private static let kept: NSCache<NSString, NSImage> = { let c = NSCache<NSString, NSImage>(); c.countLimit = 200; return c }(); private static var asked = Set<String>()
  static func get(_ hash: String, _ a: Archive, _ then: @escaping () -> Void) -> NSImage? {
    if let i = kept.object(forKey: hash as NSString) { return i }; guard asked.insert(hash).inserted else { return nil }
    DispatchQueue.global(qos: .userInitiated).async {
      let im = (try? a.view("images/" + hash)).flatMap { $0 }.flatMap { CGImageSourceCreateWithData($0 as CFData, nil) }.flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 64, kCGImageSourceShouldCacheImmediately: true] as CFDictionary) }
      DispatchQueue.main.async { asked.remove(hash); if let im { kept.setObject(NSImage(cgImage: im, size: NSSize(width: im.width, height: im.height)), forKey: hash as NSString); then() } } }
    return nil }
}

/// One adjustment: its name, a line with a knob, and the value. The middle is no change; a double press goes back to it.
final class AdjustRow: DragControl {
  let name: String; private(set) var value: CGFloat { didSet { needsDisplay = true; setAccessibilityValue("\(Int((value * 100).rounded()))") } }
  var preview: (CGFloat) -> Void = { _ in }, commit: (CGFloat) -> Void = { _ in }; private var first: CGFloat = 0
  init(_ n: String, _ v: CGFloat) { name = n; value = v; first = v; super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.slider); setAccessibilityLabel(n); setAccessibilityValue("\(Int((v * 100).rounded()))")
    ended = { [weak self] in guard let self, value != first else { return }; first = value; commit(value) } }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 22) }
  private var track: NSRect { NSRect(x: 78, y: bounds.midY - 1.5, width: max(bounds.width - 78 - 40, 1), height: 3) }
  override func mouseDown(with e: NSEvent) { if e.clickCount == 2 { value = 0; preview(0); ended() } else if convert(e.locationInWindow, from: nil).x > 70 { super.mouseDown(with: e) } }
  override func move(to p: NSPoint) { var v = min(max((p.x - track.minX) / track.width, 0), 1) * 2 - 1; if abs(v) < 0.04 { v = 0 }; v = (v * 100).rounded() / 100; if v != value { value = v; preview(v) } }
  override func nudge(_ dx: CGFloat, _ dy: CGFloat) { value = min(max(((value + dx + dy) * 100).rounded() / 100, -1), 1); preview(value) }
  override func draw(_ r: NSRect) {
    write(name, UI.font(11), UI.dim, in: NSRect(x: 0, y: 0, width: 74, height: bounds.height)); write("\(Int((value * 100).rounded()))", UI.font(11, .medium), value == 0 ? UI.dim : UI.ink, in: NSRect(x: bounds.width - 34, y: 0, width: 34, height: bounds.height), .right)
    let t = track, x = t.minX + t.width * (value + 1) / 2, l = NSBezierPath(roundedRect: t, xRadius: 1.5, yRadius: 1.5); UI.line.setFill(); l.fill()
    UI.accent.setFill(); NSRect(x: min(x, t.midX), y: t.minY, width: abs(x - t.midX), height: t.height).fill(); UI.lineHover.setFill(); NSRect(x: t.midX - 0.5, y: t.minY - 2, width: 1, height: 7).fill()
    let k = NSBezierPath(ovalIn: NSRect(x: x - 5.5, y: t.midY - 5.5, width: 11, height: 11)); NSColor.white.setFill(); k.fill(); (focused || pressed ? UI.accent : UI.lineHover).setStroke(); k.lineWidth = focused || pressed ? 2 : 1; k.stroke() }
}

extension Editor {
  static let modes = [(2, "Fill"), (1, "Fit"), (0, "Crop"), (3, "Tile")], adjusting = [(4, "Exposure"), (8, "Contrast"), (7, "Saturation"), (6, "Temperature"), (0, "Tint"), (2, "Highlights"), (1, "Shadows")]
  /// A picture fill. It opens to show how the picture sits in the layer and how it is adjusted.
  func pictureRow(_ n: Node, _ list: PaintList, _ i: Int, _ p: Paint, _ end: [NSView]) -> NSView {
    let open = work.open.map { $0.list == list && $0.at == i } ?? false; var head: SampleRow!
    head = SampleRow("Image", Self.modes.first { $0.0 == p.scaleMode }?.1 ?? "", open: open, dim: !p.visible, sample: { [weak self] r in
      let o = NSBezierPath(roundedRect: r, xRadius: 4, yRadius: 4); UI.raised.setFill(); o.fill()
      if let h = p.image, let a = self?.engine?.archive, let im = FillThumbs.get(h, a, { [weak head] in head?.needsDisplay = true }) { NSGraphicsContext.saveGraphicsState(); o.addClip(); let k = max(r.width / im.size.width, r.height / im.size.height), s = NSSize(width: im.size.width * k, height: im.size.height * k)
        im.draw(in: NSRect(x: r.midX - s.width / 2, y: r.midY - s.height / 2, width: s.width, height: s.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil); NSGraphicsContext.restoreGraphicsState() }
      UI.lineHover.setStroke(); o.lineWidth = 1; o.stroke() }) { [weak self] in guard let self else { return }; work.open = open ? nil : (list, i); rebuild() }
    func edit(_ c: PictureChange) -> Edit { .look(.picture(list, i, c)) }
    let fade = amount("", p.opacity * 100, 0...100, "Opacity", suffix: "%") { .paint(list, .opacity(i, $0 / 100)) }; fade.widthAnchor.constraint(equalToConstant: 58).isActive = true
    head.setContentHuggingPriority(.init(1), for: .horizontal); let bar = NSStackView(views: [head, fade] + end); bar.distribution = .fill; bar.spacing = 2; bar.setCustomSpacing(6, after: head); bar.setCustomSpacing(6, after: fade)
    guard open else { return bar }
    let how = Dropdown(help: "How the picture sits in the layer"); how.items = Self.modes.map(\.1); how.index = Self.modes.firstIndex { $0.0 == p.scaleMode } ?? 0; how.pick = { [weak self] k in self?.apply(n, edit(.mode(Self.modes[k].0))) }
    let turn = Button("", icon: "rotate.right", .ghost, help: "Turn a quarter to the right") { [weak self] in self?.apply(n, edit(.turn)) }, other = Button("", icon: "photo.on.rectangle", .ghost, help: "Choose another picture") { [weak self] in self?.choosePicture(n, list, i) }
    how.setContentHuggingPriority(.init(1), for: .horizontal); let line = NSStackView(views: [how, turn, other]); line.distribution = .fill; line.spacing = 2; line.setCustomSpacing(6, after: how); var rows: [NSView] = [bar, line]
    if p.scaleMode == 3 { rows.append(amount(icon: "square.grid.2x2", p.scale * 100, 1...1000, "Size of one tile", suffix: "%") { edit(.tile($0 / 100)) }) }
    if p.scaleMode == 0, picked.count == 1, !n.insideInstance { let t = label("Drag the dots on the canvas to crop", 11); rows.append(t) }
    // Contrast is written as at most 0.3; more changes nothing.
    for (k, name) in Self.adjusting { let full: CGFloat = k == 8 ? 0.3 : 1, a = AdjustRow(name, min(max(CGFloat(p.adjust?[k] ?? 0) / full, -1), 1)); a.preview = { [weak self] v in self?.tryOut(n, [edit(.adjust(k, v * full))]) }; a.commit = { [weak self] v in self?.apply(n, edit(.adjust(k, v * full))) }; rows.append(a) }
    let s = NSStackView(views: rows); s.orientation = .vertical; s.alignment = .leading; s.spacing = 8; for x in rows { x.widthAnchor.constraint(equalTo: s.widthAnchor).isActive = true }; for a in rows where a is AdjustRow { s.setCustomSpacing(2, after: a) }; return s
  }
  /// The corners of the whole picture, also where it reaches outside the layer, and its middle.
  func cropKnobs(_ k: Knobs, _ n: Node, _ list: PaintList, _ i: Int) {
    guard let size = n.p.size, size.width > 0, size.height > 0 else { return }; let first = paints(n, list)[i].transform, up = n.toPage; var hold = CGPoint.zero
    guard abs(first.a * first.d - first.b * first.c) > 1e-9, abs(up.a * up.d - up.b * up.c) > 1e-9 else { return }
    /// From the picture, 0 to 1, to the layer in its own lengths.
    func place(_ t: CGAffineTransform) -> CGAffineTransform { t.inverted().concatenating(CGAffineTransform(scaleX: size.width, y: size.height)) }
    let start = place(first), marks = [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1), CGPoint(x: 0.5, y: 0.5)]
    func now() -> [CGPoint] { let p = paints(n, list), t = p.indices.contains(i) && p[i].scaleMode == 0 ? place(p[i].transform) : start; return marks.map { $0.applying(t).applying(up) } }
    k.dots = { now().enumerated().map { .init(at: $1, shape: $0 == 4 ? .side : .end, help: $0 == 4 ? "Move the picture" : "Make the picture larger or smaller") } }
    k.lines = { let c = now(); return (0..<4).map { (c[$0], c[($0 + 1) % 4]) } }
    k.cancel = { [unowned self] in endTrial(); showKnobs() }
    k.drag = { [unowned self] d, at, keys, done in
      if keys.contains(.function) { let c = now()[d]; hold = CGPoint(x: c.x - at.x, y: c.y - at.y); return }
      let q = CGPoint(x: at.x + hold.x, y: at.y + hold.y).applying(up.inverted()), was = marks[d].applying(start); var to = start
      if d == 4 { var v = CGPoint(x: q.x - was.x, y: q.y - was.y); if keys.contains(.shift) { if abs(v.x) > abs(v.y) { v.y = 0 } else { v.x = 0 } }; to = start.concatenating(CGAffineTransform(translationX: v.x, y: v.y)) }
      else {
        // From the corner across, or from the middle with Option.
        let o = keys.contains(.option) ? marks[4].applying(start) : marks[(d + 2) % 4].applying(start), a = CGPoint(x: was.x - o.x, y: was.y - o.y), l = a.x * a.x + a.y * a.y, s = max(((q.x - o.x) * a.x + (q.y - o.y) * a.y) / max(l, 1e-6), 0.02)
        to = start.concatenating(CGAffineTransform(translationX: -o.x, y: -o.y)).concatenating(CGAffineTransform(scaleX: s, y: s)).concatenating(CGAffineTransform(translationX: o.x, y: o.y)) }
      let t = CGAffineTransform(scaleX: size.width, y: size.height).concatenating(to.inverted()), e = Edit.look(.picture(list, i, .crop(t)))
      if done { apply(n, e) } else { tryOut(n, [e]); k.needsDisplay = true } }
  }
}
