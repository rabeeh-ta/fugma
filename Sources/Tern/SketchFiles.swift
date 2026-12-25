import AppKit
import FigCodec
import UniformTypeIdentifiers

let sketchType = UTType(filenameExtension: "sketch") ?? .data

extension Drafts {
  /// Files that open as a design: our own kind, and Sketch files, which become new designs.
  static func isDesign(_ u: URL) -> Bool { u.pathExtension.lowercased() == "fig" || SketchImport.takes(u) }
}

/// Sketch files on their way to becoming new designs. Each is read and built on a thread of its own, one after the other, because a large one needs much memory. Everything else goes on meanwhile.
/// https://help.figma.com/hc/en-us/articles/360040514273
final class SketchOpening {
  static private(set) var line: [SketchOpening] = []
  /// What was said last, for the test driver.
  static private(set) var said = "nothing"
  let from: URL
  private weak var browser: Browser?
  private var to: URL?, view: Waiting?, watch: Timer?, begun = Date()
  /// Shared with the thread that works.
  private let lock = NSLock(); private var done = 0.0, off = false
  private(set) var ended = false
  private var name: String { from.deletingPathExtension().lastPathComponent }
  private static let ending: Void = { NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { _ in line.forEach { $0.stop(); $0.to.map(Drafts.drop) } } }()

  private init(_ u: URL, _ b: Browser) { from = u; browser = b }
  /// A file that is already on its way isn't taken twice.
  static func add(_ u: URL, _ b: Browser) {
    _ = ending; let u = u.standardizedFileURL; guard !line.contains(where: { $0.from == u && !$0.stopped }) else { return }
    let s = SketchOpening(u, b); line.append(s); if line.count == 1 { s.begin() } }
  var stopped: Bool { lock.lock(); defer { lock.unlock() }; return off }
  func stop() { lock.lock(); off = true; lock.unlock(); away() }
  private func tell(_ v: Double) -> Bool { lock.lock(); defer { lock.unlock() }; done = v; return !off }

