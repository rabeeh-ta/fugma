import AppKit
import FigCodec

/// Where each page was left, so coming back to it shows the same part of it. For the last pages also the squares that were in view:
/// they are there in the first frame, and are drawn again underneath in case something they show has changed.
final class Places {
  private struct Place { let origin: CGPoint, zoom: CGFloat, stamp: Date?; weak var engine: Engine?; var tiles: Canvas.Kept?, revision = 0, look: [GUID: GUID] = [:], turn = 0 }
  /// By the page's place in the file, which stays when pages are moved, renamed or deleted.
  private var all: [Int: Place] = [:], turn = 0
  /// The way back to views that were left with a jump.
  var trail = ViewTrail()
  /// The most the squares may take together, in bytes. A window full is about 50 MB.
  static let most = 100 << 20
  /// Tests compare with how it was before.
  static var on = true

  /// Call before the canvas lets go of its page. The same page read again gets no squares: a layer may be gone from it.
  func leave(_ e: Editor, _ s: Session, to next: Int) {
    let c = e.canvas; guard Self.on, let p = c.page, let g = e.engine, s.engine === g, c.only == nil, e.browser.showing == nil, c.bounds.width > 10 else { return }
    turn += 1; var q = Place(origin: c.origin, zoom: c.zoom, stamp: s.stamp, engine: g, turn: turn)
    if p.index != next, e.complete, c.idle { q.tiles = c.keep(); q.revision = e.revision; q.look = g.scene.modes.look }
    all[p.index] = q
    var left = Self.most
    for (k, v) in all.sorted(by: { $0.value.turn > $1.value.turn }) { guard let t = v.tiles else { continue }; left -= t.bytes; if left < 0 { all[k]!.tiles = nil } }
  }
  /// Puts the canvas where it was on this page. False if the page has not been seen yet.
  func come(_ e: Editor, _ s: Session, _ page: Int) -> Bool {
    guard Self.on, let q = all[page], let g = e.engine, q.engine === g || q.stamp != nil && q.stamp == s.stamp else { return false }
    let c = e.canvas; c.origin = q.origin; c.zoom = q.zoom
    // Never something that is no longer true: after an edit or in other modes the page is drawn first.
    if let t = q.tiles, q.engine === g, q.revision == e.revision, q.look == g.scene.modes.look { c.show(preview: nil); c.restore(t); c.arrange() }
    all[page]!.tiles = nil; return true
  }
  /// Lets go of the squares, not of the places.
  func lighten() { for k in all.keys { all[k]!.tiles = nil } }
}
extension Canvas.Kept {
  var bytes: Int { tiles.values.reduce(0) { $0 + (($1 as? IOSurface)?.allocationSize ?? Int(tile * tile) * 4) } }
}
