import AppKit
import FigCodec

/// All windows of the app. Each has an editor of its own with its own tabs; the one in front gets the menus, the keys and what comes from outside.
/// Agents, updates, the copies of unsaved work and the files closed last belong to all of them together.
enum Desk {
  /// The editors with a window that is open, the oldest first.
  private(set) static var editors: [Editor] = []
  /// The one used last.
  private(set) static var front: Editor!
  /// Editors of windows that were closed. Much in one holds on to it for good, so it waits here, empty, for the next window.
  private static var spare: [Editor] = []
  private static var bars: [ObjectIdentifier: NSMenu] = [:]
  static let updates = Updates(), safety = Safety(), agents = Agents()
  static var closed: [URL] = Prefs.closed { didSet { if closed.count > 20 { closed.removeFirst(closed.count - 20) }; Prefs.closed = closed } }

  /// Called by every new editor before it builds anything.
  static func add(_ e: Editor) { if !editors.contains(where: { $0 === e }) { editors.append(e) }; if front == nil { front = e } }

  /// This editor is the one people work in from now on.
  static func came(_ e: Editor) {
    guard editors.contains(where: { $0 === e }) else { return }; let was = front; front = e
    if was !== e { was?.left(); agents.change(); Field.returnFocus = e.focusHome ?? e.canvas; e.catchUp() } else if Field.returnFocus == nil { Field.returnFocus = e.canvas }
    ColorPicker.documentColors = { [weak e] in e?.colours ?? [] }; showMenus(e) }
  private static func showMenus(_ e: Editor) {
    let bar = bars[ObjectIdentifier(e)] ?? { let b = App.bar(e); bars[ObjectIdentifier(e)] = b; return b }(); guard NSApp.mainMenu !== bar else { return }
    KeyMap.dress(bar); NSApp.mainMenu = bar; if !Driver.hidden { NSApp.windowsMenu = bar.items.first { $0.submenu?.title == "Window" }?.submenu } }

  /// Where a file is shown at this moment.
  static func live(_ s: Session) -> Editor? { editors.first { $0.browser.session === s } }
  /// The window that has this file, in front or not.
  static func holding(_ s: Session) -> Editor? { editors.first { $0.browser.sessions.contains { $0 === s } } }
  /// Where a file is open, in front or not.
  static func holder(_ u: URL) -> (editor: Editor, session: Session)? { for e in editors { if let s = e.browser.sessions.first(where: { $0.url.path == u.path }) { return (e, s) } }; return nil }
  /// Every open file of every window.
  static var sessions: [(editor: Editor, session: Session)] { editors.flatMap { e in e.browser.sessions.map { (e, $0) } } }
  static func bring(_ e: Editor) { if !Driver.hidden { if e.window.isMiniaturized { e.window.deminiaturize(nil) }; e.window.makeKeyAndOrderFront(nil) }; came(e) }

  // MARK: Windows

  /// One more window. `at`: its top left corner on the screen; without one it stands a little lower than the one in front.
  @discardableResult static func open(at p: NSPoint? = nil, size: NSSize? = nil, with s: Session? = nil) -> Editor {
    let from = front!.window, e: Editor; if let s = spare.popLast() { e = s; editors.append(e) } else { e = Editor() }
    var f = NSRect(origin: .zero, size: size ?? (from.styleMask.contains(.fullScreen) ? e.window.frame.size : from.frame.size)); let top = p ?? NSPoint(x: from.frame.minX + 24, y: from.frame.maxY - 24); f.origin = NSPoint(x: top.x, y: top.y - f.height)
    if let s = (NSScreen.screens.first { $0.frame.contains(top) } ?? from.screen)?.visibleFrame { f.size.width = min(f.width, s.width); f.size.height = min(f.height, s.height); f.origin.x = min(max(f.minX, s.minX), s.maxX - f.width); f.origin.y = min(max(f.minY, s.minY), s.maxY - f.height) }
    e.smallest(); e.window.setFrame(f, display: false); e.browser.showTabs(); updates.show()
    if let s, let old = holding(s), old !== e { old.browser.release(s); e.browser.take(s) }; bring(e); keep(); return e }
  /// Puts an editor that has no files any more away together with its window.
  static func shut(_ e: Editor) {
    guard editors.count > 1, e.browser.sessions.isEmpty else { return }; editors.removeAll { $0 === e }; spare.append(e); e.window.orderOut(nil)
    if front === e { bring(editors.last { $0.window.isKeyWindow } ?? editors.last!) }; keep() }
  /// The window's red button. The last window ends the app. False when it stays, because someone wants to keep a file open.
  @discardableResult static func close(_ e: Editor) -> Bool {
    guard editors.count > 1 else { NSApp.terminate(nil); return false }
    e.browser.shut(e.browser.sessions); guard e.browser.sessions.isEmpty else { return false }; if e.browser.session == nil, e.ready { e.browser.goHome() }; shut(e); return true }
  /// Takes a file from its window to another one, with everything done to it.
  static func move(_ s: Session, to e: Editor, at i: Int? = nil, group: String? = nil) {
    guard let old = holding(s), old !== e else { return }
    old.browser.release(s); e.browser.take(s, at: i, group: group); bring(e); if old.browser.sessions.isEmpty { shut(old) }; keep() }

