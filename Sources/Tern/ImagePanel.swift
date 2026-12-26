import AppKit
import FigCodec
import ImageIO

/// Small pictures of image fills for the panel, read away from the main thread and kept.
enum FillThumbs {
  private static let kept: NSCache<NSString, NSImage> = { let c = NSCache<NSString, NSImage>(); c.countLimit = 200; return c }(); private static var asked: [String: [() -> Void]] = [:]
  static func get(_ hash: String, _ a: Archive, _ then: @escaping () -> Void) -> NSImage? {
    if let i = kept.object(forKey: hash as NSString) { return i }; if asked[hash] != nil { asked[hash]!.append(then); return nil }; asked[hash] = [then]
    DispatchQueue.global(qos: .userInitiated).async {
      let q = Painter.reel(hash), i = q?.frame ?? 0
      let im = (try? a.view("images/" + (q?.hash ?? hash))).flatMap { $0 }.flatMap { CGImageSourceCreateWithData($0 as CFData, nil) }.flatMap { CGImageSourceCreateThumbnailAtIndex($0, i, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 64, kCGImageSourceShouldCacheImmediately: true] as CFDictionary) }
      DispatchQueue.main.async { let l = asked.removeValue(forKey: hash) ?? []; if let im { kept.setObject(NSImage(cgImage: im, size: NSSize(width: im.width, height: im.height)), forKey: hash as NSString); l.forEach { $0() } } } }
    return nil }
}

/// One adjustment: its name, a line with a knob, and the value. The middle is no change; a double press goes back to it.
final class AdjustRow: DragControl {
  let name: String; private(set) var value: CGFloat { didSet { needsDisplay = true; setAccessibilityValue("\(Int((value * 100).rounded()))") } }
  var preview: (CGFloat) -> Void = { _ in }, commit: (CGFloat) -> Void = { _ in }; private var first: CGFloat = 0
  init(_ n: String, _ v: CGFloat) { name = n; value = v; first = v; super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.slider); setAccessibilityLabel(n); setAccessibilityValue("\(Int((v * 100).rounded()))")
    ended = { [weak self] in guard let self, value != first else { return }; first = value; commit(value) } }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 24) }
  private var track: NSRect { NSRect(x: 88, y: bounds.midY - 1, width: max(bounds.width - 96, 1), height: 2) }
  override func mouseDown(with e: NSEvent) { if e.clickCount == 2 { value = 0; preview(0); ended() } else if convert(e.locationInWindow, from: nil).x > 78 { super.mouseDown(with: e) } }
  override func move(to p: NSPoint) { var v = min(max((p.x - track.minX) / track.width, 0), 1) * 2 - 1; if abs(v) < 0.04 { v = 0 }; v = (v * 100).rounded() / 100; if v != value { value = v; preview(v) } }
  override func nudge(_ dx: CGFloat, _ dy: CGFloat) { value = min(max(((value + dx + dy) * 100).rounded() / 100, -1), 1); preview(value) }
  override func draw(_ r: NSRect) {
    let busy = hovering || focused || pressed; write(name, UI.font(11), UI.ink, in: NSRect(x: 0, y: 0, width: 84, height: bounds.height))
    let t = track, x = t.minX + t.width * (value + 1) / 2, l = NSBezierPath(roundedRect: t, xRadius: 1, yRadius: 1); UI.raisedHover.setFill(); l.fill(); UI.ink.setFill(); NSRect(x: min(x, t.midX), y: t.minY, width: abs(x - t.midX), height: t.height).fill()
    let m = NSBezierPath(ovalIn: NSRect(x: t.midX - 2, y: t.midY - 2, width: 4, height: 4)); (value == 0 ? UI.dim : UI.ink).setFill(); m.fill()
    let k = NSBezierPath(ovalIn: NSRect(x: x - 6, y: t.midY - 6, width: 12, height: 12)); NSGraphicsContext.saveGraphicsState(); let d = NSShadow(); d.shadowBlurRadius = 2; d.shadowOffset = NSSize(width: 0, height: -0.5); d.shadowColor = NSColor.black.withAlphaComponent(0.35); d.set(); NSColor.white.setFill(); k.fill(); NSGraphicsContext.restoreGraphicsState()
    if focused || pressed { UI.brand.setStroke(); k.lineWidth = 1.5; k.stroke() }
    // The number stands where the name is while the line is under the pointer or the keys.
    if busy { let w = width(name, UI.font(11)); if w < 50 { write("\(Int((value * 100).rounded()))", UI.font(11), UI.dim, in: NSRect(x: 50, y: 0, width: 30, height: bounds.height), .right) } } }
}

