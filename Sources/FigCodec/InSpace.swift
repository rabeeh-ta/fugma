import Foundation
import CoreGraphics

/// Settings that turn a layer in space, or let a frame look at its layers from a distance. They are only told here. In which unit a file keeps the angles isn't known, so nothing is drawn turned, and nothing is written: the fields go back as they came.
public struct InSpace: Equatable, Sendable {
  /// The layer is turned or moved in depth. `shown` is false when the settings are kept but switched off.
  public var turned = false, shown = true
  /// The frame has a perspective, and whether it is switched on.
  public var perspective = false, looks = true
  /// The layers in this frame share one space.
  public var keeps = false
  public var isEmpty: Bool { !turned && !perspective && !keeps }
  public init() {}
}
extension Scene {
  /// What a layer has of this, also what a copy takes from its component.
  public func inSpace(_ n: Node) -> InSpace {
    var o = InSpace(); guard knows("NodeChange", "transform3d"), let f = try? merged(n, drawn: false) else { return o }
    func flag(_ d: Data?, _ usual: Bool) -> Bool { d.map { $0 != Data([0]) } ?? usual }
    if let d = f["transform3d"], let t = try? fields("Transform3d", d), let k = t["type"], let v = try? read(k, { try $0.varuint() }) { o.turned = v != 0; o.shown = flag(t["visible"], true) }
    if let d = f["scene3d"], let t = try? fields("Scene3d", d) { let far = t["perspective"].flatMap { try? read($0) { try $0.float() } } ?? -1; o.perspective = far >= 0; o.looks = flag(t["visible"], true); o.keeps = flag(t["preserve3d"], false) }
    return o }

  /// For tests: gives a layer such settings, put together from the schema.
  public func inSpaceForTests(_ n: Node, turned: Bool = false, shown: Bool = true, far: CGFloat? = nil, keeps: Bool = false) throws -> Step {
    func word(_ type: String, _ name: String) throws -> Data { guard let d = doc.schema.index[type], let f = doc.schema.defs[d].fields.first(where: { $0.name == name }) else { throw FigError.badSchema(name) }; return encoded(f.id) }
    let on = Data([1]), off = Data([0]), none = Data([0]); var ch: [String: Data?] = [:]
    if turned { let v = try rewrite("FixedOrderTransform3d", none, ["translateZ": encoded(CGFloat(40)), "rotateX": encoded(0.5), "rotateY": encoded(0.75), "rotateZ": encoded(0.25)])
      ch["transform3d"] = try rewrite("Transform3d", none, ["type": word("TransformSchemaType", "FIXED_ORDER"), "value": rewrite("TransformSchemaValue", none, ["fixedOrderTransform3d": v]), "backfaceHidden": on, "visible": shown ? on : off])
      let half = try encoded(CGFloat(50)) + word("NumberUnits", "PERCENT"); ch["transformOrigin"] = try rewrite("TransformOrigin", none, ["x": half, "y": half]) }
    if far != nil || keeps { ch["scene3d"] = try rewrite("Scene3d", none, ["perspective": encoded(far ?? -1), "preserve3d": keeps ? on : off, "visible": on]) }
    return try step { s in note(n, s); try patch(n.index, ch) } }
  /// The three fields as they stand in the file.
  public func spaceForTests(_ n: Node) -> [Data] { let f = (try? merged(n, drawn: false)) ?? [:]; return ["transform3d", "transformOrigin", "scene3d"].map { f[$0] ?? Data() } }
}
