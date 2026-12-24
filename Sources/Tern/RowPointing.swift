import AppKit
import FigCodec

/// Which row of the layer list the pointer is on. One answer for the whole list, always worked out from where the pointer is,
/// so rows that are made again, moved or used for another layer can't stay lit.
final class RowPointing: NSObject {
  private weak var list: LayerList?; private weak var row: LayerRow?; private weak var layer: Node?
  private var area: NSTrackingArea?, due = false, canvasToo = false, watched: [NSObjectProtocol] = []
  /// Told which layer it is, or nil once the pointer left, so the canvas can outline it.
  var onAim: (_ new: Node?, _ old: Node?) -> Void = { _, _ in }, onCanvas: () -> Void = {}
  init(_ l: LayerList) { list = l; super.init() }
  deinit { watched.forEach(NotificationCenter.default.removeObserver) }
  func track() {
    guard let list else { return }
    if area == nil { let a = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self); area = a; list.addTrackingArea(a) }
    guard watched.isEmpty, let w = list.window, let clip = list.enclosingScrollView?.contentView else { return }; clip.postsBoundsChangedNotifications = true
    for (n, o) in [(NSView.boundsDidChangeNotification, clip as AnyObject), (NSWindow.didResignKeyNotification, w), (NSWindow.didBecomeKeyNotification, w)] { watched.append(NotificationCenter.default.addObserver(forName: n, object: o, queue: nil) { [weak self] _ in self?.soon() }) } }
  @objc func mouseMoved(with e: NSEvent) { look() }
  @objc func mouseEntered(with e: NSEvent) { look() }
  @objc func mouseExited(with e: NSEvent) { look() }
  /// Looks once everything that is happening now is done, however often it is asked.
  func soon(canvas: Bool = false) {
    canvasToo = canvasToo || canvas; guard !due else { return }; due = true
    DispatchQueue.main.async { [weak self] in guard let self else { return }; due = false; look(); if canvasToo { canvasToo = false; if layer == nil { onCanvas() } } } }
  private func look() {
    guard let list else { return }
    var r = -1; if let w = list.window, w.isKeyWindow, !list.isHiddenOrHasHiddenAncestor { let p = list.convert(w.mouseLocationOutsideOfEventStream, from: nil); if list.visibleRect.contains(p) { r = list.row(at: p) } }
    let v = r < 0 ? nil : list.rowView(atRow: r, makeIfNecessary: false) as? LayerRow, n = r < 0 ? nil : list.item(atRow: r) as? Node
    if v !== row || v?.hover == false { row = v; list.enumerateAvailableRowViews { w, _ in (w as? LayerRow)?.hover = w === v } }
    if n !== layer { let old = layer; layer = n; onAim(n, old) } }
}
