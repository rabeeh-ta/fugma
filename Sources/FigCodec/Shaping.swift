import Foundation
import CoreGraphics

/// Changes to a layer's outline and shape, and to its picture fills.
public enum LookChange {
  /// Keeps width and height in proportion.
  case locked(Bool)
  /// How gently corners go over into the sides, 0 to 1.
  case smoothing(CGFloat)
  /// Lengths of dashes and gaps. Empty for a solid line.
  case dash([CGFloat])
  /// 0 on the edge, 1 inside it, 2 outside it.
  case side(Int)
  /// How round each corner is: top left, top right, bottom right, bottom left. nil keeps a corner as it is.
  case corners([CGFloat?])
  /// The stroke's width on each side: top, right, bottom, left. nil keeps a side as it is.
  case sides([CGFloat?])
  /// The picture in one of the paints. One past the last paint adds a new one.
  case picture(PaintList, Int, PictureChange)
  /// Locked layers can't be picked or moved on the canvas.
  case pinned(Bool)
  /// How the layer mixes with what is behind it: 0 lets its contents mix by themselves, the others as in `Blend`.
  case blend(Int)
}

extension Node {
  /// Width and height that belong together, when this layer keeps its proportions.
  public var proportions: CGSize? {
    if let r = p.flow?.ratio, r.width > 0, r.height > 0 { return r }
    guard p.flow?.locked == true, let z = p.size, z.width > 0, z.height > 0 else { return nil }; return z }
  /// A text that is as large as its words. It can't keep its proportions, one with a set size can: https://developers.figma.com/docs/plugins/api/properties/nodes-targetaspectratio/
  public var sizesItself: Bool { p.type == "TEXT" && (p.flow?.autoSize ?? 0) != 0 }
  /// The frame around it holds this layer by its sides, so it can say what the layer follows.
  public var holdable: Bool { guard !insideInstance, let (q, top) = holder, ["FRAME", "SYMBOL"].contains(q.p.type ?? "") else { return false }; return !q.arranges || top.p.absolute == true }
  /// The frame that holds this layer, past any groups and combined shapes it is in, and the layer of that frame it is or is in.
  public var holder: (frame: Node, top: Node)? { var top = self; while let q = top.parent { if !q.isBundle { return (q, top) }; top = q }; return nil }
  /// The layers that are held: those in a group or a combined shape stand for it. Needs the engine.
  public var held: [Node] { isBundle ? children.flatMap(\.held) : [self] }
  /// What the layer follows when the frame around it changes size: 0 start, 1 middle, 2 end, 3 both sides, 4 in proportion.
  public func hold(_ d: Int) -> Int { let v = (d == 0 ? p.flow?.across : p.flow?.down) ?? 0; return v == 5 ? 0 : v == 6 ? 2 : v }
  /// Has four corners and sides that can differ.
  public var isSquare: Bool { isBox && !["ELLIPSE", "SECTION"].contains(p.type ?? "") }
  /// The stroke's width on each side: top, right, bottom, left.
  public var strokeSides: [CGFloat] { if p.sided == true, let s = p.sides { return s.map { $0.isNaN ? 0 : max($0, 0) } }; let w = p.strokeWeight ?? 1; return [w, w, w, w] }
  /// A line around this layer is worked out from its box, so it can be redrawn.
  public var isBox: Bool { Painter.boxes.contains(p.type ?? "") }
}

