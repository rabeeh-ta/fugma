import Foundation
import CoreGraphics

public enum EffectChange {
  /// How a shadow or noise mixes with what is behind it, numbered as in `Blend`.
  case blend(Int, Int)
  /// Lets a variable decide a number, or lets go of the one that does.
  case bind(Int, EffectNumber, GUID?)
  case add(Int), remove(Int), clear, kind(Int, Int), visible(Int, Bool), color(Int, [CGFloat]), alpha(Int, CGFloat), offset(Int, x: CGFloat?, y: CGFloat?), radius(Int, CGFloat), spread(Int, CGFloat), follow(Int, GUID?), set(Int, EffectSetting), behind(Int, Bool), insert(Int, [Data]), move([Int], Int)
  /// 0 inner shadow, 1 drop shadow, 2 layer blur, 3 background blur.
  public static let names = [1: "Drop shadow", 0: "Inner shadow", 2: "Layer blur", 3: "Background blur", 6: "Texture", 7: "Noise", 8: "Glass"], order = [1, 0, 2, 3, 6, 7, 8] }

/// Effects and gradients: each change rewrites the values it is about, and copies everything else in the effect or paint.
extension Scene {
  private func f(_ v: CGFloat...) -> Data { var w = Writer(); for x in v { w.float(x) }; return w.d }
  private func u(_ v: Int) -> Data { var w = Writer(); w.uint(v); return w.d }
  func knows(_ type: String, _ field: String) -> Bool { (try? fieldID(type, field)) != nil }
  private func some(_ type: String, _ ch: [String: Data?]) -> [String: Data?] { ch.filter { knows(type, $0.key) } }
  private func list(_ d: Data?, _ type: String) throws -> [Data] {
    guard let d, let t = doc.schema.index[type] else { return [] }
    return try d.withUnsafeBytes { raw in var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: raw.count), out: [Data] = []
      for _ in 0..<(try r.varuint()) { let s = r.pos; try doc.schema.skipOne(t, &r); out.append(Data(bytes: r.base + s, count: r.pos - s)) }; return out } }
  private func joined(_ l: [Data]) -> Data { l.reduce(into: u(l.count)) { $0.append($1) } }

  // MARK: Effects

  private func plain(_ e: Effect) throws -> Data {
    let c = e.color
    return try rewrite("Effect", Data([0]), some("Effect", ["type": u(e.type), "offset": f(e.offset.x, e.offset.y), "radius": f(e.radius), "visible": Data([e.visible ? 1 : 0]), "blendMode": u(max(e.blend, 1)), "spread": f(e.spread), "showShadowBehindNode": Data([e.behind ? 1 : 0]), "color": f(c[0], c[1], c[2], c.count > 3 ? c[3] : 1)]).merging(some("Effect", settings(e))) { $1 }) }
  /// The effects of a layer, as large as they are drawn.
  private func drawnEffects(_ n: Node) throws -> Data? { let e = try merged(n)["effects"]; guard let e, n.insideInstance, n.isScaled else { return e }; return try grow(["effects": e], by: n.grown)["effects"] }
  /// A component copy may show the effects of its main component without having any of its own.
  func rawEffects(_ n: Node) throws -> [Data] { let l = try list(drawnEffects(n), "Effect"), shown = n.p.effects ?? []; return l.count == shown.count ? l : try shown.map(plain) }
  private func room(_ t: Int, _ l: [Effect]) throws { if !EffectChange.fits(t, l) { throw Refusal(message: EffectChange.most[t] == 1 ? "A layer can have one \((EffectChange.names[t] ?? "effect").lowercased())" : "A layer can have up to \(EffectChange.most[t]!) effects of the kind \((EffectChange.names[t] ?? "effect").lowercased())") } }
  func change(_ n: Node, _ e: EffectChange) throws {
    try measurable(n)
    var raw = try rawEffects(n); let shown = n.p.effects ?? []
    func set(_ i: Int, _ ch: [String: Data?]) throws { guard raw.indices.contains(i) else { throw Refusal(message: "That effect isn't there any more") }; raw[i] = try rewrite("Effect", raw[i], some("Effect", ch)) }
    switch e {
    case .insert(let i, let l): var all = shown
      for d in l { let t = try fields("Effect", d)["type"].map { try read($0) { try $0.varuint() } } ?? 0; try room(t, all); var x = Effect(); x.type = t; all.append(x) }; raw.insert(contentsOf: l, at: min(max(i, 0), raw.count))
    case .move(let l, let to): raw.shift(l, to: to)
    case .add(let t): try room(t, shown)
      if let x = Self.fresh(t) { guard knows("Effect", ["", "", "", "", "", "", "noiseSize", "noiseSize", "refractionRadius"][t]) else { throw Refusal(message: "This file is too old for that effect") }; raw.append(try plain(x)); break }
      var x = Effect(); x.type = t; if t < 2 { x.offset = CGPoint(x: 0, y: 4) }; x.radius = 4; x.color = [0, 0, 0, 0.25]     // 372 blurs in the public samples still carry the shadow that they were first: 4 down, black at 25%, and blur 4 where nobody changed it
      raw.append(try plain(x))
    case .remove(let i): guard raw.indices.contains(i) else { throw Refusal(message: "That effect isn't there any more") }; raw.remove(at: i)
    case .clear: raw = []
    case .kind(let i, let t): if shown.indices.contains(i), shown[i].type != t { try room(t, shown) }; var ch: [String: Data?] = ["type": u(t)]; if var x = Self.fresh(t) { if shown.indices.contains(i) { x.visible = shown[i].visible }; ch = ["radius": f(x.radius), "color": f(x.color[0], x.color[1], x.color[2], x.color[3]), "colorVar": nil, "authoredColor": nil, "blurOpType": nil].merging(settings(x)) { $1 }.merging(Self.effectLinks) { a, _ in a }; ch["type"] = u(t) }
      if !EffectChange.canBlend(t), shown.indices.contains(i), shown[i].blend > 1 { ch["blendMode"] = u(1) }
      try set(i, ch)
    case .blend(let i, let m): guard shown.indices.contains(i), EffectChange.canBlend(shown[i].type) else { throw Refusal(message: "Only shadows and noise can have a blend mode") }
      try set(i, ["blendMode": u(min(max(m, 1), 18))])
    case .bind(let i, let q, let g): guard shown.indices.contains(i) else { throw Refusal(message: "That effect isn't there any more") }; try set(i, bound(shown[i], q, g, n))
    case .set(let i, let s): guard shown.indices.contains(i) else { throw Refusal(message: "That effect isn't there any more") }; try set(i, fields(s, shown[i]))
    case .behind(let i, let v): try set(i, some("Effect", ["showShadowBehindNode": Data([v ? 1 : 0])]))
    case .visible(let i, let v): try set(i, ["visible": Data([v ? 1 : 0])])
    case .color(let i, let c): guard shown.indices.contains(i) else { throw Refusal(message: "That effect isn't there any more") }
      try set(i, ["color": f(c[0], c[1], c[2], c.count > 3 ? c[3] : shown[i].color[3]), "colorVar": nil, "authoredColor": nil])
    case .alpha(let i, let a): guard shown.indices.contains(i) else { throw Refusal(message: "That effect isn't there any more") }; let c = shown[i].color; try set(i, ["color": f(c[0], c[1], c[2], min(max(a, 0), 1)), "colorVar": nil, "authoredColor": nil])
    case .offset(let i, let x, let y): guard shown.indices.contains(i) else { throw Refusal(message: "That effect isn't there any more") }; let o = shown[i].offset
      var ch: [String: Data?] = ["offset": f(x ?? o.x, y ?? o.y)]; if x != nil { ch["xVar"] = .some(nil) }; if y != nil { ch["yVar"] = .some(nil) }; try set(i, ch)
    case .follow(let i, let g): guard shown.indices.contains(i) else { throw Refusal(message: "That effect isn't there any more") }; try set(i, tinted(shadow: shown[i], g, n))
    case .radius(let i, let r): try set(i, ["radius": f(max(r, 0)), "radiusVar": nil])
    case .spread(let i, let s): try set(i, ["spread": f(s), "spreadVar": nil]) }
    try put(n, some("NodeChange", ["effects": joined(raw), "styleIdForEffect": nil]))
    if !n.insideInstance { n.p.effects = cache[n.index]?.effects ?? [] }
  }

  // MARK: Gradients

  private func color(_ c: [CGFloat]) -> [CGFloat] { [c[0], c[1], c[2], c.count > 3 ? c[3] : 1] }
  /// The fields of a paint that hold its stops. Colours that did not change keep their link to a variable.
  private func stops(_ new: [([CGFloat], CGFloat)], _ raw: Data) throws -> [String: Data?] {
    let have = try parts("Paint", raw); var ch: [String: Data?] = ["stops": u(new.count) + new.reduce(into: Data()) { let c = color($1.0); $0.append(f(c[0], c[1], c[2], c[3], $1.1)) }, "stopsVar": nil, "authoredStops": nil, "gradientVar": nil]
    var old = try list(have.first { $0.name == "stopsVar" }?.value, "ColorStopVar").map { d -> (Data, Data?, Bool) in
      let p = try parts("ColorStopVar", d); return (d, p.first { $0.name == "color" }?.value, try p.first { $0.name == "colorVar" }.map { v in try v.value.withUnsafeBytes { raw in var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: raw.count); return try alias(&r).color == nil } } ?? false) }
    guard old.contains(where: \.2) else { return ch }
    ch["stopsVar"] = joined(try new.map { s in let c = color(s.0), key = f(c[0], c[1], c[2], c[3])
      guard let k = old.firstIndex(where: { $0.1 == key }) else { return try rewrite("ColorStopVar", Data([0]), ["color": key, "position": f(s.1)]) }
      return try rewrite("ColorStopVar", old.remove(at: k).0, ["position": f(s.1)]) })
    return ch
  }
  /// What a change to the kind, the stops or the direction of a paint writes. `shown` is the paint as it looks now.
  func gradient(_ raw: Data, _ shown: Paint, _ c: PaintChange) throws -> [String: Data?] {
    switch c {
    case .stops(_, let s): guard s.count > 1 else { throw Refusal(message: "A gradient needs at least two colors") }; return try stops(s, raw)
    case .transform(_, let t): return ["transform": matrix(t)]
    case .kind(_, let t):
      guard t != shown.type else { return [:] }
      // What only a picture or a repeated layer has.
      let other = Dictionary(uniqueKeysWithValues: ["image", "imageThumbnail", "animatedImage", "animationFrame", "imageScaleMode", "imageShouldColorManage", "rotation", "scale", "filterColorAdjust", "paintFilter", "originalImageWidth", "originalImageHeight", "imageVar", "thumbHashBase64", "thumbHash", "altText", "video", "videoFillPlayback", "sourceNodeId", "spacing", "patternSpacing", "patternTileType", "verticalAlignment", "horizontalAlignment"].map { ($0, nil as Data?) })
      if t == 0 { let c = color(shown.stops.first?.0 ?? [0.85, 0.85, 0.85, 1]); return ["type": u(0), "color": f(c[0], c[1], c[2], 1), "stops": nil, "stopsVar": nil, "authoredStops": nil, "gradientVar": nil, "transform": nil, "interpolationColorSpace": nil, "interpolationHueMethod": nil].merging(shown.type > 4 ? other : [:]) { $1 } }
      if (1...4).contains(shown.type) { return ["type": u(t)] }
      let a = [shown.color[0], shown.color[1], shown.color[2], 1]
      // From the top down, as real files have it.
      var ch = try stops([(a, 0), ([a[0], a[1], a[2], 0], 1)], raw); ch["type"] = u(t); ch["transform"] = matrix(CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 1)); ch["color"] = .some(nil); ch["colorVar"] = .some(nil); ch["authoredColor"] = .some(nil); return shown.type > 4 ? ch.merging(other) { a, _ in a } : ch
    default: return [:] }
  }
}