/// The picture of a paint. A press on it chooses another one.
final class PictureView: Control {
  private unowned let editor: Editor; private let paint: Paint, run: () -> Void
  init(_ e: Editor, _ p: Paint, _ f: @escaping () -> Void) { editor = e; paint = p; run = f; super.init(frame: .zero); toolTip = nil; setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel("Upload from computer") }
  required init?(coder: NSCoder) { nil }
  /// A picture dropped on it takes its place.
  var take: ((Outside) -> Void)? { didSet { registerForDraggedTypes([.fileURL, .png, .tiff]) } }
  override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { guard take != nil, Outside.on(s.draggingPasteboard).count == 1 else { return [] }; hovering = true; return .copy }
  override func draggingExited(_ s: NSDraggingInfo?) { hovering = false }
  override func performDragOperation(_ s: NSDraggingInfo) -> Bool { hovering = false; guard let o = Outside.on(s.draggingPasteboard).first else { return false }; take?(o); return true }
  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 156) }
  override var acceptsFirstResponder: Bool { takesFocus }
  override func draw(_ r: NSRect) {
    let p = NSBezierPath(roundedRect: bounds, xRadius: UI.radius, yRadius: UI.radius); Checker.draw(under: .clear, p, bounds)
    if let h = paint.still, let a = editor.engine?.archive, let im = FillThumbs.get(h, a, { [weak self] in self?.needsDisplay = true }), im.size.width > 0, im.size.height > 0 { let k = min(bounds.width / im.size.width, bounds.height / im.size.height), s = NSSize(width: im.size.width * k, height: im.size.height * k)
      NSGraphicsContext.saveGraphicsState(); p.addClip(); im.draw(in: NSRect(x: bounds.midX - s.width / 2, y: bounds.midY - s.height / 2, width: s.width, height: s.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil); NSGraphicsContext.restoreGraphicsState() }
    if paint.isGif { let f = UI.font(11, .medium), t = NSRect(x: bounds.minX + 8, y: bounds.height - 26, width: width("GIF", f) + 12, height: 18); NSColor.black.withAlphaComponent(0.65).setFill(); NSBezierPath(roundedRect: t, xRadius: 4, yRadius: 4).fill(); write("GIF", f, .white, in: t, .center) }
    if hovering || focused || pressed || PlainPicture.isPlain(paint) { if hovering || pressed { NSColor.black.withAlphaComponent(PlainPicture.isPlain(paint) ? 0.08 : 0.3).setFill(); p.fill() }; let f = UI.font(11, .medium), t = "Upload from computer", w = width(t, f) + 24, b = NSRect(x: ((bounds.width - w) / 2).rounded(), y: ((bounds.height - 24) / 2).rounded(), width: w, height: 24), o = NSBezierPath(roundedRect: b, xRadius: UI.radius, yRadius: UI.radius); (pressed ? UI.brandDown : UI.brand).setFill(); o.fill(); write(t, f, UI.onAccent, in: b, .center) }
    if focused { let o = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.75, dy: 0.75), xRadius: UI.radius, yRadius: UI.radius); o.lineWidth = 1.5; UI.brand.setStroke(); o.stroke() } }
  override func mouseDown(with e: NSEvent) { if press(in: bounds, { pressed = $0 }) { run() } }
  override func keyDown(with e: NSEvent) { if [36, 49, 76].contains(e.keyCode) { run() } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { run(); return true }
}

