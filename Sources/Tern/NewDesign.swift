import AppKit
import FigCodec

/// New designs that have no place of their own yet. They live in a private folder until the first save.
enum Drafts {
  static var folder: URL { SavedWork.folder.appendingPathComponent("New Designs").standardizedFileURL }
  static func has(_ u: URL) -> Bool { u.standardizedFileURL.path.hasPrefix(folder.path + "/") }
  static func make(_ name: String) throws -> URL {
    let dir = folder.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let u = dir.appendingPathComponent(name + ".fig"); try Blank.write(to: u, profile: .preferred, dark: NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua); return u }
  /// Left behind with work in them, newest first.
  static var waiting: [URL] {
    let fm = FileManager.default, l = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).flatMap { (try? fm.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)) ?? [] }.filter { $0.pathExtension == "fig" }.map(\.standardizedFileURL)
    guard !l.isEmpty else { return [] }; let open = SavedWork.designs
    return l.compactMap { u in open[u.path].map { (u, $0) } }.sorted { $0.1 > $1.1 }.map(\.0) }
  /// Pictures that open as a new design.
  static func isPicture(_ u: URL) -> Bool { ["png", "jpg", "jpeg"].contains(u.pathExtension.lowercased()) }
  /// Every new design has a folder to itself, which goes with it.
  static func drop(_ u: URL) { guard has(u) else { return }; let dir = u.standardizedFileURL.deletingLastPathComponent(); guard dir.path != folder.path else { return }; try? FileManager.default.removeItem(at: dir) }
}

extension Session {
  var draft: Bool { Drafts.has(url) }
}

extension Browser {
  /// A new design named after the picture, with the picture in it.
  func open(picture u: URL) {
    if let h = editor.host { h.browser.open(picture: u); return }
    if editor.handover.inspecting { editor.handover.choose(0) }
    do { let d = try Drafts.make(u.deletingPathExtension().lastPathComponent); open(d); session?.arriving = u } catch { NSAlert(error: error).ask() } }
  /// The new design is ready for its picture. It lies at 0, 0 in its own size.
  func arrive(_ s: Session) {
    guard s === session, let u = s.arriving, let home = editor.canvas.page else { return }; s.arriving = nil
    editor.read([.file(u)]) { [weak self] l in guard let e = self?.editor, let p = l.first else { return }
      let c = CGPoint(x: p.size.width / 2, y: p.size.height / 2); e.land(in: home, at: c) { g in let r = try g.scene.place([p], at: c, in: home, g.archive); return (r.0, r.1) }; if let f = e.canvas.selectionFrame { e.canvas.fit(f) } } }
  @objc func newDesign() {
    let used = Set(Desk.sessions.map(\.session.title) + Drafts.waiting.map { $0.deletingPathExtension().lastPathComponent }); var name = "Untitled", n = 2
    while used.contains(name) { name = "Untitled \(n)"; n += 1 }
    if editor.handover.inspecting { editor.handover.choose(0) }     // an empty design is there to be filled
    do { open(try Drafts.make(name)) } catch { NSAlert(error: error).ask() }
  }
  /// What the plus beside the tabs offers.
  func addMenu() {
    let t = shell.tabs
    MenuList.show([MenuEntry("New design file", icon: "plus.square", shortcut: "⌘N") { [weak self] in self?.newDesign() },
      MenuEntry("New from Sketch file…") { [weak self] in self?.editor.newFromSketch() },
      MenuEntry("Open…", icon: "folder", shortcut: "⌘O") { [weak self] in self?.editor.browse() }], from: t.plus, in: t)
  }
}

extension Editor {
  @objc func newDesign() { browser.newDesign() }
  var own: Bool { browser.session?.own == true }
  /// The main button saves designs started here, and exports everything else.
  func showOwn() { keepButton?.title = own ? "Save" : "Export .fig"; keepButton?.toolTip = own ? "Save (⌘S)" : "Export a new .fig file"; keepButton?.setAccessibilityLabel(own ? "Save" : "Export .fig"); slimHead.update() }