  private func begin() {
    guard !stopped else { finish(.failure(SketchTrouble.stopped)); return }; begun = Date()
    do { to = try Drafts.make(name) } catch { finish(.failure(error)); return }
    let a = from, b = to!, t = Thread { [self] in
      let r = autoreleasepool { Result { try SketchImport.convert(a, to: b) { self.tell($0) } } }; RunLoop.main.perform(inModes: [.common]) { self.finish(r) }; CFRunLoopWakeUp(CFRunLoopGetMain()) }
    // Layers lie in layers, and each level takes a little of the stack.
    t.stackSize = 64 << 20; t.qualityOfService = .userInitiated; t.name = "tern.sketch"; t.start()
    let w = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.look() }; RunLoop.main.add(w, forMode: .common); watch = w }
  /// Small files are there before anyone could read this, so it shows a little later.
  private func look() {
    guard let b = browser, b.editor.window.isVisible || Driver.hidden, Desk.editors.contains(where: { $0 === b.editor }) else { stop(); return }; guard -begun.timeIntervalSinceNow > 0.3 else { return }
    let host = b.shell; lock.lock(); let v = done; lock.unlock()
    if view == nil { let w = Waiting(100); w.stop = { [weak self] in self?.stop() }; view = w }
    guard let w = view else { return }; if w.superview !== host { w.frame.origin = NSPoint(x: ((host.bounds.width - w.frame.width) / 2).rounded(), y: ((host.bounds.height - w.frame.height) / 2).rounded()); w.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin, .maxYMargin]; host.addSubview(w) }
    let more = Self.line.count - 1; w.tell("Opening “\(name)”" + (more > 0 ? ", \(more) more to come" : ""), v) }
  /// Esc stops it wherever the focus is. The editor asks this before it does anything of its own with the key.
  static func takes(_ e: NSEvent) -> Bool { guard e.keyCode == 53, let s = line.first, let w = s.view?.window, (e.window ?? w) === w, s.free else { return false }; s.stop(); return true }
  /// Esc belongs to a menu, a dialog or a text first.
  private var free: Bool { Popup.current == nil && Dialog.current == nil && NSApp.modalWindow == nil && !(view?.window?.firstResponder is NSText) && browser?.editor.texting == nil }
  private func away() { watch?.invalidate(); watch = nil; view?.removeFromSuperview(); view = nil }

  private func finish(_ r: Result<SketchResult, Error>) {
    guard !ended else { return }; ended = true; let quit = stopped; away(); defer { Self.line.removeAll { $0 === self }; Self.line.first?.begin() }
    guard !quit, let b = browser, Desk.editors.contains(where: { $0 === b.editor }) else { to.map(Drafts.drop); Self.said = "stopped \(name)"; return }
    switch r {
    case .success(let x): if let to { b.open(converted: to, x) }
    case .failure(let e):
      to.map(Drafts.drop); guard e as? SketchTrouble != .stopped else { return }
      let a = NSAlert(); if let t = e as? SketchTrouble { a.messageText = t.title.replacingOccurrences(of: "'", with: "’"); a.informativeText = "“\(from.lastPathComponent)” wasn’t opened. " + t.detail.replacingOccurrences(of: "'", with: "’") } else { let p = Problem.about(from, e); a.messageText = p.title; a.informativeText = p.detail }
      Self.said = a.messageText + " | " + a.informativeText; a.ask() } }

  /// Says what was left out. Many kinds get a list of their own.
  static func tell(_ name: String, _ r: SketchResult, in v: NSView) {
    guard !r.left.isEmpty else { said = "all of \(name)"; return }; let l = r.left.sorted { ($1.count, $0.kind.rawValue) < ($0.count, $1.kind.rawValue) }.map { "\($0.count.formatted()) \($0.kind.name($0.count).replacingOccurrences(of: "'", with: "’"))" }
    func words(_ l: [String]) -> String { l.count < 2 ? l.joined() : l.dropLast().joined(separator: ", ") + " and " + l.last! }
    let few = l.count < 5, t = "Left out of “\(name)”: " + (few ? words(l) : words(Array(l.prefix(3)) + ["\(l.count - 3) other kinds"])); said = t
    Toast.show(t, .info, in: v, stay: 12, action: few ? nil : (title: "Show All", run: { let a = NSAlert(); a.messageText = "Left out of “\(name)”"; a.informativeText = l.joined(separator: "\n"); said = a.messageText + " | " + l.joined(separator: ", "); a.ask() })) }
}

extension Browser {
  /// A Sketch file becomes a new design with its name. The file itself stays as it is.
  func open(sketch u: URL) { if let h = editor.host { h.browser.open(sketch: u) } else { SketchOpening.add(u, self) } }
  /// The new design is ready. It has never been saved, so it asks before it closes, even when nothing in it was changed.
  func open(converted d: URL, _ r: SketchResult) {
    open(d); guard let s = session, s.url.path == d.standardizedFileURL.path else { return }; s.unsaved = true; editor.unsaved = true
    s.then = { [weak s] in
      guard let s, let g = s.engine else { return }; let v = g.archive.version; s.savedAs = v; s.exported = true; s.unsaved = true; guard let e = Desk.live(s) else { return }
      e.exported = true; e.unsaved = true; e.titled(); e.showStatus(); e.browser.showTabs(); e.safety.changed(e); if let v = e.root { SketchOpening.tell(s.title, r, in: v) } } }
}

extension Editor {
  /// File > New from Sketch file.
  @objc func newFromSketch() { let p = NSOpenPanel(); p.allowedContentTypes = [sketchType]; p.allowsMultipleSelection = true; p.message = "Choose a Sketch file. It becomes a new design file."; if p.ask() == .OK { p.urls.forEach(open) } }
}