extension Editor {
  static let modes = [(2, "Fill"), (1, "Fit"), (0, "Crop"), (3, "Tile")], adjusting = [(4, "Exposure"), (8, "Contrast"), (7, "Saturation"), (6, "Temperature"), (0, "Tint"), (2, "Highlights"), (1, "Shadows")]
  func pictureSample(_ p: Paint, _ r: NSRect, _ ready: @escaping () -> Void) { pictureSample(p.still, pattern: p.type == 8, r, ready) }
  func pictureSample(_ hash: String?, pattern: Bool = false, _ r: NSRect, _ ready: @escaping () -> Void) {
    let o = NSBezierPath(roundedRect: r, xRadius: 4, yRadius: 4); UI.raised.setFill(); o.fill(); if pattern { UI.symbol("square.grid.3x3.fill", 11, UI.dim)?.paint(in: r) }
    if let h = hash, let a = engine?.archive, let im = FillThumbs.get(h, a, ready) { NSGraphicsContext.saveGraphicsState(); o.addClip(); let k = max(r.width / im.size.width, r.height / im.size.height), s = NSSize(width: im.size.width * k, height: im.size.height * k)
      im.draw(in: NSRect(x: r.midX - s.width / 2, y: r.midY - s.height / 2, width: s.width, height: s.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil); NSGraphicsContext.restoreGraphicsState() }
    UI.lineHover.setStroke(); o.lineWidth = 1; o.stroke() }
  /// How a picture sits in the layer and how it is adjusted, for the picker.
  /// `well` is the swatch of the Paint tool, when they are for the fill in hand and not for one of the layer.
  func pictureSettings(_ n: Node, _ list: PaintList, _ i: Int, _ p: Paint, for well: (any LoosePaint)? = nil) -> [NSView] {
    func edit(_ c: PictureChange) -> Edit { .look(.picture(list, i, c)) }
    if let well { return loosePicture(well, p) }
    let how = Dropdown(help: "Fill mode"); how.items = Self.modes.map(\.1); how.index = Self.modes.firstIndex { $0.0 == p.scaleMode } ?? 0; how.pick = { [weak self] k in guard let self else { return }; let m = Self.modes[k].0; if m != 0 { leaveCrop() }; apply(n, edit(.mode(m))); if m == 0, picked.count == 1 { cropImage(n, (list, i)) } }
    let turn = Button("", icon: "rotate.right", .ghost, help: "Turn a quarter to the right") { [weak self] in self?.apply(n, edit(.turn)) }, gap = NSView(), show = PictureView(self, p) { [weak self] in self?.choosePicture(n, list, i) }; show.take = { [weak self] o in guard let self else { return }; work.open = (list, i); fill(picked.contains { $0 === n } ? picked : [n], list, i, from: o) }
    gap.setContentHuggingPriority(.init(1), for: .horizontal); how.widthAnchor.constraint(equalToConstant: 96).isActive = true; let line = NSStackView(views: [how, gap, turn]); line.distribution = .fill; line.spacing = 0; var rows: [NSView] = [line, show]
    if p.scaleMode == 3 { rows.append(Setting("Scale", amount(icon: nil, p.scale * 100, 1...1000, "Size of one tile", suffix: "%") { edit(.tile($0 / 100)) }, wide: 120)) }
    if p.isGif { return rows }      // these can't be adjusted
    // Contrast is written as at most 0.3; more changes nothing.
    for (k, name) in Self.adjusting { let full: CGFloat = k == 8 ? 0.3 : 1, a = AdjustRow(name, min(max(CGFloat(p.adjust?[k] ?? 0) / full, -1), 1)); a.preview = { [weak self] v in self?.tryOut(n, [edit(.adjust(k, v * full))]) }; a.commit = { [weak self] v in self?.apply(n, edit(.adjust(k, v * full))) }; rows.append(a) }
    return rows
  }
}
extension Editor {
  /// The same settings for the fill the Paint tool has in hand. Cropping by hand needs a layer that shows the picture, so that comes after painting.
  private func loosePicture(_ w: any LoosePaint, _ p: Paint) -> [NSView] {
    let l = Self.modes.filter { $0.0 != 0 || p.scaleMode == 0 }, how = Dropdown(help: "Fill mode"); how.items = l.map(\.1); how.index = l.firstIndex { $0.0 == p.scaleMode } ?? 0
    func send(_ c: PictureChange) { w.change(picture: c); PaintWindow.current?.picker.back() }; how.pick = { send(.mode(l[$0].0)) }
    let turn = Button("", icon: "rotate.right", .ghost, help: "Turn a quarter to the right") { send(.turn) }, gap = NSView(), show = PictureView(self, p) { [weak self, weak w] in if let w { self?.choosePicture(for: w) } }; show.take = { [weak self, weak w] o in if let w { self?.take(o, for: w) } }
    gap.setContentHuggingPriority(.init(1), for: .horizontal); how.widthAnchor.constraint(equalToConstant: 96).isActive = true; let line = NSStackView(views: [how, gap, turn]); line.distribution = .fill; line.spacing = 0; var rows: [NSView] = [line, show]
    if p.scaleMode == 3 { let f = Field("", suffix: "%", range: 1...1000, help: "Size of one tile"); f.value = Field.text(Double(p.scale) * 100); f.commit = { if let v = Double($0) { send(.tile(CGFloat(v) / 100)) } }; f.scrubbing = { [weak w] in w?.change(picture: .tile(CGFloat($0) / 100)) }; f.scrubbed = { send(.tile(CGFloat($0) / 100)) }; rows.append(Setting("Scale", f, wide: 120)) }
    if p.isGif { return rows }
    for (k, name) in Self.adjusting { let full: CGFloat = k == 8 ? 0.3 : 1, a = AdjustRow(name, min(max(CGFloat(p.adjust?[k] ?? 0) / full, -1), 1)); a.preview = { [weak w] v in w?.change(picture: .adjust(k, v * full)) }; a.commit = { v in send(.adjust(k, v * full)) }; rows.append(a) }
    return rows }
}
