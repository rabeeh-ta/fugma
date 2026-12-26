import Foundation
import CoreGraphics

/// What decides a colour from outside the layer.
public enum ColourSource: Hashable, Sendable { case variable(GUID), style(GUID) }

/// The colours used in some layers and everything inside them.
public struct ColourSurvey {
  public struct Colour { public let rgb: [CGFloat]; public internal(set) var uses = 0, linked = 0
    /// The variable or style behind it, when they were gathered apart. The same code may then come several times.
    public internal(set) var source: ColourSource?; var apart = false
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
  static func each(_ l: [Paint], style: GUID?, _ f: ([CGFloat], Bool, ColourSource?) -> Void) {
    for p in l where p.visible && p.opacity > 0 { if p.type == 0 { f(p.color, style != nil || p.colorVar != nil, source(p, nil, style)) } else if p.type < 5 { for (k, s) in p.stops.enumerated() { f(s.0, style != nil || p.stopVars?.isEmpty == false, source(p, k, style)) } } } }
  static func source(_ p: Paint, _ stop: Int?, _ style: GUID?) -> ColourSource? { style.map { .style($0) } ?? (stop.map { p.link(stop: $0) } ?? p.colorVar).map { .variable($0) } }
}

extension Scene {
  /// Gathers the colours of `l`, looking at no more than `most` layers. `apart`: a colour that follows a variable or style is one of its own. Call through `Engine.shared`. nil if `pause` ended it.
  public func colours(in l: [Node], most: Int = 20_000, apart: Bool = false, _ pause: @escaping () -> Bool) -> ColourSurvey? {
    struct Key: Hashable { let rgb: Int, source: ColourSource? }
    var out = ColourSurvey(), at: [Key: Int] = [:], ended = false, seen = Set<ObjectIdentifier>(), all: [ColourSurvey.Colour] = []
    walk(l, { if !pause() { ended = true }; return !ended }) { n in
      guard seen.count < most else { out.cut = true; return false }; guard seen.insert(ObjectIdentifier(n)).inserted else { return false }
      let p = n.p; func note(_ c: [CGFloat], _ linked: Bool, _ from: ColourSource?) {
        let b = SwapFinder.bytes(c), k = Key(rgb: b[0] << 16 | b[1] << 8 | b[2], source: apart ? from : nil), i = at[k] ?? { var c = ColourSurvey.Colour(rgb: b.map { CGFloat($0) / 255 }); c.source = k.source; c.apart = apart; all.append(c); at[k] = all.count - 1; return all.count - 1 }()
        all[i].uses += 1; if linked { all[i].linked += 1 }; if all[i].nodes.last !== n { all[i].nodes.append(n) } }
      if !n.isGroup { ColourSurvey.each(p.fills ?? [], style: p.fillStyle, note); ColourSurvey.each(p.strokes ?? [], style: p.strokeStyle, note)
        if !n.isWords, let t = p.styleTable { for k in Set((p.fillGeo ?? []).map { Int($0.style) }).sorted() { if k > 0, let l = t[k] { ColourSurvey.each(l, style: nil, note) } } }
        else if let t = p.styleTable { let used = Set(p.charStyles ?? []); for (k, l) in t.sorted(by: { $0.key < $1.key }) where used.contains(k) { ColourSurvey.each(l, style: nil, note) } } }
      return true }
    out.seen = seen.count; out.colours = all.enumerated().sorted { ($1.element.nodes.count, $0.offset) < ($0.element.nodes.count, $1.offset) }.map(\.element); return ended ? nil : out
  }

