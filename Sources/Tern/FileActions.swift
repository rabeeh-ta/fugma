import AppKit
import FigCodec

/// Renaming and duplicating a file, from the menu at its name and from the start page: https://help.figma.com/hc/en-us/articles/360039831974
enum FileActions {
  /// A name a file can have. nil when nothing is left of it.
  static func clean(_ s: String) -> String? {
    var t = s.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-").components(separatedBy: .newlines).joined(separator: " ")
    if t.lowercased().hasSuffix(".fig") { t = String(t.dropLast(4)).trimmingCharacters(in: .whitespaces) }; while t.hasPrefix(".") { t.removeFirst() }; t = String(t.prefix(200)); return t.isEmpty ? nil : t }
  /// "Name (Copy)", or with a number when that is there already.
  static func copyPlace(_ u: URL) -> URL {
    let dir = u.deletingLastPathComponent(), base = u.deletingPathExtension().lastPathComponent + " (Copy)"; var at = dir.appendingPathComponent(base + ".fig"), n = 2
    while FileManager.default.fileExists(atPath: at.path) { at = dir.appendingPathComponent("\(base) \(n).fig"); n += 1 }; return at }
  /// Gives the file on the disk another name. The new place, or what stands in the way.
  static func move(_ u: URL, _ name: String) throws -> URL {
    guard let t = clean(name) else { throw Refusal("A file needs a name") }; let to = u.deletingLastPathComponent().appendingPathComponent(t).appendingPathExtension(u.pathExtension.isEmpty ? "fig" : u.pathExtension); guard to.lastPathComponent != u.lastPathComponent else { return u }
    guard FileManager.default.fileExists(atPath: u.path) else { throw Refusal("The file isn’t where it was any more") }
    // Only capitals differ: for the disk that is the same name.
    if to.path.lowercased() != u.path.lowercased(), FileManager.default.fileExists(atPath: to.path) { throw Refusal("There is already a file called “\(t)” here") }
    try FileManager.default.moveItem(at: u, to: to); return to.standardizedFileURL }
}

/// A field that takes the place of a name while it is typed. Return and a click elsewhere keep what was typed, Escape brings the old name back.
final class NameField {
  private weak var field: Field?; private var watch: NSObjectProtocol?
  func begin(_ name: String, help: String, in v: NSView, _ r: NSRect, _ done: @escaping (String) -> Void) {
    end(); let f = Field(numeric: false, help: help); f.value = name; f.translatesAutoresizingMaskIntoConstraints = true; f.frame = r; f.commit = done; v.addSubview(f); field = f
    guard let t = f.subviews.first(where: { ($0 as? NSTextField)?.isEditable == true }) as? NSTextField else { return }; v.window?.makeFirstResponder(t); t.currentEditor()?.selectAll(nil)
    watch = NotificationCenter.default.addObserver(forName: NSControl.textDidEndEditingNotification, object: t, queue: nil) { [weak self, weak f] _ in DispatchQueue.main.async { if let self, self.field === f { self.end() } } } }
  func end() { if let w = watch { NotificationCenter.default.removeObserver(w) }; watch = nil; field?.removeFromSuperview(); field = nil }
}

extension Editor {
  /// The file of this tab gets another name on the disk. The design stays open, with what isn't saved yet.
  func rename(file name: String) {
    guard let s = browser.session, s.exporting == 0 else { NSSound.beep(); return }; let old = s.url
    if let t = FileActions.clean(name), !free(old.deletingLastPathComponent().appendingPathComponent(t + ".fig"), for: s) { return }
    do { let to = try FileActions.move(old, name); guard to.path != old.path else { return }; s.url = to; s.stamp = Session.stamp(to)
      if !s.draft { Recent.put(Recent.all.filter { $0.path != old.path }); Recent.add(to) }
      for e in Desk.editors where e.browser.session?.file === s.file { e.url = to; e.titled() }; safety.renew(s); for e in Desk.editors { e.browser.showTabs() }; for h in Desk.editors where h.browser.session?.file === s.file { h.fileHead.show(h.browser.session) }
    } catch { say(error as? Refusal ?? Refusal(error.localizedDescription)) } }
  /// A copy with everything as it is now, also what isn't saved, in a tab of its own. This design stays as it is.
  @objc func duplicateFile() {
    guard let g = engine, let s = browser.session, complete, s.exporting == 0 else { NSSound.beep(); return }; endTrial()
    do { let out = s.draft ? try Drafts.make(s.title + " (Copy)") : FileActions.copyPlace(s.url), now = g.sync { g.scene.stylesPending ? nil : g.scene.doc.changes }, b = browser; s.exporting += 1; status.words = "Duplicating…"
      DispatchQueue.global(qos: .userInitiated).async { let r = Result { try g.scene.export(from: g.archive, to: out, changes: now ?? g.settled()) }
        DispatchQueue.main.async { s.exporting -= 1; self.showStatus(); switch r { case .success: b.open(out); case .failure(let x): if s.draft { Drafts.drop(out) }; NSAlert(error: x).ask() } } }
    } catch { NSAlert(error: error).ask() } }
}
