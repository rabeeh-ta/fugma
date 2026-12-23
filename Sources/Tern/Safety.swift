import AppKit
import FigCodec

/// Keeps changes that are not exported yet safe from a crash, and offers them again when the design is next opened.
/// Everything is written on its own thread; the main thread only says that something changed.
final class Safety {
  unowned let editor: Editor
  private let queue = DispatchQueue(label: "tern.safety", qos: .utility)
  private var works: [Int: SavedWork] = [:], busy = Set<Int>(), again = Set<Int>(), later = Set<URL>(), told = false, drafting = false
  /// Saves so far and the last one's size and time, for the test driver.
  private(set) var saves = 0, note = "nothing saved yet"
  init(_ e: Editor) { editor = e }

  /// Called after every change, undo and export.
  func changed() {
    guard let s = editor.browser.session, let g = editor.engine else { return }
    if editor.unsaved, g.scene.doc.hasChanges || s.savedAs != nil { save(s, g) } else { forget(s) }
  }
  /// The design was just saved. What came after that is kept from here on.
  func renew(_ s: Session) { forget(s); if s === editor.browser.session { changed() } else if s.unsaved, let g = s.engine { save(s, g) } }
  /// The place of a new design goes once nothing is waiting for it.
  func dropDraft(_ u: URL) { guard Drafts.has(u) else { return }; queue.async { if !SavedWork.waiting(for: u) { Drafts.drop(u) } } }
  private func save(_ s: Session, _ g: Engine, _ draft: FigDocument.Changes? = nil) {
    // Changes that arrive during a save are written together right after it.
    if busy.contains(s.id) { again.insert(s.id); return }; busy.insert(s.id)
    let w = works[s.id] ?? SavedWork(s.url, g.archive, saved: s.savedAs); works[s.id] = w
    queue.async { [weak self] in
      let c = draft ?? g.sync { g.scene.doc.changes }, t = CACurrentMediaTime(), r = Result { try w.save(c, images: g.archive.added) }, ms = (CACurrentMediaTime() - t) * 1000
      DispatchQueue.main.async { guard let self else { return }
        self.busy.remove(s.id); self.saves += 1
        switch r {
        case .success(let n): self.note = String(format: "%d bytes in %.1f ms", n, ms); self.told = false
        case .failure(let e): self.note = "failed: \(e.localizedDescription)"
          if !self.told, let v = self.editor.root { self.told = true; Toast.show("Your changes can’t be kept safe right now. Export them soon.", .problem, in: v) } }
        if self.again.remove(s.id) != nil { if self.editor.browser.session === s { self.changed() } else if s.unsaved { self.save(s, g) } } } }
  }
  /// While someone types, the text is kept every moment, although the design itself changes only when they are done.
  func typing() {
    guard !drafting else { return }; drafting = true
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in guard let self else { return }; self.drafting = false
      if let t = self.editor.texting, let s = self.editor.browser.session, let g = self.editor.engine, let c = t.draft() { self.save(s, g, c) } }
  }
  /// The changes were exported, undone or thrown away on purpose.
  func forget(_ s: Session) { again.remove(s.id); guard let w = works.removeValue(forKey: s.id) else { return }; queue.async { w.discard() } }
  func finish() { queue.sync {} }
  /// Puts the changes away until the design is opened again. False if they could not be written: then nothing may be closed.
  func keep(_ s: Session) -> Bool {
    guard let g = s === editor.browser.session ? editor.engine : s.engine else { return false }
    again.remove(s.id); let w = works[s.id] ?? SavedWork(s.url, g.archive, saved: s.savedAs); works[s.id] = w
    let ok = queue.sync { () -> Bool in do { try w.save(g.sync { g.scene.doc.changes }, images: g.archive.added); try w.keep(); return true } catch { return false } }
    if ok { works[s.id] = nil; for f in later where f == w.file { later.remove(f) } }
    return ok
  }
  enum Choice { case keep, stay, export, delete }
  /// What to do with changes that are not exported, before closing one design or quitting with several.
  static func ask(_ l: [String], quit: Bool, own: Bool = false) -> Choice {
    if Driver.hidden { Driver.asked += 1; return .stay }     // nobody is there to answer
    let a = NSAlert(), one = l.count == 1; a.messageText = one ? "“\(l[0])” has changes you haven’t \(own ? "saved" : "exported")" : "\(l.count) designs have changes you haven’t \(own ? "saved" : "exported")"
    a.informativeText = (one ? "" : l.joined(separator: "\n") + "\n\n") + "\(appName) can save them and offer them when you open \(one ? "the design" : "them") again." + (own ? "" : " The original file is never changed.")
    if own, one { a.informativeText = "Save them now, or \(appName) can offer them when you open the design again."; for (t, _) in [("Save", 0), ("Cancel", 1), ("Keep for Next Time", 2)] { a.addButton(withTitle: t) }; a.addButton(withTitle: "Delete Changes").hasDestructiveAction = true
      switch a.runModal().rawValue { case 1000: return .export; case 1002: return .keep; case 1003: return .delete; default: return .stay } }
    a.addButton(withTitle: own ? "Keep for Next Time" : "Save for Next Time"); a.addButton(withTitle: "Cancel"); if !quit { a.addButton(withTitle: "Export…") }; a.addButton(withTitle: "Delete Changes").hasDestructiveAction = true
    switch a.runModal() { case .alertFirstButtonReturn: return .keep; case .alertSecondButtonReturn: return .stay; case .alertThirdButtonReturn: return quit ? .delete : .export; case .init(rawValue: 1003): return .delete; default: return .stay }
  }
  static func sayNotKept(_ name: String) { let a = NSAlert(); a.messageText = "The changes to “\(name)” couldn’t be saved"; a.informativeText = "It is still open and nothing is lost. Export it to keep your changes."; a.runModal() }

  /// Looks for work left by a crash. Called once a design is on screen.
  func offer(_ s: Session, _ g: Engine) {
    guard works[s.id] == nil else { return }
    queue.async { [weak self] in
      let l = SavedWork.find(s.url, g.archive); guard !l.isEmpty else { return }
      // Not from inside the main queue, so everything else keeps going while the question is up.
      RunLoop.main.perform { guard let self, let f = l.first(where: { !self.later.contains($0.file) }), self.editor.browser.session === s, self.editor.engine === g, !g.scene.doc.hasChanges, NSApp.modalWindow == nil else { return }; self.ask(f, s, g) }
      CFRunLoopWakeUp(CFRunLoopGetMain()) }
  }
  private func ask(_ f: SavedWork.Found, _ s: Session, _ g: Engine) {
    let when = RelativeDateTimeFormatter().localizedString(for: min(f.date, Date()), relativeTo: Date()), many = f.layers == 1 ? "1 layer" : "\(f.layers) layers", a = NSAlert()
    if f.fits || f.follows {
      a.messageText = "Bring back your changes to “\(s.title)”?"; a.informativeText = (f.kept ? "You saved them for next time." : "\(appName) closed before they were \(s.own ? "saved" : "exported").") + " The last change was \(when)" + (f.follows ? "." : ", and \(many) changed.")
      a.addButton(withTitle: "Bring Back"); a.addButton(withTitle: "Not Now"); a.addButton(withTitle: "Delete Changes").hasDestructiveAction = true
      switch a.runModal() { case .alertFirstButtonReturn: if f.follows, let u = f.original { earlier(u, f, s, g) } else { restore(f, s, g) }; case .alertThirdButtonReturn: drop(f); default: later.insert(f.file) }; return }
    a.messageText = "“\(s.title)” is a different version now"; let old = f.original
    a.informativeText = "You changed \(many) \(when), but the file has been replaced since. Your changes don’t fit the new version, so \(appName) has left it as it is." + (old == nil ? "\n\nThey are kept in case the earlier version comes back." : "\n\nThe version you worked on is still here, and you can open it with your changes.")
    if old != nil { a.addButton(withTitle: "Open Earlier Version") }; a.addButton(withTitle: "Use New Version"); a.addButton(withTitle: "Delete Changes").hasDestructiveAction = true
    let r = a.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue + (old == nil ? 1 : 0)
    if r == 2 { drop(f) } else if r == 0, let old { earlier(old, f, s, g) } else { later.insert(f.file) }
  }
  private func drop(_ f: SavedWork.Found) { queue.async { SavedWork.delete(f.file) } }
  private func restore(_ f: SavedWork.Found, _ s: Session, _ g: Engine, old: Bool = false) {
    let e = editor
    do {
      try g.sync { try g.scene.restore(f, g.archive) }; works[s.id] = try? SavedWork(f)
      if f.follows { s.savedAs = f.info.saved; s.exported = true; e.exported = true }; if old { s.unsaved = true; e.browser.adopt(s) } else { e.showRestored(s, g) }
      e.unsaved = true; e.window.isDocumentEdited = true; e.showStatus()
      if let v = e.root { Toast.show(old && !f.follows ? "This is the earlier version, with your changes" : "Your changes are back", .done, in: v) }
    } catch { later.insert(f.file); let a = NSAlert(); a.messageText = "Your changes couldn’t be brought back"; a.informativeText = "The design is as it was, and the changes are still kept."; a.runModal() }
  }
  /// Opens Tern's own copy of the version the work was made on.
  private func earlier(_ u: URL, _ f: SavedWork.Found, _ s: Session, _ g: Engine) {
    DispatchQueue.global(qos: .userInitiated).async { let r = try? Engine(u)
      DispatchQueue.main.async { [self] in
        guard let r, editor.browser.session === s, editor.engine === g, !g.scene.doc.hasChanges else { r?.stop(); NSSound.beep(); return }
        g.stop(); s.engine = r; s.search = nil; s.searchAt = -1; s.library = nil; restore(f, s, r, old: true) } }
  }
}

extension TextEditing {
  /// The design as it would be if typing ended now. Nothing stays changed.
  func draft() -> FigDocument.Changes? {
    guard let g = editor.engine, !model.same(as: first) else { return nil }; let m = model
    return g.sync {
      if let n = node { guard let s = try? g.scene.changeText(n, { try $0.write(n, m) }) else { return nil }; let c = g.scene.doc.changes; _ = g.scene.revert(s, g.archive); return c }
      guard m.chars.contains(where: { !$0.properties.isWhitespace }), let n = try? g.scene.createText(m, in: parent, at: origin) else { return nil }
      let c = g.scene.doc.changes; _ = try? g.scene.remove(n); return c }
  }
}
