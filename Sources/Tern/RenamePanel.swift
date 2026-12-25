import AppKit
import FigCodec

/// New names for the selected layers, shown before they are given. Lies over the canvas, so the design stays in view.
final class RenamePanel: NSView {
  /// Pages get new names in the same window. These are their records.
  let sheets: [Int]
  static let size = NSSize(width: 520, height: 336), left: CGFloat = 232
  private unowned let editor: Editor; let layers: [Node], old: [String]
  let match = Field("", numeric: false, help: "The part of the names to change. Empty stands for the whole name. Regular expressions work"), to = Field("", numeric: false, help: "The new name, or what comes in place of the part"), first = Field("", range: -1e6...1e6, help: "Start ascending from"), note = label("", 11), box = QuickScroll()
  private(set) var go: Button!, stop: Button!, codes: [Button] = [], new: [String] = []; private var captions: [NSTextField] = [], watch: Timer?, keys: Any?
  private let page: Node?, revision: Int
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }

  init(_ e: Editor, _ l: [Node], pages s: [(page: Int, name: String)] = []) {
    editor = e; layers = l; sheets = s.map(\.page); old = s.isEmpty ? l.map { $0.p.name ?? "" } : s.map(\.name); page = e.canvas.page; revision = e.revision; let z = Self.size, x = Self.left + 16, w = z.width - x - 16
    super.init(frame: NSRect(origin: .zero, size: z)); setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel(s.isEmpty ? "Rename layers" : "Rename pages")
    shadow = NSShadow(); wantsLayer = true; layer?.shadowOpacity = 0.18; layer?.shadowRadius = 14; layer?.shadowOffset = CGSize(width: 0, height: -4)
    func put(_ v: NSView, _ r: NSRect) { v.frame = r; addSubview(v) }
    let many = old.count; put(label("Rename \(many.formatted()) \(s.isEmpty ? "layer" : "page")\(many == 1 ? "" : "s")", 12, UI.ink, .semibold), NSRect(x: 16, y: 12, width: z.width - 64, height: 16))
    put(Button("", icon: "xmark", .ghost, size: .compact, help: "Close (Esc)") { [weak self] in self?.close() }, NSRect(x: z.width - 33, y: 9, width: 22, height: 22))
    put(label("Preview", 11, UI.dim, .medium), NSRect(x: 16, y: 53, width: Self.left - 32, height: 15)); put(box, NSRect(x: 1, y: 76, width: Self.left - 1, height: z.height - 77))
    for (i, (t, f)) in [("Match", match), ("Rename to", to)].enumerated() { put(label(t, 11, UI.dim), NSRect(x: x, y: 53 + CGFloat(i) * 52, width: w, height: 15)); put(f, NSRect(x: x, y: 72 + CGFloat(i) * 52, width: w, height: UI.height)) }
    match.placeholder = "Whole name"; to.placeholder = "New name"
    codes = [("Current name", Renaming.current, "Put the present name here"), ("Number \u{2191}", Renaming.up, "Put a number here that goes up"), ("Number \u{2193}", Renaming.down, "Put a number here that goes down")].map { t, c, h in Button(t, .secondary, help: h) { [weak self] in self?.to.insert(c) } }
    let k = (w - 16) / 3 + 4; for (i, b) in codes.enumerated() { put(b, i == 0 ? NSRect(x: x, y: 156, width: k + 8, height: UI.height) : NSRect(x: x + k + 16 + CGFloat(i - 1) * (k - 4), y: 156, width: k - 12, height: UI.height)) }
    let c = label("Start ascending from", 11, UI.dim); captions = [c]; put(c, NSRect(x: x, y: 201, width: w - 80, height: 15)); put(first, NSRect(x: x + w - 72, y: 196, width: 72, height: UI.height)); first.value = "1"
    note.maximumNumberOfLines = 2; put(note, NSRect(x: x, y: 236, width: w, height: 30))
    stop = Button("Cancel", .secondary, help: "Keep the names (Esc)") { [weak self] in self?.close() }; go = Button("Rename", .primary, help: "Give these names (Return)") { [weak self] in self?.apply() }
    put(stop, NSRect(x: z.width - 16 - 76 - 8 - 72, y: z.height - 40, width: 72, height: 24)); put(go, NSRect(x: z.width - 16 - 76, y: z.height - 40, width: 76, height: 24))
    for f in [match, to, first] { f.typed = { [weak self] _ in self?.work() }; f.commit = { [weak self] _ in self?.work() } }; first.scrubbing = { [weak self] _ in self?.work() }
    let q = box.list; q.rowHeight = 40; q.name = "Preview"; q.below = { _ in true }; q.make = { [weak self] i in guard let self, self.new.indices.contains(i) else { return QuickRow() }; let same = self.new[i] == self.old[i]; return QuickRow(title: self.new[i], detail: same ? "No change" : self.old[i], dim: same) }
    q.act = { [weak self] i in guard let self, self.layers.indices.contains(i) else { return }; let n = self.layers[i]; self.editor.canvas.fit(n.pageFrame) }
    work()
    // The names belong to the layers as they are now: when the design changes underneath, the panel goes.
    let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in guard let self, self.window != nil else { return }; if self.editor.revision != self.revision || self.editor.canvas.page !== self.page || self.editor.browser.player != nil || self.editor.browser.showing != nil { self.close() } }; RunLoop.main.add(t, forMode: .common); watch = t }
  required init?(coder: NSCoder) { nil }
  deinit { watch?.invalidate() }
  override func draw(_ r: NSRect) {
    let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 13, yRadius: 13); UI.popover.setFill(); p.fill(); UI.popoverEdge.setStroke(); p.stroke()
    UI.line.setFill(); NSRect(x: 1, y: 40, width: bounds.width - 2, height: 1).fill(); NSRect(x: Self.left, y: 41, width: 1, height: bounds.height - 42).fill() }
  // Nothing under the panel may be pressed through it. Its head moves it.
  override func mouseDown(with e: NSEvent) {
    window?.makeFirstResponder(self); guard let s = superview, convert(e.locationInWindow, from: nil).y < 40 else { return }; let a = s.convert(e.locationInWindow, from: nil), o = frame.origin
    while let n = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]), n.type != .leftMouseUp { let q = s.convert(n.locationInWindow, from: nil); setFrameOrigin(NSPoint(x: min(max(o.x + q.x - a.x, 0), s.bounds.width - frame.width), y: min(max(o.y + q.y - a.y, 0), s.bounds.height - frame.height))) } }
  override func mouseUp(with e: NSEvent) {}; override func mouseMoved(with e: NSEvent) {}; override func scrollWheel(with e: NSEvent) {}; override func rightMouseDown(with e: NSEvent) {}
  override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }

  var plan: Renaming { var r = Renaming(); r.match = match.value; r.to = to.value; r.first = Field.evaluate(first.value).map { Int($0.rounded()) } ?? 1; return r }
  func work() {
    let p = plan, c = p.counts; new = p.names(old); let n = zip(new, old).filter { $0 != $1 }.count, away = sheets.isEmpty ? editor.picked.count - layers.count : 0; box.list.set(new.map { _ in .item })
    first.isEnabled = c.up || c.down; captions[0].stringValue = c.down && !c.up ? "Stop descending at" : c.up && c.down ? "Start from, stop at" : "Start ascending from"; captions[0].alphaValue = first.isEnabled ? 1 : 0.5
    note.stringValue = !p.isValid ? "\u{201C}Match\u{201D} isn\u{2019}t a complete expression. Put a \\ before signs such as ( or [ to find them." : (n == 0 ? "" : "\(n.formatted()) \(n == 1 ? "name changes" : "names change")") + (away > 0 ? (n == 0 ? "" : ", ") + "\(away.formatted()) can\u{2019}t be renamed" : ""); go.isEnabled = n > 0 }
  func apply() {
    guard go.isEnabled, editor.revision == revision else { NSSound.beep(); return }; let l = zip(layers, new).map { (node: $0, name: $1) }, e = editor, p = Array(zip(sheets, new)); close()
    if !p.isEmpty { e.turn("Rename pages") { try $0.scene.renamePages(p.map { (page: $0.0, name: $0.1) }) }; return }
    e.act { g in (try g.scene.rename(l), nil) } }
  func begin() {
    focus(to)
    keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
      guard let self, e.window === self.window, Popup.current == nil, let v = self.window?.firstResponder as? NSView, v.isDescendant(of: self) else { return e }
      if e.keyCode == 53 { self.close(); return nil }; if [36, 76].contains(e.keyCode), !(v is Button) { self.work(); self.apply(); return nil }; return e } }
  private func focus(_ f: Field) { if let t = f.subviews.compactMap({ $0 as? NSTextField }).first(where: \.isEditable) { window?.makeFirstResponder(t); t.currentEditor()?.selectAll(nil) } }
  func close() {
    watch?.invalidate(); watch = nil; if let k = keys { NSEvent.removeMonitor(k) }; keys = nil; let had = (window?.firstResponder as? NSView)?.isDescendant(of: self) == true || window?.firstResponder is NSText, w = window
    if editor.renaming === self { editor.renaming = nil }; removeFromSuperview(); if had { w?.makeFirstResponder(editor.canvas) } }
}
