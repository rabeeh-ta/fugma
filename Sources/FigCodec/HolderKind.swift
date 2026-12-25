import Foundation
import CoreGraphics

/// What holds other layers: a frame, a section or a group. One can be turned into another where it is.
/// "Create a section for your frame, or convert the frame to a section": https://help.figma.com/hc/en-us/articles/360041539473
public enum HolderKind: Int, CaseIterable, Sendable { case frame, section, group; public var title: String { ["Frame", "Section", "Group"][rawValue] } }

extension Scene {
  /// Which of the three a layer is, or nil for anything else, and for what can't change: parts of a copy and sets of variants.
  public func holder(kind n: Node) -> HolderKind? { n.insideInstance ? nil : n.p.type == "SECTION" ? .section : n.p.type != "FRAME" || isVariantSet(n) ? nil : n.isGroup ? .group : .frame }
  /// Why a layer can't become that, or nil when it can.
  public func obstacle(turning n: Node, into k: HolderKind) -> Refusal? {
    guard let now = holder(kind: n) else { return Refusal(message: "Only frames, sections and groups can be turned into each other") }; guard now != k else { return nil }
    if n.isSlot { return Refusal(message: "This is a slot, so it stays a frame") }
    switch k {
    case .section:
      guard ["CANVAS", "SECTION"].contains(n.parent?.p.type ?? "") else { return Refusal(message: "A section goes on the page, not inside a frame") }
      let t = n.p.transform ?? .identity; if abs(t.b) > 1e-4 || abs(t.c) > 1e-4 || t.a < 0 || t.d < 0 { return Refusal(message: "A section can't be turned or flipped") }
    case .group: if !n.children.contains(where: { $0.p.size != nil }) { return Refusal(message: "A group needs something in it") }; if now == .section, n.children.contains(where: { $0.p.type == "SECTION" }) { return .sections }
    case .frame: if now == .section, n.children.contains(where: { $0.p.type == "SECTION" }) { return .sections } }
    return nil }
  /// Turns layers into frames, sections or groups. The record keeps its id, so links to the layer stay good, and what is in it stays where it is.
  /// What the new kind can't have goes: a section has no opacity, effects, auto layout or interactions, a group no fill, stroke, corners or size of its own.
  public func turn(_ l: [Node], into k: HolderKind) throws -> Step {
    let l = tops(l).filter { holder(kind: $0) != k }; guard !l.isEmpty else { return Step() }; var no: Refusal?; let can = l.filter { n in if let r = obstacle(turning: n, into: k) { no = no ?? r; return false }; return true }
    guard !can.isEmpty else { throw no! }
    return try recorded { for n in can {
      let now = holder(kind: n)!; if k != .frame, (n.p.stack ?? 0) != 0 { _ = try change([(n, [.flow(.direction(0))])]) }
      // A group can't stretch in what holds it. It keeps the size it has.
      if k == .group { let wide = (0...1).filter { n.fills($0) }; if !wide.isEmpty { _ = try change([(n, wide.map { .flow(.size($0, .fixed)) })]) } }
      // Whether it is shown is the one thing variables may go on deciding, and the opacity of a group or frame.
      let stay: Set<Int> = k == .section ? [10] : k == .group ? [10, 31] : now == .group ? Set(bindings(n).keys) : [10, 31], gone = bindings(n).keys.filter { !stay.contains($0) }; if !gone.isEmpty { _ = try bind([n], gone.sorted(), to: nil) }
      _ = try step { s in let up = n.parent; watch([n] + (up.map { [$0] } ?? []), s); try recast(n, now, k, s); if k == .group { s.hug(n) }; try refit([n] + (up.map { [$0] } ?? []), s) } } } }

  private func recast(_ n: Node, _ now: HolderKind, _ k: HolderKind, _ s: Step) throws {
    note(n, s); if let p = n.parent { note(list: p, s) }; var ch: [String: Data?] = [:]; func drop(_ l: [String]) { for f in l { ch.updateValue(nil, forKey: f) } }
    let corners = ["TopLeft", "TopRight", "BottomLeft", "BottomRight"].map { "rectangle\($0)CornerRadius" } + ["cornerRadius", "rectangleCornerRadiiIndependent", "cornerSmoothing"], lines = ["Top", "Right", "Bottom", "Left"].map { "border\($0)Weight" } + ["borderStrokeWeightsIndependent", "dashPattern", "strokeCap", "strokeBrushGuid", "strokeSeed"]
    let placed = ["horizontalConstraint", "verticalConstraint"], room = ["layoutGrids", "styleIdForGrid", "inheritGridStyleID", "guides", "minSize", "maxSize", "scrollDirection", "bordersTakeSpace"], shapes = ["fillGeometry", "strokeGeometry"]
    let type = try typeID(k == .section ? "SECTION" : "FRAME"); if type != heads[n.index].type { ch["type"] = encoded(type) }
    switch k {
    case .group:
      drop(["fillPaints", "strokePaints", "styleIdForFill", "styleIdForStrokeFill", "prototypeStartingPoint", "sectionContentsHidden", "sectionStatusInfo", "stackPrimarySizing", "backgroundColor", "backgroundOpacity", "backgroundEnabled"] + corners + lines + placed + room + shapes)
      ch["strokeWeight"] = encoded(1.0 as CGFloat); ch["strokeAlign"] = Data([1]); ch["strokeJoin"] = Data([0]); ch["frameMaskDisabled"] = Data([0]); ch["resizeToFit"] = Data([1])
    case .frame:
      // It never cut anything off, and doesn't start to.
      drop(["resizeToFit", "sectionContentsHidden"]); ch["frameMaskDisabled"] = Data([1]); if now == .section { drop(["stackPrimarySizing"]) }
    case .section:
      drop(["resizeToFit", "opacity", "blendMode", "effects", "styleIdForEffect", "mask", "maskType", "maskIsOutline", "prototypeInteractions", "prototypeStartingPoint", "scrollBehavior", "cornerSmoothing"] + placed + room); ch["opacity"] = encoded(1.0 as CGFloat); ch["frameMaskDisabled"] = Data([1]); ch["stackPrimarySizing"] = encoded(0)
      // One that shows nothing of its own gets the look of a new section.
      if !(n.p.fills ?? []).contains(where: { $0.visible && $0.opacity > 0 }) { drop(["styleIdForFill", "styleIdForStrokeFill"] + corners + lines); for (f, d) in try sectionLook() { ch[f] = .some(d) } } }
    try patch(n.index, ch.filter { knows("NodeChange", $0.key) }); setHeadType(n.index, type); reload(n) }
}
extension Refusal { static let sections = Refusal(message: "There is a section in this one, and sections only go on the page or in a section") }
