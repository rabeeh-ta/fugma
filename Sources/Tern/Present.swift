import AppKit
import FigCodec

/// Showing one screen at a time, with nothing else around it.
struct Showing { var screens: [(path: [Int], box: CGRect, name: String)], at: Int; let origin: CGPoint, zoom: CGFloat, selected: Node?, full: Bool }

/// "3 of 24" at the bottom while a screen comes up.
final class Caption: NSView {
  private let text = NSTextField(labelWithString: ""); private var turn = 0
  init() {
    super.init(frame: .zero); wantsLayer = true; layer?.backgroundColor = NSColor(white: 0.16, alpha: 0.94).cgColor; layer?.cornerRadius = 14
    text.font = UI.font(11, .medium); text.textColor = NSColor(white: 0.96, alpha: 1); text.lineBreakMode = .byTruncatingMiddle; text.translatesAutoresizingMaskIntoConstraints = false; addSubview(text)
    NSLayoutConstraint.activate([text.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14), text.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14), text.centerYAnchor.constraint(equalTo: centerYAnchor), heightAnchor.constraint(equalToConstant: 28), widthAnchor.constraint(lessThanOrEqualToConstant: 560)])
  }
  required init?(coder: NSCoder) { nil }
  override func hitTest(_ p: NSPoint) -> NSView? { nil }
  func say(_ s: String, for t: Double = 2.2) { text.stringValue = s; alphaValue = 1; turn += 1; let k = turn
    DispatchQueue.main.asyncAfter(deadline: .now() + t) { [weak self] in guard let self, self.turn == k else { return }; NSAnimationContext.runAnimationGroup { $0.duration = UI.calm ? 0 : 0.35; self.animator().alphaValue = 0 } } }
}

extension Browser {
  /// Screens of a page in reading order: top to bottom, then left to right. Sections are read one after the other.
  static func screens(_ page: Node, _ kids: (Node) -> [Node] = { $0.children }) -> [(path: [Int], box: CGRect, name: String)] {
    func order(_ l: [Node]) -> [Node] {
      var rest = l.map { ($0, $0.pageFrame) }.sorted { ($0.1.minY, $0.1.minX) < ($1.1.minY, $1.1.minX) }, out: [Node] = []
      while let f = rest.first { let row = rest.prefix { $0.1.minY < f.1.midY }; out += row.sorted { $0.1.minX < $1.1.minX }.map(\.0); rest.removeFirst(row.count) }
      return out }
    func go(_ n: Node, _ depth: Int) -> [Node] {
      let k = order(kids(n).filter { $0.p.visible != false && ["FRAME", "SECTION"].contains($0.p.type) })
      return k.flatMap { $0.p.type == "SECTION" ? (depth < 4 ? go($0, depth + 1) : []) : [$0] } }
    return go(page, 0).map { (Session.path($0), $0.pageFrame, $0.p.name ?? "") }
  }
  private func list() -> [(path: [Int], box: CGRect, name: String)] { guard let e = editor.engine, let p = editor.canvas.page else { return [] }; return e.peek { Self.screens(p, $0) } }
  /// The screen that holds the selection, or the one nearest the middle of the view.
  private func nearest(_ l: [(path: [Int], box: CGRect, name: String)]) -> (at: Int, inside: Bool)? {
    guard !l.isEmpty else { return nil }
    if let n = editor.canvas.selected { let p = Session.path(n); if let i = l.firstIndex(where: { p.starts(with: $0.path) }) { return (i, true) } }
    let v = editor.canvas.visiblePage, m = CGPoint(x: v.midX, y: v.midY)
    func gap(_ r: CGRect) -> CGFloat { hypot(max(r.minX - m.x, 0, m.x - r.maxX), max(r.minY - m.y, 0, m.y - r.maxY)) }
    let i = l.indices.min { gap(l[$0].box) < gap(l[$1].box) }!; return (i, gap(l[i].box) == 0 && l[i].box.width * editor.canvas.zoom > editor.canvas.bounds.width * 0.25)
  }
  /// Next or previous screen on this page.
  func screen(_ d: Int) {
    if showing != nil { flip(d); return }
    let l = list(); guard let n = nearest(l) else { NSSound.beep(); return }
    let i = n.inside ? n.at + d : n.at; guard l.indices.contains(i) else { NSSound.beep(); return }
    if let k = editor.engine?.peek({ kids in editor.canvas.page.flatMap { Session.find(l[i].path, in: $0, kids) } }) { pickLayer(k) }; editor.canvas.fit(l[i].box)
  }
  @objc func nextScreen() { screen(1) }
  @objc func previousScreen() { screen(-1) }

