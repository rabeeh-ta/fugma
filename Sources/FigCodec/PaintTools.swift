import Foundation
import CoreGraphics

/// The colours along a gradient, and what can be done with them. A stop is a colour with its opacity and its place, 0...1.
public enum Stops {
  public typealias Stop = ([CGFloat], CGFloat)
  static func full(_ c: [CGFloat]) -> [CGFloat] { [c[0], c[1], c[2], c.count > 3 ? c[3] : 1] }
  /// In order along the line, and where the one at `k` went. Stops at the same place keep their order.
  public static func ordered(_ l: [Stop], _ k: Int = 0) -> (stops: [Stop], at: Int) {
    let o = l.indices.sorted { (l[$0].1, $0) < (l[$1].1, $1) }; return (o.map { l[$0] }, o.firstIndex(of: k) ?? 0) }
  /// A new stop that changes nothing yet: it gets the colour already there. Without a place it goes into the widest gap.
  public static func adding(_ l: [Stop], at place: CGFloat? = nil) -> (stops: [Stop], at: Int) {
    let s = ordered(l).stops; var x = place ?? 0.5
    if place == nil, s.count > 1 { let i = (1..<s.count).max { s[$0].1 - s[$0 - 1].1 < s[$1].1 - s[$1 - 1].1 }!; x = (s[i].1 + s[i - 1].1) / 2 }
    x = min(max(x, 0), 1); var p = Paint(); p.stops = s; return ordered(s + [(full(p.color(at: x)), x)], s.count) }
  /// nil when only two are left, which a gradient needs.
  public static func removing(_ l: [Stop], _ k: Int) -> (stops: [Stop], at: Int)? { guard l.count > 2, l.indices.contains(k) else { return nil }; var s = l; s.remove(at: k); return (s, max(0, min(k, s.count) - 1)) }
  public static func moving(_ l: [Stop], _ k: Int, to x: CGFloat) -> (stops: [Stop], at: Int) { guard l.indices.contains(k) else { return (l, 0) }; var s = l; s[k].1 = min(max(x, 0), 1); return ordered(s, k) }
  public static func colouring(_ l: [Stop], _ k: Int, _ c: [CGFloat]) -> [Stop] { guard l.indices.contains(k) else { return l }; var s = l; s[k].0 = c.count > 3 ? c : Array(c.prefix(3)) + [l[k].0.count > 3 ? l[k].0[3] : 1]; return s }
  /// The other way round, with the chosen one still chosen.
  public static func flipped(_ l: [Stop], _ k: Int = 0) -> (stops: [Stop], at: Int) { (l.reversed().map { ($0.0, 1 - $0.1) }, max(l.count - 1 - k, 0)) }
  /// The same colors, as far apart from each other. A double click on one does that: Little Big Updates, August 2022.
  public static func even(_ l: [Stop]) -> [Stop] { let s = ordered(l).stops; return s.enumerated().map { ($0.element.0, s.count < 2 ? $0.element.1 : CGFloat($0.offset) / CGFloat(s.count - 1)) } }
  /// A quarter turn about the middle of the layer, in the layer's own box.
  public static func turned(_ t: CGAffineTransform) -> CGAffineTransform { CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 1).concatenating(t) }
}

/// How a paint mixes with what is under it.
public enum Blend {
  /// In groups, as menus show them, with the number the file has for each.
  public static let groups: [[(id: Int, name: String)]] = [[(1, "Normal")], [(2, "Darken"), (3, "Multiply"), (4, "Plus darker"), (5, "Color burn")], [(6, "Lighten"), (7, "Screen"), (8, "Plus lighter"), (9, "Color dodge")],
    [(10, "Overlay"), (11, "Soft light"), (12, "Hard light")], [(13, "Difference"), (14, "Exclusion")], [(15, "Hue"), (16, "Saturation"), (17, "Color"), (18, "Luminosity")]]
  public static func name(_ i: Int) -> String { groups.joined().first { $0.id == i }?.name ?? "Normal" }
}

public enum PatternChange {
  /// The layer that is repeated.
  case source(GUID)
  /// 0 in rows and columns, 1 every other row moved, 2 every other column moved.
  case kind(Int), scale(CGFloat)
  /// Space between copies, as a part of the size of one.
  case gap(x: CGFloat?, y: CGFloat?)
  /// 0 from the start, 1 around the middle, 2 up to the end.
  case across(Int), down(Int)
}
extension Scene {
  /// Why a layer can't be filled with copies of another. nil when it can.
  public func obstacle(pattern g: GUID, in n: Node) -> Refusal? {
    guard byGUID[g] != nil else { return Refusal(message: "That layer isn't there any more") }
    var k: Node? = n; while let q = k { if guid(of: q.index) == g { return Refusal(message: "A layer can't be filled with itself or with a frame it is in") }; k = q.parent }
    return knows("Paint", "sourceNodeId") && knows("Paint", "patternSpacing") ? nil : Refusal(message: "This file is too old for patterns") }
  /// The fields of a paint that a change to its pattern writes.
  func woven(_ shown: Paint, _ c: PatternChange, _ n: Node) throws -> [String: Data?] {
    func turn(_ i: Int) -> Data { encoded(min(max(i, 0), 2)) }
    if case .source(let g) = c {
      if let no = obstacle(pattern: g, in: n) { throw no }
      if shown.type == 8 { return ["sourceNodeId": encoded(guid: g)] }
      return ["type": encoded(8), "sourceNodeId": encoded(guid: g), "scale": encoded(1 as CGFloat), "patternSpacing": encoded(0 as CGFloat, 0 as CGFloat), "patternTileType": encoded(0), "horizontalAlignment": encoded(0), "verticalAlignment": encoded(0),
        "color": nil, "colorVar": nil, "authoredColor": nil, "stops": nil, "stopsVar": nil, "authoredStops": nil, "gradientVar": nil, "transform": nil, "image": nil, "imageThumbnail": nil, "imageScaleMode": nil, "imageShouldColorManage": nil, "rotation": nil, "originalImageWidth": nil, "originalImageHeight": nil, "paintFilter": nil, "filterColorAdjust": nil, "thumbHash": nil, "altText": nil] }
    guard shown.type == 8, let p = shown.pattern else { throw Refusal(message: "That pattern isn't there any more") }
    switch c {
    case .kind(let v): return ["patternTileType": turn(v)]
    case .scale(let v): return ["scale": encoded(min(max(v, 0.01), 100))]
    case .gap(let x, let y): return ["patternSpacing": encoded(min(max(x ?? p.gap.x, -0.95), 100), min(max(y ?? p.gap.y, -0.95), 100))]
    case .across(let v): return ["horizontalAlignment": turn(v)]
    case .down(let v): return ["verticalAlignment": turn(v)]
    case .source: return [:] } }
}
