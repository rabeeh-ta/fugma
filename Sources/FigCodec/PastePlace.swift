import CoreGraphics

/// Where copied layers land, after https://help.figma.com/hc/en-us/articles/4409078832791. All in the page's own units.
public enum PastePlace {
  /// The part of the page around what is in view that still counts as near: half as large again.
  public static func near(_ view: CGRect) -> CGRect { view.insetBy(dx: -view.width / 4, dy: -view.height / 4) }

  /// Whether a layer from `lo` to `hi` in something `home` wide has a place in something `to` wide. One that hung over the edge already may do so again.
  private static func fits(_ lo: CGFloat, _ hi: CGFloat, home: CGFloat, to: CGFloat) -> Bool { hi > 0 && lo < to && (hi <= to + 0.01 || hi > home && to >= home) }
  /// How far `box` moves from the frame `home` into the frame `f`. It keeps its distance from the left and from the top, each for itself, and stands in the middle where that isn't possible.
  public static func shift(_ box: CGRect, from home: CGRect?, into f: CGRect) -> CGPoint {
    let mid = CGPoint(x: (f.midX - box.midX).rounded(), y: (f.midY - box.midY).rounded()); guard let h = home else { return mid }
    return CGPoint(x: fits(box.minX - h.minX, box.maxX - h.minX, home: h.width, to: f.width) ? f.minX - h.minX : mid.x, y: fits(box.minY - h.minY, box.maxY - h.minY, home: h.height, to: f.height) ? f.minY - h.minY : mid.y) }

  /// The middle of the part of a frame that is in view, without leaving the frame where there is room.
  private static func seen(_ box: CGRect, _ f: CGRect, _ view: CGRect) -> CGPoint {
    let s = f.intersection(view); func one(_ mid: CGFloat, _ size: CGFloat, _ lo: CGFloat, _ hi: CGFloat) -> CGFloat { let a = mid - size / 2; return size > hi - lo ? a : min(max(a, lo), hi - size) }
    return CGPoint(x: (one(s.midX, box.width, f.minX, f.maxX) - box.minX).rounded(), y: (one(s.midY, box.height, f.minY, f.maxY) - box.minY).rounded()) }

  /// Into a frame. nil when that would be too far from what is in view: then the layers go on the page, see `onPage`.
  /// `chosen` says that the frame itself is selected, and not a layer in it. `still` keeps the place on the page, for a layer that lies in the frame already.
  public static func inFrame(_ box: CGRect, from home: CGRect?, into f: CGRect, view: CGRect, chosen: Bool, still: Bool = false) -> CGPoint? {
    var d = still ? .zero : shift(box, from: home, into: f)
    if chosen, f.width > view.width || f.height > view.height, f.intersects(view), !view.contains(box.offsetBy(dx: d.x, dy: d.y)) { d = seen(box, f, view) }
    return near(view).intersects(box.offsetBy(dx: d.x, dy: d.y)) ? d : nil }
  /// On the page: the same place when that is near, or else the middle of what is in view.
  public static func onPage(_ box: CGRect, view: CGRect) -> CGPoint { near(view).intersects(box) ? .zero : CGPoint(x: (view.midX - box.midX).rounded(), y: (view.midY - box.midY).rounded()) }
}

extension Sight {
  /// Where to look from after layers were pasted, or nil when nothing has to move. The view goes only as far as needed. It zooms out when they are larger than the view.
  public static func follow(_ r: CGRect, from o: CGPoint, zoom: CGFloat, room: CGSize) -> (origin: CGPoint, zoom: CGFloat)? {
    guard let s = of(r, from: o, zoom: zoom, room: room) else { return nil }; let v = CGRect(x: o.x, y: o.y, width: room.width / zoom, height: room.height / zoom); if s.zoom < zoom { return s }
    if v.contains(r) { return nil }; let gap = 40 / zoom     // nothing comes closer only because it is small
    func one(_ lo: CGFloat, _ hi: CGFloat, _ a: CGFloat, _ size: CGFloat) -> CGFloat { lo < a ? lo - gap : hi > a + size ? hi + gap - size : a }
    return (CGPoint(x: one(r.minX, r.maxX, v.minX, v.width), y: one(r.minY, r.maxY, v.minY, v.height)), zoom) }
}
