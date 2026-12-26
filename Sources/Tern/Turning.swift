import AppKit
import FigCodec

/// Turning by hand: just outside a corner of the selection. And the pointer's shape over sides and corners.
extension Arranger {
  /// The corner a point lies just outside of. Nothing on something so small that it could not be told from its neighbours.
  func corner(outside f: CGRect, _ p: CGPoint) -> CGPoint? {
    var r = canvas.screen(f), q = canvas.screen(CGRect(origin: p, size: .zero)).origin; if let s = canvas.slant { (r, q) = canvas.laid(s, p) }; guard !r.insetBy(dx: -4, dy: -4).contains(q), r.width > 20, r.height > 20 else { return nil }
    return [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 0, y: 1), CGPoint(x: 1, y: 1)].first { let d = hypot(q.x - r.minX - r.width * $0.x, q.y - r.minY - r.height * $0.y); return d >= 7 && d < 20 } }
  func canTurn() -> Bool {
    guard !scaling, !canvas.inspecting, let s = canvas.engine?.scene, !canvas.selection.isEmpty else { return false }
    return canvas.selection.allSatisfy { $0.isLoose && $0.p.type != "SECTION" && $0.p.type != "LINE" && s.hindrance($0) == nil && !s.seated($0) } }
  func turn(_ p: CGPoint, _ steps: Bool) {
    let c = about; var a = atan2(p.y - c.y, p.x - c.x) - atan2(from.y - c.y, from.x - c.x); if a > .pi { a -= 2 * .pi } else if a < -.pi { a += 2 * .pi }
    let one: CGFloat = steps ? 15 : 1; a = (a * 180 / .pi / one).rounded() * one * .pi / 180; guard a != turnedBy else { return }; turnedBy = a; onTurn(a, about, false) }
  func turnDone() { onTurn(turnedBy == 0 ? nil : turnedBy, about, true) }

  /// The pointer shows what a press would do. Changes only when it comes over something else.
  func cursor(_ p: CGPoint, _ q: NSPoint) {
    var kind = 0; if canvas.selection.count <= 20, let f = canvas.selectionFrame, canvas.screen(f).insetBy(dx: -22, dy: -22).contains(q) {
      if canvas.selection.allSatisfy(canvas.canPull), let g = canvas.grip(at: p) { kind = canvas.slant.map { pointer(g, $0) } ?? 1 + Int(g.x * 2) + Int(g.y * 2) * 3 } else if corner(outside: f, p) != nil, canTurn() { kind = 20 } }
    if pivot.contains(p) { kind = 21 }; guard kind != pointing else { return }; pointing = kind; Self.cursor(kind).set() }
  private static let turning: NSCursor = {
    let c = NSImage.SymbolConfiguration(pointSize: 14, weight: .bold); guard let i = NSImage(systemSymbolName: "arrow.trianglehead.2.clockwise.rotate.90", accessibilityDescription: nil) ?? NSImage(systemSymbolName: "arrow.triangle.2.circlepath", accessibilityDescription: nil), let s = i.withSymbolConfiguration(c) else { return .crosshair }
    let z = NSSize(width: 22, height: 22), im = NSImage(size: z, flipped: false) { r in let q = NSRect(x: (z.width - s.size.width) / 2, y: (z.height - s.size.height) / 2, width: s.size.width, height: s.size.height); NSColor.white.withAlphaComponent(0.85).setFill(); NSBezierPath(ovalIn: r).fill(); s.draw(in: q); return true }
    return NSCursor(image: im, hotSpot: NSPoint(x: 11, y: 11)) }()
  static func cursor(_ k: Int) -> NSCursor {
    if k == 0 { return .arrow }; if k == 21 { return .crosshair }; if k == 20 { return turning }; let x = (k - 1) % 3, y = (k - 1) / 3
    if #available(macOS 15, *) { let at: [NSCursor.FrameResizePosition] = [.topLeft, .top, .topRight, .left, .left, .right, .bottomLeft, .bottom, .bottomRight]; return .frameResize(position: at[k - 1], directions: .all) }
    return x == 1 ? .resizeUpDown : y == 1 ? .resizeLeftRight : .crosshair }
}

extension Editor {
  func wireTurning() {
    wireLeaning()
    layers.pointing.onAim = { [weak self] new, old in guard let c = self?.canvas, new != nil || c.hovered === old else { return }; c.hover(new) }; layers.pointing.onCanvas = { [weak self] in self?.canvas.aimAgain() }
    canvas.onJump = { [weak self] in self?.leaving() }; canvas.onSide = { [weak self] in self?.travel($0) }
    canvas.arranger.pivot.onMoved = { [weak self] n, p in self?.act(sizes: false, repeating: false) { g in (try g.scene.setTurningPoint(n, p), nil) } }
    canvas.arranger.onTurn = { [weak self] a, c, done in guard let self else { return }; let l = picked; guard let a else { hands.stop(); canvas.drawSelection(); return }
      let sets = multi.turns(l, about: c), go = { (g: Engine) throws -> Step in try g.scene.change(sets.flatMap { g.scene.turned($0.layers, by: a, about: $0.about) }) }
      if done { act { g in (try go(g), nil) }; canvas.arranger.pivot.keep(c) } else { hands.attempt(l, go); let all = Set(l.map { Field.text(angle($0.p.transform ?? .identity)) }); fields["Rotation"]!.value = all.count == 1 ? all.first! : "" } } }