  @objc func present() {
    preview?.close()
    if showing != nil { stopPresenting(); return }
    guard editor.ready, let w = editor.window as NSWindow?, session?.problem == nil else { NSSound.beep(); return }
    let l = list(); guard let n = nearest(l) else { if let r = editor.root { Toast.show("There are no screens on this page to show", .info, in: r) }; return }
    let c = editor.canvas; Popup.current?.close(); Tooltip.hide(); editor.focusBoard.close(); editor.readyBoard.close()
    showing = Showing(screens: l, at: n.at, origin: c.origin, zoom: c.zoom, selected: c.selected, full: w.styleMask.contains(.fullScreen))
    editor.endTrial(); c.selected = nil; editor.reveal(nil); c.names.hidden = true; frame(panels: false, strip: Prefs.tabsPresenting)
    if caption.superview == nil, let r = editor.root { caption.translatesAutoresizingMaskIntoConstraints = false; r.addSubview(caption); NSLayoutConstraint.activate([caption.centerXAnchor.constraint(equalTo: r.centerXAnchor), caption.bottomAnchor.constraint(equalTo: r.bottomAnchor, constant: -22)]) }
    caption.isHidden = false; w.makeFirstResponder(c); flip(0); caption.say("← →  to move between screens, Esc to leave", for: 3)
    if !showing!.full, !Self.windowed { w.toggleFullScreen(nil) }
  }
  func flip(_ d: Int) {
    guard var s = showing else { return }; let i = s.at + d
    guard s.screens.indices.contains(i) else { caption.say(d > 0 ? "That was the last screen" : "This is the first screen"); return }
    s.at = i; showing = s; place(); if d != 0 { caption.say("\(i + 1) of \(s.screens.count)   \(s.screens[i].name)") }
  }
  /// Fits the screen. Long pages fill the width instead and scroll.
  func place() {
    guard let s = showing, s.screens.indices.contains(s.at) else { return }
    let c = editor.canvas, r = s.screens[s.at].box, b = c.bounds.size; guard r.width > 0, r.height > 0, b.width > 1 else { return }
    let whole = min(b.width / r.width, b.height / r.height, 2), long = r.width * whole < b.width * 0.3 && r.height > r.width * 2.4
    c.zoom = long ? min(b.width * 0.8 / r.width, 1) : whole; c.origin = CGPoint(x: r.midX - b.width / 2 / c.zoom, y: long ? r.minY : r.midY - b.height / 2 / c.zoom); c.only = r; c.arrange()
  }
  /// Keeps the shown screen in view while scrolling.
  func keepInside() {
    guard let r = showing.map({ $0.screens[$0.at].box }) else { return }; let c = editor.canvas, v = c.visiblePage
    c.origin.x = v.width >= r.width ? r.midX - v.width / 2 : min(max(v.minX, r.minX), r.maxX - v.width)
    c.origin.y = v.height >= r.height ? r.midY - v.height / 2 : min(max(v.minY, r.minY), r.maxY - v.height)
  }
  func stopPresenting() {
    guard let s = showing else { return }; showing = nil; caption.isHidden = true
    let c = editor.canvas, w = editor.window; c.only = nil; c.names.hidden = false; frame(panels: !panelsHidden, strip: true)
    if !s.full, w.styleMask.contains(.fullScreen) { w.toggleFullScreen(nil) }
    c.origin = s.origin; c.zoom = s.zoom; c.arrange(); if let n = s.selected { pickLayer(n) }
  }
  func presentKey(_ e: NSEvent) -> Bool {
    let shift = e.modifierFlags.contains(.shift)
    switch e.keyCode {
    case 53: stopPresenting()
    case 124, 125, 121, 36, 76: flip(1)
    case 123, 126, 116: flip(-1)
    case 49, 45: flip(shift ? -1 : 1)
    case 115: if let s = showing { flip(-s.at) }
    case 119: if let s = showing { flip(s.screens.count - 1 - s.at) }
    default: return !e.modifierFlags.contains(.command) }
    return true
  }
}
