import Foundation
import CoreGraphics

/// The colours used in some layers and everything inside them.
public struct ColourSurvey {
  public struct Colour { public let rgb: [CGFloat]; public internal(set) var uses = 0, linked = 0
    /// The layers that have it. A layer counts once, however often it has the colour.
    var nodes: [Node] = []
    public var holders: [Node] { nodes }
    public var layers: Int { nodes.count } }
  /// Most used first.
  public internal(set) var colours: [Colour] = []
  public internal(set) var seen = 0
  /// There were more layers than are looked at.
  public internal(set) var cut = false
  /// Gradients count with each of their colours. Pictures have none.
  static func each(_ l: [Paint], linked: Bool, _ f: ([CGFloat], Bool) -> Void) {
    for p in l where p.visible && p.opacity > 0 { if p.type == 0 { f(p.color, linked || p.colorVar != nil) } else if p.type < 5 { for s in p.stops { f(s.0, linked || p.stopVars?.isEmpty == false) } } } }
}

extension Scene {
  /// Gathers the colours of `l`, looking at no more than `most` layers. Call through `Engine.shared`. nil if `pause` ended it.
  public func colours(in l: [Node], most: Int = 20_000, _ pause: @escaping () -> Bool) -> ColourSurvey? {
    var out = ColourSurvey(), at: [Int: Int] = [:], ended = false, seen = Set<ObjectIdentifier>(), all: [ColourSurvey.Colour] = []
    walk(l, { if !pause() { ended = true }; return !ended }) { n in
      guard seen.count < most else { out.cut = true; return false }; guard seen.insert(ObjectIdentifier(n)).inserted else { return false }
      let p = n.p; func note(_ c: [CGFloat], _ linked: Bool) {
        let b = SwapFinder.bytes(c), k = b[0] << 16 | b[1] << 8 | b[2], i = at[k] ?? { all.append(.init(rgb: b.map { CGFloat($0) / 255 })); at[k] = all.count - 1; return all.count - 1 }()
        all[i].uses += 1; if linked { all[i].linked += 1 }; if all[i].nodes.last !== n { all[i].nodes.append(n) } }
      if !n.isGroup { ColourSurvey.each(p.fills ?? [], linked: p.fillStyle != nil, note); ColourSurvey.each(p.strokes ?? [], linked: p.strokeStyle != nil, note)
        if let t = p.styleTable { let used = Set(p.charStyles ?? []); for (k, l) in t.sorted(by: { $0.key < $1.key }) where used.contains(k) { ColourSurvey.each(l, linked: false, note) } } }
      return true }
    out.seen = seen.count; out.colours = all.enumerated().sorted { ($1.element.nodes.count, $0.offset) < ($0.element.nodes.count, $1.offset) }.map(\.element); return ended ? nil : out
  }

  /// Gives everything that has a colour another one, as one step. Paints keep how see-through they are. Styles and variables are let go of, only here.
  /// `count` is how many layers changed, `stayed` why some did not.
  public func recolour(_ c: ColourSurvey.Colour, to: [CGFloat]) throws -> (step: Step, count: Int, stayed: [Refusal]) {
    let from = SwapFinder.bytes(c.rgb); var count = 0, no: [Refusal] = []
    let s = try Memo.during(self) { try step { s in
      var inside: [ObjectIdentifier: (host: Node, work: [(Spot, Node, [String: Data?])])] = [:], order: [ObjectIdentifier] = [], own: [(Node, [String: Data?])] = []
      // Everything is worked out before anything is written, as writing in a copy builds its layers again.
      for n in c.nodes {
        let ch = try repaint(n, from, to); if ch.isEmpty { continue }
        guard n.insideInstance else { own.append((n, ch)); continue }
        do { let at = try spot(n), id = ObjectIdentifier(at.host); if inside[id] == nil { inside[id] = (at.host, []); order.append(id) }; inside[id]!.work.append((at, n, ch)) } catch let r as Refusal { no.append(r) } }
      for (n, ch) in own { note(n, s); try patch(n.index, ch); if n.p.type == "INSTANCE" { hold(n, s); if inside[ObjectIdentifier(n)] == nil { try renew(n) } } else { try refresh(n) }; count += 1 }
      for id in order { let (host, work) = inside[id]!
        for (_, n, _) in work { note(n, s) }
        // Words that a property fills in have their colours there.
        var rest: [(Spot, [String: Data?])] = []
        for (at, n, ch) in work { var ch = ch; if let t = ch["textData"], let t, let d = linked(n, "TEXT_DATA") { try assign(at.near, d, .text(textModel(n).text), rich: t); ch["textData"] = nil }; rest.append((at, ch)) }
        try relist(host.index) { a, _ in for (at, ch) in rest where !ch.isEmpty { try set(&a, at.path, ch) } }
        try renew(host); count += work.count }
      if count == 0, let r = no.first { throw r }
    } }
    return (s, count, no)
  }
  /// What a layer has to say so that one of its colours becomes another.
  private func repaint(_ n: Node, _ from: [Int], _ to: [CGFloat]) throws -> [String: Data?] {
    let f = try n.insideInstance || n.p.type == "INSTANCE" ? merged(n) : own(n.index); var ch: [String: Data?] = [:]
    for (key, link, shown) in [("fillPaints", "styleIdForFill", n.p.fills), ("strokePaints", "styleIdForStrokeFill", n.p.strokes)] {
      guard let shown, !shown.isEmpty else { continue }
      let style = styleRecord(f[link]); var l = try items("Paint", style.flatMap { try own($0)["fillPaints"] } ?? f[key]), hit = false; guard l.count == shown.count else { continue }
      for (i, p) in shown.enumerated() {
        if p.type == 0 { guard SwapFinder.same(p.color, from) else { continue }
          let alpha = try fields("Paint", l[i])["color"].map { try read($0) { try $0.color() } }?[3] ?? 1
          l[i] = try rewrite("Paint", l[i], ["color": encoded(to[0], to[1], to[2], alpha), "colorVar": nil as Data?, "authoredColor": nil as Data?].filter { (try? fieldID("Paint", $0.key)) != nil }); hit = true }
        else if p.type < 5, p.stops.contains(where: { SwapFinder.same($0.0, from) }) {
          let new = p.stops.map { SwapFinder.same($0.0, from) ? ([to[0], to[1], to[2], $0.0[3]], $0.1) : $0 }
          l[i] = try rewrite("Paint", l[i], try gradient(l[i], p, .stops(i, new)).filter { (try? fieldID("Paint", $0.key)) != nil }); hit = true } }
      guard hit else { continue }; ch[key] = encoded(list: l); if f[link] != nil { ch[link] = .some(n.insideInstance ? try nobody() : nil) } }
    if n.p.styleTable?.isEmpty == false, let t = f["textData"] { let (new, k) = try stretches(t, from, to, true); if k > 0 { ch["textData"] = new } }
    return ch
  }
}
