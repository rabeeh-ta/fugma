import AppKit
import FigCodec

/// Actions with variables and conditions in the window of an interaction: what they do, to read only.
extension LinkMode {
  func told(_ a: Link.Action, _ g: Engine) -> [NSView] {
    g.sync { () -> [(name: String, text: String, deep: Int)] in let s = g.scene, m = s.modes
      switch a.kind { case .set(let g, let v): return [("Target", g == 0 ? Self.strange : m.name(g) ?? Self.lost, 0), ("Value", say(v, m), 0)]; case .mode(let g, let k): return [("Collection", m.name(g) ?? "Missing collection", 0), ("Mode", mode(g, k, m), 0)]; case .when(let l): return blocks(l, s, 0); default: return [] }
    }.map { l in let t = label(l.text, 11, UI.ink); t.lineBreakMode = .byTruncatingTail; t.toolTip = l.text; guard l.deep > 0 else { return Setting(l.name, t, wide: 136) }
      let r = NSStackView(views: [t]); r.edgeInsets.left = CGFloat(l.deep) * 12; t.setContentCompressionResistancePriority(.init(1), for: .horizontal); return r } }
  private static let lost = "Missing variable", strange = "Something \(appName) can't read"
  private func say(_ v: Modes.Value, _ m: Modes) -> String { v.isRead ? Phrase.text(v) { m.name($0) ?? Self.lost } : Self.strange }
  private func mode(_ g: GUID, _ k: GUID, _ m: Modes) -> String { m.modes(of: g).first { $0.id == k }?.name ?? "Missing mode" }
  /// The If and the Else, and under each what happens then, one line for each action.
  private func blocks(_ l: [Link.Block], _ s: Scene, _ deep: Int) -> [(name: String, text: String, deep: Int)] {
    l.flatMap { b -> [(name: String, text: String, deep: Int)] in let name: String, test: String
      switch b.test { case .otherwise: (name, test) = ("Else", b.actions.isEmpty ? "Nothing" : ""); case .value(let v): (name, test) = ("If", say(v, s.modes)); case .unknown: (name, test) = ("If", Self.strange) }
      return [(name, deep > 0 ? "\(name) \(test)" : test, deep)] + b.actions.flatMap { a -> [(name: String, text: String, deep: Int)] in
        switch a.kind { case .set(let g, let v): return [("", "Set \(s.modes.name(g) ?? Self.lost) to \(say(v, s.modes))", deep + 1)]; case .mode(let g, let k): return [("", "Set \(s.modes.name(g) ?? "Missing collection") to \(mode(g, k, s.modes))", deep + 1)]
        case .when(let l): return blocks(l, s, deep + 1); case .url(let u): return [("", "Open link \(u)", deep + 1)]; default: return [("", Self.kinds[Self.number(a.kind)].0 + (a.target.map { " " + s.title($0) } ?? ""), deep + 1)] } } } }
}