  /// Turns what is selected about its middle, by degrees as the Rotation field counts them.
  func turn(by d: CGFloat) {
    let l = picked; guard let f = canvas.selectionFrame, l.count > 1 ? canvas.arranger.canTurn() : fields["Rotation"]!.isEnabled else { NSSound.beep(); return }
    if l.count == 1, let n = l.first { let v = CGFloat(angle(n.p.transform ?? .identity)) + d; change { [self] n in edits("Rotation", v, n) }; return }
    turn(l, clockwise: -d * .pi / 180, f) }
  /// Several layers turn as one, about the middle of the box around them, or about the point someone put elsewhere.
  func turn(_ l: [Node], clockwise a: CGFloat, _ f: CGRect) {
    let c = canvas.arranger.pivot.spot ?? CGPoint(x: f.midX, y: f.midY); let sets = multi.turns(l, about: c); act { g in (try g.scene.change(sets.flatMap { g.scene.turned($0.layers, by: a, about: $0.about) }), nil) }; canvas.arranger.pivot.keep(c) }

  /// The picture and the word for a kind of layer in lists.
  static func look(_ n: Node) -> (String, String) {
    if n.p.mask == true { return ("circle.lefthalf.filled", "Mask") }; if n.isGroup { return ("tern.layer.group", "Group") }
    if n.p.type == "FRAME" { if n.ready?.first?.p.type == "SYMBOL" { return ("tern.layer.set", "Component set") }
      switch n.p.stack ?? 0 { case 1: return ("tern.layer.across", "Frame, layers across"); case 2: return ("tern.layer.down", "Frame, layers down"); case 3: return ("tern.layer.grid", "Frame"); default: return ("tern.layer.frame", "Frame") } }
    if n.p.fills?.contains(where: { $0.type == 5 && $0.visible }) == true, !n.hasChildren, !n.isWords { return ("tern.layer.image", "Image") }
    return ["TEXT": ("tern.layer.text", "Text"), "TEXT_PATH": ("tern.layer.text", "Text on a path"), "INSTANCE": ("tern.layer.instance", "Instance"), "SYMBOL": ("tern.layer.component", "Component"), "SECTION": ("tern.layer.section", "Section"), "ELLIPSE": ("tern.layer.ellipse", "Ellipse"), "VECTOR": ("tern.layer.vector", "Vector"), "LINE": ("tern.layer.line", "Line"), "STAR": ("tern.layer.star", "Star"), "REGULAR_POLYGON": ("tern.layer.polygon", "Polygon"), "BOOLEAN_OPERATION": ("tern.layer.union", "Boolean group"), "SLICE": ("tern.layer.slice", "Slice")][n.p.type ?? ""] ?? ("tern.layer.rectangle", "Shape") }
  static func icon(_ n: Node) -> String { look(n).0 }
  /// One of its fills is a GIF that shows.
  static func moves(_ n: Node) -> Bool { n.p.fills?.contains { $0.isGif && $0.visible } == true }

  /// Makes one layer around others and gives it the next free name of its kind. A frame that was there already keeps its own.
  func numbered(_ base: String, _ f: () throws -> (Step, Node)) throws -> (Step, [Node]?) {
    guard let g = engine, let page = canvas.page else { let r = try f(); return (r.0, [r.1]) }; let name = g.scene.numbered(base, near: page), had = Set(picked.map(\.index)); var n: Node!
    let s = try g.scene.recorded { n = try f().1; if !had.contains(n.index), n.p.name == base { try g.scene.edit(n, .rename(name)) } }; return (s, [n]) }

  /// More ways to paste and to select, in the menu of a layer.
  func handMenu(_ m: NSMenu, _ own: Bool) {
    hands.press(); func item(_ t: String, _ a: Selector, _ k: String = "", _ f: NSEvent.ModifierFlags = [.command, .shift], on: Bool = true) { let i = m.addItem(withTitle: t, action: a, keyEquivalent: k); i.keyEquivalentModifierMask = f; i.target = self; i.isEnabled = on }
    let layers = Clip.waits || Outside.hasLayers(Share.board); item("Paste here", #selector(pasteHere), on: canPaste); item("Paste over selection", #selector(pasteOnTop), "v", on: own && layers); item("Paste to replace", #selector(pasteInstead), "r", on: own && layers)
    m.addItem(.separator()); item("Select layer…", #selector(chooseUnder)); if picked.count > 1 { item("Tidy up", #selector(tidyPicked), "t", [.control, .option], on: own) } }
  /// Pastes with the top left corner where the pointer was when the menu opened. On a frame with auto layout the layers go in front of it, not into it: https://help.figma.com/hc/en-us/articles/4409078832791
  @objc func pasteHere() {
    if pasteStyles() { return }
    guard let g = engine, let page = canvas.page, let q = hands.pressed else { paste(nil); return }; let at = CGPoint(x: canvas.origin.x + q.x / canvas.zoom, y: canvas.origin.y + q.y / canvas.zoom); guard let c = Clip.ready else { if FigmaBoard.has || !pasteOutside(at: at) { paste(nil) }; return }; let here = c.engine === g
    let p = CGPoint(x: canvas.origin.x + q.x / canvas.zoom, y: canvas.origin.y + q.y / canvas.zoom); var into = canvas.container(p) ?? page
    act { g in var above: Node?; while into.arranges || g.scene.obstacle(into: into) != nil || here && c.copied.isFrom(into), let up = into.parent { above = into; into = up }
      let t = CGAffineTransform(translationX: p.x.rounded() - c.box.minX, y: p.y.rounded() - c.box.minY), r = try c.paste(g, into: into, above: above) { $0.concatenating(t) }; return (r.0, r.1) }; offerVariables(c) }
}
