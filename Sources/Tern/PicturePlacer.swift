import AppKit
import FigCodec
import ImageIO

/// Pictures that were chosen and wait to be placed one by one. "The cursor will display a badge showing the number of assets that need to be placed": a click on the canvas makes a layer, a click on a shape
/// gives it the picture as its fill, Place all puts the rest side by side, and Delete discards them. https://help.figma.com/hc/en-us/articles/360040028034
final class PicturePlacer: CanvasCover {
  private struct Waiting { let arrival: Arrival, art: CGImage? }
  private var left: [Waiting]; private let bar = FloatingCard(), words = label("", 11)
  var count: Int { left.count }

  /// Reads the files beside the window, then hands them to the pointer.
  static func start(_ e: Editor, _ l: [Outside]) {
    guard !l.isEmpty, let g = e.engine else { return }; let page = e.canvas.page
    DispatchQueue.global(qos: .userInitiated).async { var out: [Waiting] = [], bad: [(title: String, why: String)] = []
      for o in l { autoreleasepool { do { let a = try o.arrival(); out.append(Waiting(arrival: a, art: art(a))) } catch { bad.append((o.title, (error as? Refusal)?.message ?? "“\(o.title.prefix(40))” can't be opened")) } } }
      let ready = out, wrong = bad
      DispatchQueue.main.async { guard e.engine === g, e.canvas.page === page else { return }; if let t = Editor.told(ready.map(\.arrival), wrong), let v = e.root { Toast.show(t, .info, in: v) }; if !ready.isEmpty { PicturePlacer(e, ready).begin() } } } }
  /// A small picture for the pointer. A drawing has none: it shows as a sheet.
  private static func art(_ a: Arrival) -> CGImage? { guard case .photo(let p) = a, let s = CGImageSourceCreateWithData(p.data as CFData, nil) else { return nil }; return CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 144, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) }
  private init(_ e: Editor, _ l: [Waiting]) {
    left = l; super.init(e, "Place pictures")
    let all = Button("Place all", .primary, size: .compact, help: "Place the rest side by side in the middle of the view") { [weak self] in self?.placeAll() }, gone = Button("", icon: "xmark", .ghost, help: "Discard the rest (Delete)") { [weak self] in self?.end() }
    words.textColor = UI.ink; let s = NSStackView(views: [words, all, gone]); s.spacing = 8; s.translatesAutoresizingMaskIntoConstraints = false; bar.addSubview(s)
    NSLayoutConstraint.activate([bar.heightAnchor.constraint(equalToConstant: 40), s.centerYAnchor.constraint(equalTo: bar.centerYAnchor), s.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 12), s.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -8)])
    bar.setAccessibilityElement(true); bar.setAccessibilityRole(.toolbar); bar.setAccessibilityLabel("Pictures to place"); tell() }
  required init?(coder: NSCoder) { nil }
  override func begin() {
    super.begin(); guard let home = editor.dock.superview else { return }; bar.translatesAutoresizingMaskIntoConstraints = false; home.addSubview(bar, positioned: .below, relativeTo: editor.dock)
    NSLayoutConstraint.activate([bar.centerXAnchor.constraint(equalTo: editor.dock.centerXAnchor), bar.bottomAnchor.constraint(equalTo: editor.dock.topAnchor, constant: -8)]) }
  /// The rest is discarded.
  override func end() { left = []; bar.removeFromSuperview(); super.end() }
  private func tell() { words.stringValue = left.count == 1 ? "1 to place" : "\(left.count.formatted()) to place"; needsDisplay = true }

  /// The shape that would get the next picture. A drawing always becomes layers.
  private func target(_ p: CGPoint) -> Node? { guard let n = left.first, case .photo = n.arrival else { return nil }; return editor.canvas.shape(under: p, 1) }
  override func lit(_ p: CGPoint) -> Node? { target(p) ?? editor.canvas.container(p).flatMap { $0 === editor.canvas.page ? nil : $0 } }
  override func keyDown(with e: NSEvent) { switch e.keyCode { case 51, 117: end(); case 36, 76: placeAll(); default: super.keyDown(with: e) } }
  /// Delete is a key of the menu as well, for the selected layers. Here it is about the pictures.
  override func performKeyEquivalent(with e: NSEvent) -> Bool { if window?.firstResponder === self, [51, 117].contains(e.keyCode), e.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty { end(); return true }; return super.performKeyEquivalent(with: e) }

  // MARK: Placing
  override func clicked(_ q: CGPoint) {
    guard let next = left.first else { end(); return }; let k = Editor.refusals
    if let n = target(q), case .photo(let photo) = next.arrival { let i = (n.p.fills ?? []).lastIndex { $0.type == 5 && $0.visible } ?? (n.p.fills ?? []).lastIndex { $0.visible }; editor.act { g in (try g.scene.fill([n], with: photo, .fills, at: i, g.archive), [n]) } }
    else if let home = editor.canvas.taker(q) { editor.land(in: home, at: q) { g in try g.scene.place([next.arrival], at: q, in: home, g.archive) } } else { NSSound.beep(); return }
    guard k == Editor.refusals else { return }; left.removeFirst(); if left.isEmpty { end() } else { tell(); window?.makeFirstResponder(self); if let p = at { move(p) } } }
  private func placeAll() { let l = left.map(\.arrival); end(); editor.placeInView(arrivals: l) }

  override func draw(_ r: NSRect) {
    guard let p = at, let n = left.first else { return }; let size = n.arrival.size, k = min(64 / max(size.width, size.height, 1), 1), z = CGSize(width: max(size.width * k, 12), height: max(size.height * k, 12))
    let b = NSRect(x: (p.x + 14).rounded(), y: (p.y + 14).rounded(), width: z.width.rounded(), height: z.height.rounded()), o = NSBezierPath(roundedRect: b, xRadius: 3, yRadius: 3)
    if let i = n.art { NSGraphicsContext.saveGraphicsState(); o.addClip(); NSImage(cgImage: i, size: b.size).draw(in: b, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil); NSGraphicsContext.restoreGraphicsState() } else { UI.popover.setFill(); o.fill(); if let s = Icons.image("photo", 16, UI.dim) { s.draw(in: NSRect(x: b.midX - 8, y: b.midY - 8, width: 16, height: 16)) } }
    UI.popoverEdge.setStroke(); o.lineWidth = 1; o.stroke()
    let t = left.count.formatted() as NSString, f: [NSAttributedString.Key: Any] = [.font: UI.font(11, .semibold), .foregroundColor: NSColor.white], w = t.size(withAttributes: f), g = NSRect(x: b.maxX - 8, y: b.minY - 8, width: max(16, ceil(w.width) + 8), height: 16)
    UI.brand.setFill(); NSBezierPath(roundedRect: g, xRadius: 8, yRadius: 8).fill(); t.draw(at: NSPoint(x: g.midX - w.width / 2, y: g.midY - w.height / 2), withAttributes: f) }
}
extension Editor {
  /// Pictures that were read already, side by side in the middle of the selected frame or of what is in view.
  func placeInView(arrivals l: [Arrival]) {
    guard !l.isEmpty, canvas.page != nil else { return }; func put(_ p: CGPoint, _ home: Node) { land(in: home, at: p) { g in try g.scene.place(l, at: p, in: home, g.archive) }; follow() }
    if let p = placeChosen() { put(p.at, p.home) } else { let v = canvas.visiblePage, c = CGPoint(x: v.midX, y: v.midY); if let n = canvas.taker(c) { put(c, n) } } }
}