extension Scene {
  func change(_ n: Node, _ c: LookChange) throws {
    let bare: [String: Data?] = ["fillGeometry": nil, "strokeGeometry": nil]
    switch c {
    case .pinned(let on): if n.insideInstance { throw Refusal.instance }; try patch(n.index, lock(on, try own(n.index))); n.p.pinned = on
    case .blend(let v): let v = min(max(v, 0), 18); try put(n, ["blendMode": encoded(v)]); n.p.blend = v
    case .locked(let on):
      if n.insideInstance { throw Refusal.instance }; if on, n.sizesItself { throw Refusal(message: "A text that is as large as its words can’t keep its proportions") }; guard let z = n.p.size, z.width > 0, z.height > 0 else { throw Refusal(message: "This layer has no proportions to keep") }
      try write(flow: ["targetAspectRatio": on ? try rewrite("OptionalVector", Data([0]), ["value": encoded(z.width, z.height)]) : nil as Data?, "proportionsConstrained": nil as Data?], n)
    case .smoothing(let v):
      guard n.isBox, n.p.type != "ELLIPSE" else { throw Refusal(message: "This layer has no corners to smooth") }
      let v = min(max(v, 0), 1); try put(n, bare.merging(["cornerSmoothing": encoded(v)]) { $1 }); n.p.smoothing = Float(v); n.p.fillGeo = nil; n.p.strokeGeo = nil
    case .dash(let d):
      if n.p.type == "LINE" { if n.insideInstance { try measurable(n); return try change(lineInside: n, .dash(d)) }; return try change(n, LineChange.dash(d)) }
      guard n.isBox || n.isWords else { throw Refusal(message: "Only boxes, circles, lines and text can have dashes for now") }; try measurable(n)
      let d = d.map { max($0, 0) }, on = d.contains { $0 > 0 }
      // Inside a copy an empty pattern has to be spelled out, or the component's own would show.
      try put(n, bare.merging(["dashPattern": on ? encoded(list: d.map { encoded($0) }) : n.insideInstance || n.p.type == "INSTANCE" ? encoded(0) : nil as Data?]) { $1 }); n.p.dash = on ? d : nil; n.p.fillGeo = nil; n.p.strokeGeo = nil; try centre(n)
    case .side(let v):
      guard n.isBox || n.isWords else { throw Refusal(message: "The stroke of this shape can't be moved yet") }; if v != 0, n.p.centred { throw Refusal.centred }
      try put(n, bare.merging(["strokeAlign": encoded(min(max(v, 0), 2))]) { $1 }); n.p.strokeAlign = UInt8(min(max(v, 0), 2)); n.p.fillGeo = nil; n.p.strokeGeo = nil
    case .corners(let v):
      guard n.isSquare, v.count == 4 else { throw Refusal(message: "This layer has no corners to round one by one") }
      let was = n.p.radii ?? [0, 0, 0, 0], r = (0..<4).map { max(v[$0] ?? was[$0], 0) }; var ch = bare
      for (k, x) in zip(["TopLeft", "TopRight", "BottomRight", "BottomLeft"], r) { ch["rectangle\(k)CornerRadius"] = .some(encoded(x)) }; ch["rectangleCornerRadiiIndependent"] = .some(Data([1]))
      try put(n, ch); n.p.radii = r; n.p.fillGeo = nil; n.p.strokeGeo = nil
    case .sides(let v):
      guard n.isSquare, v.count == 4 else { throw Refusal(message: "This layer has no sides with strokes of their own") }
      let was = n.strokeSides, w = (0..<4).map { max(v[$0] ?? was[$0], 0) }; var ch = bare
      for (k, x) in zip(["Top", "Right", "Bottom", "Left"], w) { ch["border\(k)Weight"] = .some(encoded(x)) }; ch["borderStrokeWeightsIndependent"] = .some(Data([1]))
      try put(n, ch); n.p.sides = w; n.p.sided = true; n.p.fillGeo = nil; n.p.strokeGeo = nil
    case .picture(let list, let i, let what): try picture(n, list, i, what) }
  }

  /// The smallest width and height a layer takes. The format has layers that are exactly 0 wide or high, as lines are.
  /// Groups, combined shapes, and frames and instances whose layers scale with them stay a hair above it, or what is in them couldn't grow back.
  public static func thinnest(_ n: Node) -> CGFloat { n.isBundle || n.hasChildren && (n.p.stack ?? 0) == 0 && n.children.contains { $0.hold(0) == 4 || $0.hold(1) == 4 } ? 0.01 : 0 }
  /// The fields that lock a layer or let it go. Older files have only `locked`. Newer ones go by `lockMode`, so an old value there must not be left behind.
  func lock(_ on: Bool, _ f: [String: Data] = [:]) -> [String: Data?] {
    guard (try? fieldID("NodeChange", "lockMode")) != nil, on || f["lockMode"] != nil else { return ["locked": on ? Data([1]) : nil as Data?] }
    return ["locked": Data([on ? 1 : 0]), "lockMode": encoded(on ? 1 : 0)] }
  /// The size a layer takes when `z` is asked for: within its limits, and in proportion when it keeps its proportions.
  /// `loose`: only within its limits.
  public func allowed(_ n: Node, _ z: CGSize, loose: Bool = false) -> CGSize {
    let was = n.p.size ?? z, own = n.p.flow?.least ?? .zero, least = CGSize(width: max(own.width, Solver.floor(n, 0)), height: max(own.height, Solver.floor(n, 1))), most = n.p.flow?.most ?? .zero
    func top(_ v: CGFloat) -> CGFloat { v > 0 ? v : .infinity }
    guard !loose, !n.sizesItself, n.p.type != "LINE", let r = n.proportions else { return CGSize(width: max(min(z.width, top(most.width)), least.width), height: max(min(z.height, top(most.height)), least.height)) }
    // The side that changed more decides, unless both already fit together.
    let dx = abs(z.width / max(was.width, 0.01) - 1), dy = abs(z.height / max(was.height, 0.01) - 1)
    if max(dx, dy) < 1e-6 { return z }
    var w = dx >= dy ? z.width : z.height * r.width / r.height
    w = min(w, top(most.width), top(most.height) * r.width / r.height); w = max(w, least.width, least.height * r.width / r.height)
    return CGSize(width: w, height: w * r.height / r.width)
  }
}