  @objc func save() { save(then: nil) }
  func save(then: (() -> Void)?) {
    guard engine != nil, let s = browser.session else { return }
    guard s.own else { export(); return }; endTrial()
    guard s.exporting == 0 else { NSSound.beep(); return }
    if s.draft { saveAs(s, then); return }
    // The folder was moved or thrown away: ask for a new place.
    if !FileManager.default.fileExists(atPath: s.url.path) { saveAs(s, then); return }
    guard unsaved else { if let r = root { Toast.show("Everything is saved", .done, in: r) }; then?(); return }
    // Something else wrote to the file since it was opened: never replace that without asking.
    if let now = Session.stamp(s.url), let was = s.stamp, now != was {
      let a = NSAlert(); a.messageText = "“\(s.title)” was changed outside \(appName)"; a.informativeText = "Saving here replaces that version with yours."
      a.addButton(withTitle: "Save a Copy…"); a.addButton(withTitle: "Cancel"); a.addButton(withTitle: "Replace").hasDestructiveAction = true
      switch a.ask() { case .alertFirstButtonReturn: saveAs(s, then); return; case .alertThirdButtonReturn: guard browser.session === s else { return }; default: return } }
    write(to: s.url, saving: true, then: then)
  }
  private func saveAs(_ s: Session, _ then: (() -> Void)?) {
    let p = NSSavePanel(); p.allowedContentTypes = [figType]; p.nameFieldStringValue = s.title + ".fig"
    guard p.ask() == .OK, let out = p.url else { return }
    guard browser.session === s else { NSSound.beep(); return }     // another design came to the front meanwhile
    guard free(out, for: s) else { return }
    if FileManager.default.fileExists(atPath: out.path), let z = try? Archive(out), !z.own {
      let a = NSAlert(); a.messageText = "“\(out.deletingPathExtension().lastPathComponent)” was not made in \(appName)"; a.informativeText = "\(appName) never replaces a designer’s file. Choose a different name."; a.ask(); return }
    write(to: out, saving: true, then: then)
  }
  /// Another open design must not lose its file.
  func free(_ out: URL, for s: Session) -> Bool {
    func path(_ u: URL) -> String { u.resolvingSymlinksInPath().path.lowercased() }
    guard Desk.sessions.contains(where: { $0.session.file !== s.file && path($0.session.url) == path(out) }) else { return true }
    let a = NSAlert(); a.messageText = "“\(out.deletingPathExtension().lastPathComponent)” is open in another tab"; a.informativeText = "Close it first, or choose a different name."; a.ask(); return false }

  /// The design has a file now, or a newer one.
  func saved(_ s: Session, _ out: URL, _ version: String?) {
    let old = s.url; s.url = out.standardizedFileURL; s.stamp = Session.stamp(out); s.savedAs = version
    Recent.add(s.url)
    for e in Desk.editors where e.browser.session?.file === s.file { e.url = s.url; e.titled() }
    // Work since the save started belongs to the new version.
    safety.renew(s); if old.path != s.url.path { safety.dropDraft(old) }; browser.showTabs()
  }

  // Ready sizes for a first screen, kept behind one button
  static let sizes: [(String, String, CGSize)] = [("Phone", "iphone", CGSize(width: 402, height: 874)), ("Tablet", "ipad", CGSize(width: 834, height: 1194)), ("Laptop", "laptopcomputer", CGSize(width: 1440, height: 900)), ("Desktop", "desktopcomputer", CGSize(width: 1920, height: 1080))]
  /// Beside what is already there, or in the middle of an empty page.
  func addScreen(_ name: String, _ z: CGSize) {
    guard let p = canvas.page, let g = engine else { return }; let all = g.sync { Painter.bounds(p) }, none = p.children.isEmpty || all.isNull || all.isEmpty
    let at = none ? CGPoint.zero : CGPoint(x: (all.maxX + 80).rounded(), y: all.minY.rounded()), f = CGRect(origin: at, size: z)
    act { g in var n: Node!; let s = try g.scene.recorded { n = try g.scene.create("FRAME", name: name, in: p, frame: f) }; return (s, [n]) }; canvas.frameSize = z; tool(); canvas.fit(f)
  }
  /// On an empty page, and while the frame tool is chosen.
  func showSizes() {
    guard canvas.selected != nil, let p = pagePanel else { pagePanel?.show(); return }
    // With the frame tool in hand the sizes stand there instead of what is selected.
    if canvas.shape == "FRAME", !handover.linking { Later.now("panel", of: self); groups.forEach { $0.isHidden = $0 !== p }; shareOut.panel.isHidden = true; asides = [:]; settle(); p.show() } else if !p.isHidden { fill(canvas.selected) } }
}
