import AppKit
import FigCodec
import simd

/// What the Shape builder is over, and what a drag with it passed so far.
final class BuildWork {
  /// The parts all open shapes make together. Worked out beside the main thread once the tool is taken, and again after every change.
  var parts: Once<Builder>?, made: Builder?, turn = 0
  /// Shades the part under the pointer and those a drag passed: blue where they become a shape, red where they go.
  let tone = CAShapeLayer(); var over: Int?, passed: [Int] = [], removes = false, from = CGPoint.zero
  /// What came of the last drag, as long as it is not in the file yet.
  var due: Once<Builder.Result?>?
  /// For tests: how long the main thread took to put the last one into the file, and how long finding the parts took beside it.
  static var landing = 0.0, finding = 0.0
  init() { tone.actions = ["path": NSNull(), "fillColor": NSNull(), "strokeColor": NSNull(), "hidden": NSNull()]; tone.lineWidth = 2; tone.fillColor = nil }
  func forget() { parts = nil; made = nil; over = nil; turn += 1 }
}

/// The Shape builder: a click makes a layer of the part under the pointer, a drag makes one of all it passes, and with Option they are taken away: https://help.figma.com/hc/en-us/articles/31616004109847
extension PointEditor {
  /// The arrow with a small sign beside it.
  private static func arrow(_ sign: String) -> NSCursor {
    let a = NSCursor.arrow, z = a.image.size, mark = Icons.image(sign, 11, .black), halo = Icons.image(sign, 11, .white)
    let im = NSImage(size: NSSize(width: z.width + 14, height: z.height + 8), flipped: true) { _ in
      a.image.draw(in: NSRect(origin: .zero, size: z), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil); let at = NSPoint(x: a.hotSpot.x + 10, y: a.hotSpot.y + 8)
      for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] { halo?.draw(at: NSPoint(x: at.x + CGFloat(dx), y: at.y + CGFloat(dy)), from: .zero, operation: .sourceOver, fraction: 1) }; mark?.draw(at: at, from: .zero, operation: .sourceOver, fraction: 1); return true }
    return NSCursor(image: im, hotSpot: a.hotSpot) }
  private static let adds = arrow("plus"), takes = arrow("minus")
  var buildCursor: NSCursor { grab == nil && keys.contains(.option) || builder.removes && grab != nil ? Self.takes : Self.adds }

  /// Starts finding the parts, unless they are known or being looked for.
  private func findParts() {
    guard builder.parts == nil, node != nil else { return }; let l = parts.filter { $0.node != nil }.map { ($0.shape, $0.toPage) }, w = Once { Builder(l) }, t = builder.turn; builder.parts = w
    side.async { let t0 = CACurrentMediaTime(), b = w.value, ms = (CACurrentMediaTime() - t0) * 1000; DispatchQueue.main.async { [weak self] in guard let self, builder.turn == t else { return }; builder.made = b; BuildWork.finding = ms; retarget() } } }
  /// Shows what a press would take.
  func aimBuild(_ p: CGPoint?) {
    if tool != .build { if builder.parts != nil { builder.forget(); builder.tone.path = nil }; return }
    guard grab == nil else { return }; findParts(); builder.over = p.flatMap { builder.made?.part(at: $0) }; builder.removes = keys.contains(.option); showBuild(); if p != nil { buildCursor.set() } }
  func showBuild() {
    guard tool == .build || builder.tone.path != nil else { return }; CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
    guard tool == .build, let b = builder.made else { builder.tone.path = nil; return }; let z = canvas.zoom, o = canvas.origin; var t = CGAffineTransform(a: z, b: 0, c: 0, d: z, tx: -o.x * z, ty: -o.y * z); let l = CGMutablePath()
    for i in grab == nil ? builder.over.map { [$0] } ?? [] : builder.passed { if let p = b.parts[i].shown.copy(using: &t) { l.addPath(p) } }
    let c = builder.removes ? UI.danger : Look.mark; builder.tone.path = l.isEmpty ? nil : l; builder.tone.fillColor = c.withAlphaComponent(0.25).cgColor; builder.tone.strokeColor = c.cgColor }

  func beginBuild(_ p: CGPoint, _ f: NSEvent.ModifierFlags) {
    // One layer comes of several here, for which there is no place in each variant.
    if editor.multi.set != nil { editor.say(Refusal("This doesn't work with Multi-edit variants. Press Q to leave it first")); return }
    chooseNone(); findParts(); if builder.made == nil { builder.made = builder.parts?.value }; builder.over = nil; builder.removes = f.contains(.option); builder.from = p; builder.passed = builder.made?.part(at: p).map { [$0] } ?? []; grab = .build; showBuild(); buildCursor.set() }
  /// Every part between here and the last place belongs to it too.
  func goBuild(_ p: CGPoint) {
    guard let b = builder.made else { return }; let a = builder.from, n = min(max(Int((hypot(p.x - a.x, p.y - a.y) * canvas.zoom / 3).rounded(.up)), 1), 400); var new = false
    for i in 1...n { let t = CGFloat(i) / CGFloat(n); if let k = b.part(at: CGPoint(x: a.x + (p.x - a.x) * t, y: a.y + (p.y - a.y) * t)), !builder.passed.contains(k) { builder.passed.append(k); new = true } }; builder.from = p; if new { showBuild() } }
  /// The new outlines are worked out beside the main thread too, and then go to the file as one step.
  func endBuild() {
    let l = builder.passed, keep = !builder.removes; builder.passed = []; guard !l.isEmpty, let b = builder.made else { showBuild(); return }; let w = Once { b.take(l, keep: keep) }; builder.due = w; showBuild()
    side.async { _ = w.value; DispatchQueue.main.async { [weak self] in if let self, builder.due === w { finishBuild() } } } }
  func finishBuild() {
    guard let w = builder.due else { return }; builder.due = nil; guard let r = w.value else { return }; let t0 = CACurrentMediaTime(), mine = parts.filter { $0.node != nil }.compactMap(\.node); var left: [Node]?
    busy = true; editor.act { g in let q = try g.scene.build(mine, r); left = q.left + (q.new.map { [$0] } ?? []); return (q.step, left) }; busy = false
    guard let left else { load(); return }; if left.isEmpty { editor.leavePoints() } else { open(left); retarget() }; BuildWork.landing = (CACurrentMediaTime() - t0) * 1000 }
}
