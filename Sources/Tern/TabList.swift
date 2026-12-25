import AppKit
import FigCodec

/// Pinned tabs, the picture under a tab, and the list of open and recently closed files.
extension Browser {
  /// A pinned tab stands behind the other pinned ones; let go, it is the first of the rest.
  func pin(_ s: Session, _ on: Bool) {
    guard s.pinned != on, sessions.contains(where: { $0 === s }) else { return }; arrange { $0.pin(s.id, on) } }
  /// Closes one after the other. It ends where someone decides to keep a file open.
  func shut(_ l: [Session]) { for x in l.filter({ $0 !== session }) + l.filter({ $0 === session }) { if let k = sessions.firstIndex(where: { $0 === x }), !close(k) { return } } }

  /// The file as it was last seen: from this run, or as it was put away the last time.
  func picture(_ i: Int, _ done: @escaping (Any?) -> Void) {
    guard sessions.indices.contains(i) else { done(nil); return }; let s = sessions[i]; if let p = s.picture { done(p); return }
    let u = s.url; DispatchQueue.global(qos: .userInitiated).async {
      var im: CGImage?; if let b = LastView.base(u), let src = CGImageSourceCreateWithURL(b.appendingPathExtension("png") as CFURL, nil) { im = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 480] as CFDictionary) }
      DispatchQueue.main.async { done(im) } } }

  /// What the list at the top right holds: the files of all windows, this one's first. A cross at the end of an open file closes it and leaves the list where it is.
  func tabEntries() -> [MenuEntry] {
    var out: [MenuEntry] = []; let l = Desk.windows, many = l.count > 1
    for (k, e) in ([editor] + l.filter { $0 !== editor }).enumerated() where !e.browser.sessions.isEmpty {
      if !out.isEmpty { out.append(.separator) }; out.append(.header(!many ? "Open tabs" : k == 0 ? "This window" : l.count == 2 ? "Other window" : "Window \((l.firstIndex { $0 === e } ?? 0) + 1)"))
      for (_, s) in e.browser.strip {
        let here = s === editor.half.browser.session; var m = MenuEntry(s.title, icon: e.browser.lead(s).pinned ? "pin" : "doc", shortcut: (Desk.live(s)?.unsaved ?? s.unsaved) ? "Not saved yet" : "", checked: here) { [weak e] in if let e { if e !== Desk.front?.top { Desk.bring(e.half) }; e.browser.face(s) } }
        m.closes = { [weak self, weak e] in guard let self else { return nil }; if let e { e.browser.shut(tabs: [s]); if e !== self.editor { Desk.shut(e) } }; return tabEntries() }; out.append(m) } }
    let open = Set(Desk.sessions.map(\.session.url.path)), gone = closed.reversed().filter { !open.contains($0.path) && FileManager.default.fileExists(atPath: $0.path) }
    if !gone.isEmpty { if !out.isEmpty { out.append(.separator) }; out.append(.header("Recently closed")); for u in gone { out.append(MenuEntry(u.deletingPathExtension().lastPathComponent, icon: "clock", shortcut: u.deletingLastPathComponent().lastPathComponent) { [weak self] in self?.open(u) }) } }
    return out }
  func tabList() {
    let l = tabEntries(), b = shell.list; guard !l.isEmpty else { Toast.show("No open or recently closed files", .info, in: shell); return }
    b.isOn = true; MenuList.show(l, from: b.bounds, in: b, search: true) { [weak b] in b?.isOn = false } }
}