/// Where a gradient's handles are, in parts of the layer's own box, and back.
public struct GradientLine: Equatable {
  /// Start, end and the side of the start. Radial, angular and diamond gradients start at their middle.
  public var from: CGPoint, to: CGPoint, side: CGPoint
  public init(_ p: Paint) {
    let t = p.transform.inverted()
    if p.type == 1 { from = CGPoint(x: 0, y: 0.5).applying(t); to = CGPoint(x: 1, y: 0.5).applying(t); side = CGPoint(x: 0, y: 1).applying(t) }
    else { from = CGPoint(x: 0.5, y: 0.5).applying(t); to = CGPoint(x: 1, y: 0.5).applying(t); side = CGPoint(x: 0.5, y: 1).applying(t) }
  }
  /// Moves the end and turns the side with it. `size` keeps the turn square on screen; `ratio` is how long the side is next to the line.
  public mutating func turn(_ size: CGSize, from a: CGPoint? = nil, to b: CGPoint? = nil) {
    let w = max(size.width, 0.001), h = max(size.height, 0.001), old = CGPoint(x: (to.x - from.x) * w, y: (to.y - from.y) * h), s = CGPoint(x: (side.x - from.x) * w, y: (side.y - from.y) * h)
    let l = max(hypot(old.x, old.y), 0.001), ratio = max(hypot(s.x, s.y) / l, 0.001), flip: CGFloat = old.x * s.y - old.y * s.x < 0 ? -1 : 1
    if let a { from = a }; if let b { to = b }
    let d = CGPoint(x: (to.x - from.x) * w, y: (to.y - from.y) * h); side = CGPoint(x: from.x - d.y * ratio * flip / w, y: from.y + d.x * ratio * flip / h)
  }
  /// The transform a paint of this type stores, or nil when the handles lie on one line.
  public func transform(_ type: Int) -> CGAffineTransform? {
    let k: CGFloat = type == 1 ? 1 : 0.5, o = CGPoint(x: type == 1 ? 0 : 0.5, y: 0.5)
    let ax = (to.x - from.x) / k, ay = (to.y - from.y) / k, bx = (side.x - from.x) / 0.5, by = (side.y - from.y) / 0.5
    let m = CGAffineTransform(a: ax, b: ay, c: bx, d: by, tx: from.x - ax * o.x - bx * o.y, ty: from.y - ay * o.x - by * o.y)
    return abs(m.a * m.d - m.b * m.c) > 1e-7 ? m.inverted() : nil
  }
}
extension Paint {
  public var isGradient: Bool { (1...4).contains(type) }
  /// The colour at a place along the stops.
  public func color(at x: CGFloat) -> [CGFloat] {
    let s = stops.sorted { $0.1 < $1.1 }; guard let i = s.firstIndex(where: { $0.1 >= x }) else { return s.last?.0 ?? [0, 0, 0, 1] }; guard i > 0 else { return s[0].0 }
    let a = s[i - 1], b = s[i], k = b.1 > a.1 ? (x - a.1) / (b.1 - a.1) : 0; return (0..<4).map { a.0[$0] + (b.0[$0] - a.0[$0]) * k }
  }
}
