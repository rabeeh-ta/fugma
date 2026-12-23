import Foundation
import CoreGraphics

/// Settings only blur, noise and glass use, kept apart so ordinary shadows stay small.
public final class EffectExtra {
  /// Where a progressive blur starts and ends, as a part of the layer's box.
  public var progressive = false, from = CGPoint(x: 0.5, y: 0), to = CGPoint(x: 0.5, y: 1), startRadius: CGFloat = 0
  /// Noise: 0 many colours, 1 one colour, 2 two colours.
  public var noise = 1, grain = CGPoint(x: 1, y: 1), density: CGFloat = 0.5, opacity: CGFloat = 1, second: [CGFloat] = [1, 1, 1, 1]
}
extension Effect {
  /// How far outside the layer this effect can paint.
  var reach: CGFloat { type > 3 ? 0 : max(radius, extra?.startRadius ?? 0) * 2 + abs(offset.x) + abs(offset.y) + max(spread, 0) }
}
/// A line drawn under or through text.
public struct Decoration { public var rects: [CGRect] = [], style = 0 }

/// Contents repeated around the middle or along a line.
public struct Copies { var count = 1, radial = false, down = false, relative = false, step = CGPoint.zero, visible = true
  /// Where each copy after the first goes.
  func places(_ s: CGSize) -> [CGAffineTransform] {
    guard visible, count > 1, count < 1000 else { return [] }
    return (1..<count).map { i in
      if radial { return CGAffineTransform(translationX: s.width / 2, y: s.height / 2).rotated(by: 2 * .pi * CGFloat(i) / CGFloat(count)).translatedBy(x: -s.width / 2, y: -s.height / 2) }
      let k = relative ? CGPoint(x: step.x * s.width, y: step.y * s.height) : step
      return CGAffineTransform(translationX: down ? 0 : k.x * CGFloat(i), y: down ? k.y * CGFloat(i) : 0) } }
}

extension PropsData {
  /// Every length times `k`. Outlines of boxes are worked out again, other outlines remember the difference.
  mutating func enlarge(_ k: CGFloat) {
    if let s = size { size = CGSize(width: s.width * k, height: s.height * k) }
    if transform != nil { transform!.tx *= k; transform!.ty *= k }
    if let w = strokeWeight { strokeWeight = w * k }
    if let v = sides { sides = v.map { $0 * k } }
    if let v = radii { radii = v.map { $0 * k } }
    if let v = dash { dash = v.map { $0 * k } }
    if let v = fontSize { fontSize = v * k }
    if let v = gap { gap = v * k }
    if let v = flow { flow = v.enlarged(k) }
    if let v = effects { effects = v.map { var e = $0; e.radius *= k; e.spread *= k; e.offset = CGPoint(x: e.offset.x * k, y: e.offset.y * k); return e } }
    if let v = glyphs { glyphs = v.map { var g = $0; g.size *= k; g.position = CGPoint(x: g.position.x * k, y: g.position.y * k); return g } }
    if let v = decorations, !v.isEmpty { decorations = v.map { var d = $0; d.rects = d.rects.map { $0.applying(CGAffineTransform(scaleX: k, y: k)) }; return d } }
    if fillGeo != nil || strokeGeo != nil { if let t = type, Painter.boxes.contains(t) { fillGeo = nil; strokeGeo = nil } else { geoScale = (geoScale ?? 1) * k } }
  }
}

extension Scene {
  /// Which property of the component sets which field of a layer. Newer files keep this here instead of in componentPropRefs.
  func links(_ r: inout Reader) throws -> [PropRef] {
    var out: [PropRef] = []
    try each(.VariableDataMap, &r) { f, r in if f == .entries { _ = try r.list { r in
      var c = PropRef(), found = false
      try self.each(.VariableDataMapEntry, &r) { f, r in switch f {
        case .variableField: let v = try r.varuint(); c.field = v == 10 ? "VISIBLE" : v == 11 ? "TEXT_DATA" : v == 37 ? "OVERRIDDEN_SYMBOL_ID" : v == 40 ? "SLOT_CONTENT_ID" : ""
        case .variableData: try self.each(.VariableData, &r) { f, r in if f == .value { try self.each(.VariableAnyValue, &r) { f, r in if f == .propRefValue {
          try self.each(.PropRefValue, &r) { f, r in if f == .defId { c.def = try r.guid(); found = true } } } } } }
        default: break } }
      if found, !c.field.isEmpty { out.append(c) } } } }
    return out
  }
  func copies(_ r: inout Reader) throws -> [Copies]? {
    let all: [Copies] = try r.list { r in
      var c = Copies(), kind = 0
      try self.each(.TransformModifier, &r) { f, r in switch f {
        case .type: kind = try r.varuint(); case .offset: c.step = try r.point(); case .visible: c.visible = try r.bool(); case .count: c.count = try r.varuint()
        case .repeatType: c.radial = try r.varuint() == 1; case .axis: c.down = try r.varuint() == 1; case .unitType: c.relative = try r.varuint() == 1; default: break } }
      _ = kind; return c }
    return all.isEmpty ? nil : all
  }
  func extra(_ f: F, _ r: inout Reader, _ e: inout Effect) throws {
    func more() -> EffectExtra { if let x = e.extra { return x }; let x = EffectExtra(); e.extra = x; return x }
    switch f {
    case .blurOpType: if try r.varuint() == 1 { more().progressive = true }
    case .startOffset: more().from = try r.point()
    case .endOffset: more().to = try r.point()
    case .startRadius: more().startRadius = try r.float()
    case .noiseType: more().noise = try r.varuint()
    case .noiseSize: more().grain = try r.point()
    case .density: more().density = try r.float()
    case .opacity: more().opacity = try r.float()
    case .secondaryColor: more().second = try r.color()
    default: break }
  }
  /// Image adjustments in a fixed order. nil when none is set.
  func adjustments(_ r: inout Reader) throws -> [Float]? {
    var v = [Float](repeating: 0, count: 10)
    try each(.PaintFilterMessage, &r) { f, r in
      if f.rawValue >= F.tint.rawValue, f.rawValue <= F.brightness.rawValue { v[Int(f.rawValue - F.tint.rawValue)] = Float(try r.float()) } }
    return v.contains { $0 != 0 } ? v : nil
  }
  func arc(_ r: inout Reader) throws -> [CGFloat]? {
    var a: [CGFloat] = [0, 2 * .pi, 0]
    try each(.ArcData, &r) { f, r in switch f { case .startingAngle: a[0] = try r.float(); case .endingAngle: a[1] = try r.float(); case .innerRadius: a[2] = try r.float(); default: break } }
    return a[2] == 0 && abs(abs(a[1] - a[0]) - 2 * .pi) < 1e-4 ? [] : a
  }
  func decorations(_ r: inout Reader) throws -> [Decoration] { try r.list { r in
    var d = Decoration()
    try self.each(.Decoration, &r) { f, r in switch f {
      case .rects: d.rects = try r.list { CGRect(x: try $0.float(), y: try $0.float(), width: try $0.float(), height: try $0.float()) }
      case .styleID: d.style = try r.varuint(); default: break } }
    return d } }
}
