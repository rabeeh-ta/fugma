import CoreGraphics
import Foundation

/// A prototype that is laid out for the window it plays in, by the constraints and the auto layout of the design, instead of being shown larger or smaller.
/// https://help.figma.com/hc/en-us/articles/360040318013 (Responsive)
extension Stage {
  /// As wide as the window and as high. What doesn't fit then makes the screen higher, and it scrolls. A side that is as large as its contents stays that.
  func fit(rest: (() -> Bool)? = nil) {
    guard let room, room.width > 1, room.height > 1 else { return }; let n = screen
    func size(_ to: CGSize) { guard let z = n.p.size, abs(z.width - to.width) + abs(z.height - to.height) > 0.02 else { return }; n.p.sizeWas = z; n.p.size = to; n.p.moved = true; n.p.fillGeo = nil; n.p.strokeGeo = nil; n.cachedExtent = nil; scene.modes.settle(n, played: true, rest: rest); n.dirty() }
    guard let z = n.p.size else { return }; let wide = n.hugs(0) ? z.width : room.width; size(CGSize(width: wide, height: n.hugs(1) ? z.height : room.height)); guard !n.hugs(1), let now = n.p.size else { return }
    let end = n.children.filter { $0.p.visible != false }.reduce(0) { max($0, CGRect(origin: .zero, size: $1.p.size ?? .zero).applying($1.p.transform ?? .identity).maxY) } + (n.arranges ? n.p.flow?.pads[3] ?? 0 : 0)
    if end > now.height + 0.5 { size(CGSize(width: now.width, height: end)) } }
}
