import AppKit
import FigCodec

/// Inspect says what the prototype does with a layer: what starts it, where it leads, and how that moves. Only to read, each value copies.
/// https://help.figma.com/hc/en-us/articles/15023124644247
extension Handover {
  func interactions(_ n: Node) -> Group? {
    guard let g = editor.engine else { return nil }; let l = g.sync { g.scene.linkItems(n) }; guard !l.isEmpty else { return nil }; var rows: [NSView] = []
    for i in l {
      if !rows.isEmpty { rows.append(SideLine()) }; rows.append(ValueRow("Trigger", LinkMode.when(i.link)))
      for (k, s) in i.steps.enumerated() { rows += step(s, k, i, g) } }
    let v = Group("Interactions", rows); v.spacing = 0; return v }

  /// One thing that happens, in the words of the Prototype panel.
  private func step(_ s: LinkItem.Step, _ k: Int, _ i: LinkItem, _ g: Engine) -> [NSView] {
    var out: [NSView] = [ValueRow("Action", LinkMode.title(s))]; let to = g.sync { editor.linker.goal(s, i, g) }
    guard case .does(let a) = s else { if case .nowhere = s { out.append(ValueRow("Destination", to)) } else if let a = i.played[k] { out += editor.linker.told(a, g) }; return out }
    switch a.kind { case .back, .close: return out
    case .url: return out + [ValueRow("Link", to)]
    case .set, .mode, .when: return out + editor.linker.told(a, g)
    case .state: out.append(ValueRow("Variant", to)); case .scroll: out.append(ValueRow("Layer", to)); case .over, .swap: out.append(ValueRow("Overlay", to)); case .go: out.append(ValueRow("Destination", to)) }
    let m = Self.motion(a); out.append(ValueRow("Animation", m.name)); guard m.moves else { return out }
    if let w = m.way { out.append(ValueRow("Direction", w)) }
    return out + [ValueRow("Curve", m.curve.name, copy: m.curve.code), ValueRow("Duration", "\(num(m.time)) ms", copy: "\(num(m.time))ms")] }
  private func num(_ v: Double) -> String { Specs.num(CGFloat(v)) }

  /// How an action moves: the name of its animation, which way it goes, its curve by name and as code, and how many milliseconds it takes.
  static func motion(_ a: Link.Action) -> (name: String, moves: Bool, way: String?, curve: (name: String, code: String), time: Double) {
    let move = a.move == "FADE" ? "DISSOLVE" : a.move == "MAGIC_MOVE" ? "SMART_ANIMATE" : a.move, away = move.hasPrefix("MOVE_OUT") || move.hasPrefix("SLIDE_OUT")
    let name = move == "SCROLL_ANIMATE" ? "Animate" : LinkMode.styles.first { move == $0.1 || $0.1.hasSuffix("_") && move.hasPrefix($0.1) && !($0.1 == "MOVE_FROM_" && away) }?.0 ?? "Instant"
    // The format says which side it comes from or goes to, people say which way it moves.
    let end = ["LEFT", "RIGHT", "TOP", "BOTTOM"].first { move.hasSuffix("_" + $0) }, way = end.map { e in (away ? ["LEFT": "Left", "RIGHT": "Right", "TOP": "Up", "BOTTOM": "Down"] : ["LEFT": "Right", "RIGHT": "Left", "TOP": "Down", "BOTTOM": "Up"])[e]! }
    let title = LinkMode.curves.first { $0.1 == a.curve }?.0 ?? (Pace.isSpring(a.curve) ? "Custom spring" : a.curve == "EASE_IN" ? "Ease in" : "Ease out"), v = a.bezier.count == 4 ? a.bezier : Pace.curves[a.curve] ?? []
    let code = a.curve == "LINEAR" ? "linear" : !Pace.isSpring(a.curve) && v.count == 4 ? "cubic-bezier(" + v.map(Specs.num).joined(separator: ", ") + ")" : title
    return (name, move != "INSTANT_TRANSITION" && name != "Instant", way, (title, code), (a.time * 1000).rounded()) }
}