  /// Gives everything that has a colour another one, as one step. Paints keep how see-through they are. Styles and variables are let go of, only here.
  /// `count` is how many layers changed, `stayed` why some did not.
  public func recolour(_ c: ColourSurvey.Colour, to: [CGFloat]) throws -> (step: Step, count: Int, stayed: [Refusal]) { try recolour(c, to, nil) }
  /// The same, but a variable decides the colour from now on.
  public func recolour(_ c: ColourSurvey.Colour, follow g: GUID) throws -> (step: Step, count: Int, stayed: [Refusal]) { try recolour(c, nil, g) }
  private func recolour(_ c: ColourSurvey.Colour, _ to: [CGFloat]?, _ follow: GUID?) throws -> (step: Step, count: Int, stayed: [Refusal]) { try repainting(c.nodes) { try repaint($0, c, to, follow) } }
  /// Writes other paints on layers, also in instances, as one step. `f` says what each layer has to say for it, or nothing.
  func repainting(_ l: [Node], _ f: (Node) throws -> [String: Data?]) throws -> (step: Step, count: Int, stayed: [Refusal]) {
    var count = 0, no: [Refusal] = []
    let s = try Memo.during(self) { try step { s in
      var inside: [ObjectIdentifier: (host: Node, work: [(Spot, Node, [String: Data?])])] = [:], order: [ObjectIdentifier] = [], own: [(Node, [String: Data?])] = []
      // Everything is worked out before anything is written, as writing in a copy builds its layers again.
      for n in l {
        let ch: [String: Data?]; do { ch = try f(n) } catch let r as Refusal { no.append(r); continue }; if ch.isEmpty { continue }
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
  private func repaint(_ n: Node, _ c: ColourSurvey.Colour, _ to: [CGFloat]?, _ follow: GUID?) throws -> [String: Data?] {
    let from = SwapFinder.bytes(c.rgb), f = try n.insideInstance || n.p.type == "INSTANCE" ? merged(n) : own(n.index); var ch: [String: Data?] = [:]
    for (key, link, shown, look) in [("fillPaints", "styleIdForFill", n.p.fills, n.p.fillStyle), ("strokePaints", "styleIdForStrokeFill", n.p.strokes, n.p.strokeStyle)] {
      guard let shown, !shown.isEmpty else { continue }
      let style = styleRecord(f[link]); var l = try items("Paint", style.flatMap { try own($0)["fillPaints"] } ?? f[key]), hit = false; guard l.count == shown.count else { continue }
      for (i, p) in shown.enumerated() {
        func meant(_ v: [CGFloat], _ k: Int?) -> Bool { SwapFinder.same(v, from) && (!c.apart || ColourSurvey.source(p, k, look) == c.source) }
        if p.type == 0 { guard meant(p.color, nil) else { continue }
          guard let to else { let a = p.opacity; l[i] = try rewrite("Paint", l[i], tinted(follow, p, n).filter { knows("Paint", $0.key) }); if a < 0.999 { l[i] = try rewrite("Paint", l[i], ["opacity": encoded(a)]) }; hit = true; continue }
          let alpha = try fields("Paint", l[i])["color"].map { try read($0) { try $0.color() } }?[3] ?? 1
          l[i] = try rewrite("Paint", l[i], ["color": encoded(to[0], to[1], to[2], alpha), "colorVar": nil as Data?, "authoredColor": nil as Data?].filter { (try? fieldID("Paint", $0.key)) != nil }); hit = true }
        else if p.type < 5, case let ks = p.stops.indices.filter({ meant(p.stops[$0].0, $0) }), !ks.isEmpty {
          guard let to else { guard ks.count == 1 else { throw Refusal(message: "A gradient has this color more than once, so its colors are chosen one by one") }; l[i] = try rewrite("Paint", l[i], tinted(stop: ks[0], follow, l[i], p, n).filter { knows("Paint", $0.key) }); hit = true; continue }
          let new = p.stops.enumerated().map { ks.contains($0) ? ([to[0], to[1], to[2], $1.0[3]], $1.1) : $1 }
          l[i] = try rewrite("Paint", l[i], try gradient(l[i], p, .stops(i, new)).filter { (try? fieldID("Paint", $0.key)) != nil }); hit = true } }
      guard hit else { continue }; ch[key] = encoded(list: l); if f[link] != nil { ch[link] = .some(n.insideInstance ? try nobody() : nil) } }
    if !n.isWords, n.p.styleTable?.isEmpty == false, let v = f["vectorData"], let new = try regions(v, n, c, to, follow) { ch["vectorData"] = new }
    if n.p.styleTable?.isEmpty == false, let t = f["textData"] {
      guard let to else { let used = Set(n.p.charStyles ?? []), has = n.p.styleTable!.contains { k, l in used.contains(k) && l.contains { $0.type == 0 && SwapFinder.same($0.color, from) } }; if ch.isEmpty, has { throw Refusal(message: "Words with a color of their own are changed in the text itself") }; return ch }
      let (new, k) = try stretches(t, from, to, !c.apart || c.source != nil); if k > 0 { ch["textData"] = new } }
    return ch
  }
}
