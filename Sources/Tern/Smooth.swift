import AppKit
import FigCodec

/// Work that may wait until what changed is on screen. One piece runs per pass of the event loop, so no piece holds up the next frame, a click or a key.
enum Later {
  private static var jobs: [(name: String, of: ObjectIdentifier?, run: () -> Void)] = [], observer: CFRunLoopObserver?, posted = false
  /// Runs `f` soon on the main thread. A newer piece with the same name for the same editor replaces one that has not run.
  static func run(_ name: String, of o: AnyObject? = nil, _ f: @escaping () -> Void) {
    if let i = place(name, o) { jobs[i].run = f } else { jobs.append((name, o.map(ObjectIdentifier.init), f)) }
    guard observer == nil else { return }
    // After Core Animation's own observer (2000000), which puts the changes so far on screen.
    let o = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, 2_000_001) { _, _ in
      guard !posted else { return }; posted = true
      DispatchQueue.main.async { posted = false; if !jobs.isEmpty { jobs.removeFirst().run() }; if jobs.isEmpty, let o = observer { CFRunLoopRemoveObserver(CFRunLoopGetMain(), o, .commonModes); observer = nil } } }
    observer = o; CFRunLoopAddObserver(CFRunLoopGetMain(), o, .commonModes)
  }
  private static func place(_ name: String, _ o: AnyObject?) -> Int? { let k = o.map(ObjectIdentifier.init); return jobs.firstIndex { $0.name == name && $0.of == k } }
  static func cancel(_ name: String, of o: AnyObject? = nil) { if let i = place(name, o) { jobs.remove(at: i) } }
  /// Does a piece at once if it is still waiting.
  static func now(_ name: String, of o: AnyObject? = nil) { if let i = place(name, o) { let was = forced; forced = true; defer { forced = was }; jobs.remove(at: i).run() } }
  /// Someone needs the piece that is running to be finished when it returns.
  private(set) static var forced = false
  static var waiting: Bool { !jobs.isEmpty }
}

/// The first text field to get the keyboard makes the system load its cursor and input code, about a tenth of a second.
/// Reading it from disk early, away from the main thread, leaves only the use of it for that moment.
enum Warm {
  private static var done = false
  static func input() {
    guard !done else { return }; done = true
    DispatchQueue.global(qos: .utility).async { _ = dlopen("/System/Library/PrivateFrameworks/TextInputUI.framework/TextInputUI", RTLD_LAZY) }
  }
}

extension UI {
  /// The same picture as plain pixels, for normal and sharp screens. Drawing a symbol from its outline each time costs about ten times as much.
  static func pixels(_ im: NSImage) -> NSImage {
    let out = NSImage(size: im.size)
    for k in [1, 2] {
      let w = Int(ceil(im.size.width)) * k, h = Int(ceil(im.size.height)) * k
      guard w > 0, h > 0, let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?.retagging(with: .sRGB) else { return im }
      // Whole pixels, so nothing is stretched: the picture is a little larger than the symbol where its size has a fraction.
      let size = NSSize(width: CGFloat(w / k), height: CGFloat(h / k)); r.size = size; out.size = size     // before the context is made, which takes its scale from it
      guard let c = NSGraphicsContext(bitmapImageRep: r) else { return im }
      NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = c
      im.draw(in: NSRect(x: (size.width - im.size.width) / 2, y: (size.height - im.size.height) / 2, width: im.size.width, height: im.size.height)); c.flushGraphics()
      NSGraphicsContext.restoreGraphicsState(); out.addRepresentation(r)
    }
    return out
  }
}

extension Editor {
  /// Where the keyboard is inside a view: the way down to that control. Nil if it is somewhere else.
  func focused(in top: NSView) -> [Int]? {
    var v = window.firstResponder as? NSView; if let t = v as? NSTextView, t.isFieldEditor { v = t.delegate as? NSView }
    var way: [Int] = []
    while let k = v, k !== top { guard let p = k.superview, let i = p.subviews.firstIndex(of: k) else { return nil }; way.append(i); v = p }
    return v == nil ? nil : way.reversed()
  }
  /// Puts the keyboard back on the control in that place after the controls were made anew.
  func focus(_ way: [Int]?, in top: NSView) {
    guard let way, !way.isEmpty else { return }; var v = top; window.contentView?.layoutSubtreeIfNeeded()     // a field without a place yet would scroll the panel away
    for i in way { guard v.subviews.indices.contains(i) else { break }; v = v.subviews[i] }
    if v !== top, v.acceptsFirstResponder, !v.isHiddenOrHasHiddenAncestor { window.makeFirstResponder(v) } else { window.makeFirstResponder(canvas) }
  }
}

extension Editor {
  /// For work that asks the document many questions in a row and may come a moment later. If one heavy layer is being drawn, clicks and keys
  /// go first and it tries again; after a few times it waits. `name` is the one it can be cancelled or hurried by in `Later`.
  func steady(_ name: String, _ tries: Int = 0, _ f: @escaping () -> Void) {
    guard let g = engine else { return f() }
    if Later.forced || tries > 10 { return g.sync(f) }
    if g.brief(0.004, f) == nil { Later.run(name, of: self) { [weak self] in self?.steady(name, tries + 1, f) } }
  }
}