  // MARK: What is kept for the next start

  static func keep() {
    guard !quiet else { return }; let all = editors.map { $0.browser.kept }; guard let a = all.first else { return }
    Prefs.tabs = (a.files.map { URL(fileURLWithPath: $0) }, a.at); Prefs.pins = a.pins; Prefs.groups = a.groups; Prefs.windows = Array(all.dropFirst()).filter { !$0.files.isEmpty } }
  private static var quiet = false
  /// The windows and files of last time.
  static func restore(_ last: (files: [URL], at: Int), _ pins: [String], _ groups: [Prefs.KeptGroup], _ more: [Prefs.KeptWindow], front ahead: Bool) {
    // Nothing is written over what was kept until everything is back.
    quiet = true; defer { quiet = false; keep() }; let first = editors[0]; first.browser.restore(last.files, ahead ? last.at : -1, pins: pins, groups)
    for w in more { let l = w.files.map { URL(fileURLWithPath: $0) }.filter { holder($0) == nil }; guard l.contains(where: { FileManager.default.fileExists(atPath: $0.path) }) else { continue }
      let f = NSRectFromString(w.frame), e = open(at: NSPoint(x: f.minX, y: f.maxY), size: f.width > 100 ? f.size : nil); e.browser.restore(w.files.map { URL(fileURLWithPath: $0) }, w.at, pins: w.pins, w.groups) }
    bring(first) }

  // MARK: The end

  /// Asks once about all files with changes, whatever window they are in.
  static func mayQuit() -> Bool {
    editors.forEach { $0.endTrial() }; let until = Date().addingTimeInterval(20); while sessions.contains(where: { $0.session.own && $0.session.exporting > 0 }), Date() < until { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    editors.forEach { $0.browser.remember() }; let list = sessions.filter { $0.editor.browser.losing($0.session) }
    func show(_ x: (editor: Editor, session: Session)) { bring(x.editor); x.editor.browser.activate(x.session) }
    if !list.isEmpty {
      switch Safety.ask(list.map(\.session.title), quit: true, own: list.allSatisfy(\.session.own)) {
      case .delete: break
      case .keep: for x in list { if !safety.keep(x.session) { show(x); Safety.sayNotKept(x.session.title); return false } }
      case .export: show(list[0]); let go = { NSApp.terminate(nil) }; if list[0].session.own { list[0].editor.save(then: go) } else { list[0].editor.exportFile(then: go) }; return false
      default: if !list.contains(where: { live($0.session) === front }) { show(list[0]) }; return false } }
    let all = sessions.map(\.session); all.forEach(safety.forget); all.map(\.url).forEach(safety.dropDraft); safety.finish(); Browser.finish(); return true }
}

/// The undo list of a file. It goes with the file from window to window and works in the editor that shows it.
final class FileUndo: UndoManager { weak var editor: Editor? }

extension NSWindow {
  /// The editor that works in this window.
  var pane: Editor? { delegate as? Editor }
}

extension Editor {
  var updates: Updates { Desk.updates }
  var safety: Safety { Desk.safety }
  var agents: Agents { Desk.agents }
  /// Another window is used now. What is only being tried here ends, and nothing stays open over it.
  func left() { focusHome = Field.returnFocus; seenLooks = Prefs.looks; endTrial(); Popup.current?.close(); Tooltip.hide() }
}

extension Editor {
  /// What was switched on or off in another window shows here too.
  func catchUp() {
    guard let was = seenLooks, was != Prefs.looks, root != nil else { return }; seenLooks = nil
    canvas.refresh(); if canvas.wires { canvas.invalidate(.infinite) }; showMemory(); weigher.show(); weigher.changed(); showLabels(); rail.update() }
}

extension Prefs {
  /// The settings that show in a window.
  static var looks: [Bool] { [pixelGrid, labels, memory, layerMemory, icons, wiresHidden, wiresBoxes] }
  /// What one window had open.
  struct KeptWindow: Codable { var files: [String], at: Int, pins: [String], groups: [KeptGroup], frame: String }
  /// The windows beside the first one.
  static var windows: [KeptWindow] {
    get { Share.store.data(forKey: "moreWindows").flatMap { try? JSONDecoder().decode([KeptWindow].self, from: $0) } ?? [] }
    set { if newValue.isEmpty { Share.store.removeObject(forKey: "moreWindows") } else { Share.store.set(try? JSONEncoder().encode(newValue), forKey: "moreWindows") } } }
}
