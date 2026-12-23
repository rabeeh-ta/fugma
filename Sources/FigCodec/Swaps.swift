import Foundation
import CoreGraphics

extension Scene {
  /// A copy inside a component also stores the look of the component it showed there. Where a copy further out shows another component instead,
  /// that look is out of date, so the new component's own look counts, except for what the copies further out set themselves.
  func forget(_ was: GUID, of i: Int, _ p: inout Props, _ scopes: [Scope]) throws {
    let own = try load(i); guard own.swapped != p.swapped, let k = byGUID[was] else { return }
    let old = try load(k); var set = Props()
    for s in scopes.reversed() { if let o = s.over[s.path] { set.merge(o) } }; for s in scopes.reversed() { if let d = s.derived[s.path] { set.merge(d) } }
    if set.fills == nil, set.fillStyle == nil { p.fills = nil; p.fillStyle = nil }
    if set.strokes == nil, set.strokeStyle == nil { p.strokes = nil; p.strokeStyle = nil }
    if set.effects == nil { p.effects = nil }
    if set.radii == nil { p.radii = nil }
    if set.fillGeo == nil { p.fillGeo = nil }
    if set.strokeGeo == nil { p.strokeGeo = nil }
    // Values that differ from the old component's were chosen here and stay.
    func drop<T: Equatable>(_ f: WritableKeyPath<PropsData, T?>) { if set[dynamicMember: f] == nil, own[dynamicMember: f] == old[dynamicMember: f] { p[dynamicMember: f] = nil } }
    drop(\.strokeWeight); drop(\.sides); drop(\.sided); drop(\.strokeAlign); drop(\.dash); drop(\.smoothing); drop(\.noClip); drop(\.blend)
  }
}
