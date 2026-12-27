import AppKit
import FigCodec

/// The strip of open files above whatever is showing. A design dropped anywhere in the window opens.
final class Shell: NSView {
  var drop: ([URL]) -> Void = { _ in }
  override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { s.designs.isEmpty ? [] : .copy }
  override func performDragOperation(_ s: NSDraggingInfo) -> Bool { let l = s.designs; drop(l); return !l.isEmpty }
  /// Opens the list of all open and recently closed files.
  private(set) lazy var list = Button("", icon: "chevron.down", .ghost, size: .compact, help: "Tabs") { [weak self] in self?.onList() }
  var onList: () -> Void = {}
  let bar = Bar(), tabs = TabStrip(), halves = Halves(); var content: NSView { halves.main }; weak var editor: Editor?; private var within = false; var home: HomeTab!, update: Button!; private var ends: NSStackView!; private var tall: NSLayoutConstraint!, wide: NSLayoutConstraint!, lead: NSLayoutConstraint!
  init(home run: @escaping () -> Void, renew: @escaping () -> Void) {
    super.init(frame: .zero); registerForDraggedTypes([.fileURL]); home = HomeTab(run)
    update = Button("Update", .primary, size: .compact, help: "Get the new version", run: renew); update.isHidden = true; ends = NSStackView(views: [update, list]); ends.spacing = 10
    for v in [bar, halves] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
    for v in [home, tabs, ends] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; bar.addSubview(v) }
    tall = bar.heightAnchor.constraint(equalToConstant: 38); wide = tabs.widthAnchor.constraint(equalToConstant: 34); wide.priority = .init(400);     // weaker than the window's own size, so many tabs shrink instead of making the window wider
     lead = home.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 78)
    NSLayoutConstraint.activate([bar.topAnchor.constraint(equalTo: topAnchor), bar.leadingAnchor.constraint(equalTo: leadingAnchor), bar.trailingAnchor.constraint(equalTo: trailingAnchor), tall,
      halves.topAnchor.constraint(equalTo: bar.bottomAnchor), halves.leadingAnchor.constraint(equalTo: leadingAnchor), halves.trailingAnchor.constraint(equalTo: trailingAnchor), halves.bottomAnchor.constraint(equalTo: bottomAnchor),
      lead, home.topAnchor.constraint(equalTo: bar.topAnchor), home.bottomAnchor.constraint(equalTo: bar.bottomAnchor), tabs.leadingAnchor.constraint(equalTo: home.trailingAnchor), tabs.topAnchor.constraint(equalTo: bar.topAnchor), tabs.bottomAnchor.constraint(equalTo: bar.bottomAnchor), wide, ends.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -12), ends.centerYAnchor.constraint(equalTo: bar.centerYAnchor), tabs.trailingAnchor.constraint(lessThanOrEqualTo: ends.leadingAnchor, constant: -12)])
  }
  required init?(coder: NSCoder) { nil }
  func show(_ v: NSView) { guard v.superview !== content else { return }; content.subviews.forEach { $0.removeFromSuperview() }; v.frame = content.bounds; v.autoresizingMask = [.width, .height]; v.translatesAutoresizingMaskIntoConstraints = true; content.addSubview(v) }
  func fitTabs() { wide.constant = tabs.wanted }
  func strip(_ on: Bool) { let on = on && !within; tall.constant = on ? 38 : 0; bar.isHidden = !on }
  /// As the second half of another window, the tabs are in that window's strip.
  func inside(_ on: Bool) { within = on; strip(true) }
  /// Window buttons are away in full screen.
  func buttons(_ on: Bool) { lead.constant = on ? 78 / UI.scale : 0 }
}

/// Files, pages, search, library and showing. Owns every open tab; the editor works on the active one.
final class Browser: NSObject {
  unowned let editor: Editor
  private(set) var sessions: [Session] = [], session: Session?, groups: [TabGroup] = []
  /// The mode a tab that is only now made begins with. Without it, the one that is on.
  var begins: Int?
  /// The files that share the window with one of these, the pair that is shown, the file seen before this one, and whether tabs without a second half have as little as possible around them.
  var splits: [Split] = [], paired: Split?, alone = false; weak var before: Session?
  private(set) lazy var shell = Shell(home: { [weak self] in self?.goHome() }, renew: { [weak self] in self?.editor.updates.press() })
  var closed: [URL] { get { Desk.closed } set { Desk.closed = newValue } }
  private var sides: [NSView] = [], pressure: DispatchSourceMemoryPressure?
  let library = LibraryView(), mode = Segmented([.init("Layers"), .init("Components"), .init("Styles")], index: 0, help: "What the panel lists"); private var layerViews: [NSView] = []
  weak var player: Player?, preview: Preview?; private(set) lazy var resting = Resting(self)
  var panelsHidden = false, slim = false, showing: Showing?; let caption = Caption()
  /// Tests keep the window as it is instead of taking over the screen.
  static var windowed = false
  private static let saver = DispatchQueue(label: "tern.pictures", qos: .utility)

  init(_ e: Editor) {
    editor = e; super.init()
    shell.editor = e; shell.tabs.pick = { [weak self] in self?.pick($0) }; shell.tabs.close = { [weak self] in self?.drop(tab: $0) }; shell.tabs.add = { [weak self] in self?.addMenu() }
    shell.onList = { [weak self] in self?.tabList() }; shell.tabs.picture = { [weak self] i, f in guard let self, strip.indices.contains(i) else { f(nil); return }; let x = strip[i]; if let k = x.browser.sessions.firstIndex(where: { $0 === x.session }) { x.browser.picture(k, f) } }
    shell.tabs.move = { [weak self] in self?.moveTab($0, $1, $2) }; shell.tabs.moveGroup = { [weak self] g, k in self?.arrange { $0.move(group: g, to: k) } }; shell.tabs.fold = { [weak self] in self?.fold($0) }; shell.tabs.groupMenu = { [weak self] in self?.groupMenu($0, $1) }; shell.tabs.lift = { [weak self] i in guard let self, strip.indices.contains(i) else { return nil }; let x = strip[i]; return TabLift(x.session, x.browser.editor) }; shell.tabs.resized = { [weak self] in self?.shell.fitTabs() }; shell.tabs.menuAt = { [weak self] in self?.tabMenu($0, $1) }; shell.drop = { [weak self] in $0.forEach { self?.open($0) } }
    let p = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main); p.setEventHandler { [weak self] in self?.short() }; p.resume(); pressure = p; Self.saver.asyncAfter(deadline: .now() + 20) { LastView.tidy() }
    let c = NotificationCenter.default
    c.addObserver(forName: NSWindow.didExitFullScreenNotification, object: nil, queue: .main) { [weak self] n in guard let self, n.object as? NSWindow === editor.window else { return }; shell.buttons(true); stopPresenting() }
    c.addObserver(forName: NSWindow.willEnterFullScreenNotification, object: nil, queue: .main) { [weak self] n in guard let self, n.object as? NSWindow === editor.window else { return }; shell.buttons(false) }
    for t in [NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification] { c.addObserver(forName: t, object: nil, queue: .main) { [weak self] n in if let self, n.object as? NSWindow === editor.window, player != nil { stripAgain() } } }
    c.addObserver(forName: NSView.frameDidChangeNotification, object: e.canvas, queue: .main) { [weak self] _ in if self?.showing != nil { self?.place() } }
    e.canvas.postsFrameChangedNotifications = true
    e.canvas.keepInside = { [weak self] in self?.keepInside() }; e.canvas.onAdvance = { [weak self] in self?.flip(1) }
    library.go = { [weak self] in self?.go(to: $0) }; library.editor = { [weak self] in self?.editor }; wireParts(); mode.pick = { [weak self] in self?.pickMode($0) }
  }
  func show(_ v: NSView) { if editor.host == nil, editor.window.stage !== shell || shell.superview == nil { shell.frame = NSRect(origin: .zero, size: editor.window.contentView.map { NSSize(width: $0.frame.width / UI.scale, height: $0.frame.height / UI.scale) } ?? .zero); editor.window.contentView = Magnifier(shell) }; shell.show(v); shell.layoutSubtreeIfNeeded() }
  /// Called once, when the editor has built its panels. `panels` disappear when panels are hidden.
  func install(_ panels: [NSView]) { sides = panels }
  /// The left panel below the name of the file: the pages and layers, or the components. `mode` says which; the bar at the far left switches it.
  func leftPanel(_ file: [NSView]) -> [NSView] { layerViews = file; library.isHidden = true; return file + [library] }
  /// 0 for pages and layers, 1 for components, 2 for styles and variables.
  func look(_ i: Int) { guard editor.ready, showing == nil else { return }; editor.focusBoard.close(); editor.readyBoard.close(); if editor.modes.list != nil { editor.modes.variables() }; wide(); mode.index = i; pickMode(i) }
  @objc func lookFile() { look(0) }
  @objc func lookAssets() { look(1) }
  @objc func lookStyles() { look(2) }

  // Tabs
  func showTabs() {
    editor.showOwn(); editor.fileHead.show(session); if let h = editor.host { h.browser.showTabs(); return }
    shell.tabs.tabs = strip.map { b, s in let l = lead(s); return .init(s.title, edited: s === b.session ? b.editor.unsaved : s.unsaved, pinned: l.pinned, group: l.group) }; shell.tabs.groups = groups; Desk.keep()
    light(); shell.home.chosen = session == nil; shell.fitTabs()
  }
  /// Which tab is worked in, and which one is the other half beside it.
  func light() {
    let l = strip, s = editor.half.browser.session; shell.tabs.index = l.firstIndex { $0.session === s } ?? -1
    shell.tabs.mate = split.flatMap { p in l.firstIndex { $0.session === (p.guestIn ? p.partner : p.guest.browser.session) } } }
  /// What this window has open, for the next start.
  var kept: Prefs.KeptWindow {
    // A file that is in two tabs comes back once, or in both halves.
    var seen = Set<Int>(); let l = strip.map(\.session).filter { !$0.draft && $0.problem == nil && seen.insert($0.file.id).inserted }; func kept(_ s: Session?) -> String? { l.first { $0.file === s?.file }?.url.path }
    let two: Prefs.KeptSplit? = split.flatMap { p in guard let a = kept(p.guest.browser.session), let b = kept(p.partner) else { return nil }; return .init(file: a, beside: b, left: p.left, share: Double(p.share), used: p.guestIn) }
    return .init(files: l.map(\.url.path), at: l.firstIndex { $0.file === session?.file } ?? -1, pins: l.filter { lead($0).pinned }.map(\.url.path),
      groups: groups.map { g in .init(group: g, files: l.filter { lead($0).group == g.id }.map(\.url.path)) }.filter { !$0.files.isEmpty }, frame: NSStringFromRect(editor.window.frame), split: two) }
  /// Puts the second half back that was there last time.
  func halve(_ k: Prefs.KeptSplit?) {
    guard let k, let m = session, m.url.path == k.beside else { return }; if k.file == k.beside { Desk.twin(m, in: editor, left: k.left, share: k.share, used: k.used); return }
    guard let s = sessions.first(where: { $0.url.path == k.file }) else { return }; Desk.split(s, beside: m, in: editor, left: k.left, share: k.share); if !k.used { face(m) } }
  /// Puts a file in at a place, pinned and grouped like the one beside it. It isn't shown yet.
  func insert(_ s: Session, at i: Int, like m: Session) { s.pinned = m.pinned; s.group = m.group; sessions.insert(s, at: min(i, sessions.count)) }
  /// The place among this window's own files of what is told by its number.
  func place(_ id: Int?) -> Int? { strip.first { $0.session.id == id }.flatMap { x in let l = lead(x.session); return sessions.firstIndex { $0 === l } } }
  /// Lets go of a file that goes to another window. It keeps everything that was done to it.
  func release(_ s: Session) {
    guard sessions.contains(where: { $0 === s }) else { return }; if let p = splits.first(where: { $0.partner === s }) { Desk.separate(p, in: editor, front: p.guest.browser.session) }
    let active = s === session, heir = place(tabPlan.heir(s.id)).map { sessions[$0] }; if active { stash() }
    sessions.removeAll { $0 === s }; s.group = nil; groups.removeAll { g in !sessions.contains { $0.group == g.id } }
    if active { if let heir { activate(heir) } else { emptied() } }; showTabs() }
  /// Takes a file in that was open in another window, and shows it.
  func take(_ s: Session, at i: Int? = nil, group: String? = nil) {
    guard !sessions.contains(where: { $0 === s }) else { return }; let front = session?.id, pin = s.pinned; s.pinned = false; sessions.append(s)
    arrange { $0.add(s.id, after: front); if pin { $0.pin(s.id, true) }; if let i { $0.move(s.id, to: i, group) } }; activate(s) }
  func activate(_ s: Session) { if let k = sessions.firstIndex(where: { $0 === s }) { activate(k) } }
  /// Changes the order of the tabs or their groups.
  func arrange(_ f: (inout TabPlan) -> Void) {
    var p = tabPlan; f(&p); let by = Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, $0) })
    sessions = p.items.compactMap { t in guard let s = by[t.id] else { return nil }; s.pinned = t.pinned; s.group = t.group; return s }; groups = p.groups; showTabs() }
  var tabPlan: TabPlan { TabPlan(strip.map { let l = lead($0.session); return .init($0.session.id, pinned: l.pinned, group: l.group) }, groups) }
  /// Where the tab stands afterwards.
  @discardableResult func moveTab(_ i: Int, _ to: Int, _ group: String? = nil) -> Int? { guard strip.indices.contains(i) else { return nil }; let s = strip[i].session, m = lead(s); arrange { $0.move(m.id, to: to, group) }; return strip.firstIndex { $0.session === s } }
  /// What a right-click on a tab offers.
  func tabMenu(_ e: NSEvent, _ i: Int) {
    guard strip.indices.contains(i) else { return }; let s = strip[i].session, m = lead(s), t = shell.tabs, pair = splits.first { $0.partner === m }
    let two = [MenuEntry.separator, pair.map { p in MenuEntry("Separate tabs") { [weak self] in guard let self else { return }; Desk.separate(p, in: editor) } } ?? MenuEntry("Open in Split Tab", enabled: s.problem == nil) { [weak self] in guard let self else { return }; Desk.twin(s, in: editor) }]
    ContextMenu.show([MenuEntry(m.pinned ? "Unpin tab" : "Pin tab", icon: m.pinned ? "pin.slash" : "pin") { [weak self] in self?.pin(m, !m.pinned) }] + groupEntries(m) + two + [.separator, MenuEntry("Close tab", icon: "xmark") { [weak self] in self?.shut(tabs: [s]) }, MenuEntry("Close other tabs", enabled: strip.count > 1) { [weak self] in self?.shut(tabs: self?.strip.map(\.session).filter { $0 !== s } ?? []) }, MenuEntry("Close all tabs") { [weak self] in self?.shut(tabs: self?.strip.map(\.session) ?? []) },
      .separator, MenuEntry("Show in Finder", icon: "folder", enabled: !s.draft && FileManager.default.fileExists(atPath: s.url.path)) { NSWorkspace.shared.activateFileViewerSelecting([s.url]) }], at: e, in: t) }
  func editedChanged() { let b = editor.top.browser, t = b.shell.tabs; guard let s = session, let i = b.strip.firstIndex(where: { $0.session === s }), t.tabs.indices.contains(i), t.tabs[i].edited != editor.unsaved else { return }; t.tabs[i].edited = editor.unsaved
    if s.file.twinned { for w in Desk.windows { for (k, x) in w.browser.strip.enumerated() where x.session.file === s.file { let t = w.browser.shell.tabs; if t.tabs.indices.contains(k) { t.tabs[k].edited = editor.unsaved } } } } }

  /// The designs of last time. Only the one in front is read now, the others when they are shown.
  func restore(_ l: [URL], _ at: Int, pins: [String], _ kept: [Prefs.KeptGroup]) {
    let there = l.enumerated().filter { FileManager.default.fileExists(atPath: $0.element.path) }; guard sessions.isEmpty, !there.isEmpty else { return }
    sessions = there.map { Session($0.element) }; let pins = Set(pins); sessions.forEach { $0.pinned = pins.contains($0.url.path) }; let front = there.firstIndex { $0.offset == at }.map { sessions[$0] }; groups = kept.map(\.group); for g in kept { let l = Set(g.files); for s in sessions where !s.pinned && l.contains(s.url.path) { s.group = g.group.id } }; let p = tabPlan; sessions = p.items.compactMap { t in sessions.first { $0.id == t.id } }; groups = p.groups; if let i = sessions.firstIndex(where: { $0 === front }) { activate(i) } else { showTabs() } }
  @objc func openSettings() { settingsSheet() }
  func settingsSheet(updating: Bool = false) {
    guard showing == nil else { return }; if Popup.current?.stage?.subviews.first is TitledPanel { if updating { return }; Popup.current?.close(); return }
    guard let r = editor.window.stage else { return }; let s = SettingsSheet(editor), v = TitledPanel("Settings", s), h = v.frame.height, b = r.bounds, y = b.midY + h / 2
    Popup.show(v, from: NSRect(x: b.midX - v.frame.width / 2, y: r.isFlipped ? b.height - y : y, width: v.frame.width, height: 0), in: r, focus: s) }

  func open(_ u: URL) {
    if SketchImport.takes(u) { open(sketch: u); return }
    if let h = editor.host { h.browser.open(u); return }; let u = u.standardizedFileURL
    // A file is only open once. Two of them would write over each other.
    if let h = Desk.holder(u) { let b = h.editor.browser; if h.editor !== Desk.front { Desk.bring(h.editor) }; if h.session !== b.session { b.activate(h.session) } else if h.session.problem != nil { b.retry() }; return }
    // Behind the file in front, or behind the group that one is in.
    let s = Session(u), front = session?.id; sessions.append(s); arrange { $0.add(s.id, after: front) }; if let k = sessions.firstIndex(where: { $0 === s }) { activate(k) }
  }
  func activate(_ i: Int) {
    guard sessions.indices.contains(i), sessions[i] !== session else { return }
    let s = sessions[i], was = session, two = split(s), inner = two?.guestIn == true; player?.close(); preview?.close(); stash(); session = s; before = was; halve(); if let k = groups.firstIndex(where: { $0.id == s.group }), groups[k].folded { groups[k].folded = false }; resume(s); two?.guestIn = inner; showTabs(); tidy(); settle()
  }
  /// After another tab came to the front: the keys go to the half of it that was used last.
  private func settle() { let h = editor.half; guard editor.host == nil, let f = Desk.front, f !== h, f.window === h.window else { return }; Desk.came(h); if h.ready { h.window.makeFirstResponder(h.front) } }
  /// Moves the live state of the active file out of the editor.
  private func stash() {
    player?.close(); preview?.close(); guard let s = session else { return }; Later.now("list", of: editor); Later.now("reopen", of: editor); Later.cancel("jump"); Later.cancel("reveal", of: editor); stopPresenting(); Popup.current?.close(); Tooltip.hide(); editor.window.makeFirstResponder(nil); Dropper.current?.stop(nil); editor.leaveCrop(); editor.endTrial(); remember()
    if let f = editor.focusBoard.leave() { s.focus = f }; s.mode = editor.handover.mode
    let c = editor.canvas; s.lastSeen = Date(); s.engine = editor.engine
    listed = c.page; if s.engine != nil { s.page = c.page; s.pageIndex = editor.pageIndex; s.pageMark = c.page?.index; s.turn = s.file.turn; s.selected = c.selection; if c.page != nil { s.origin = c.origin; s.zoom = c.zoom } }
    s.frameSize = c.frameSize; s.undo = editor.undo; s.unsaved = editor.unsaved; s.exported = editor.exported; s.revision = editor.revision; s.complete = editor.complete; s.colours = editor.colours; s.coloursOf = editor.coloursOf
    if s.complete { let l = editor.layers; s.open = (0..<l.numberOfRows).compactMap { l.item(atRow: $0) as? Node }.filter { l.isItemExpanded($0) }.map(Session.path); s.listTop = l.enclosingScrollView?.contentView.bounds.minY ?? 0 }
    if c.idle, s.complete, let k = c.keep() { s.tiles = k; s.picture = nil
      Self.saver.async { let im: Any? = k.picture().map { TileSurface.make($0) ?? $0 }; DispatchQueue.main.async { if s.tiles === k { s.tiles = nil; s.picture = im } } } }
    editor.nextTry = nil; session = nil
  }
  /// The page the list still shows while it waits for its turn. The list itself does not keep layers alive.
  private var listed: Node?
  private func clearEditor() {
    let e = editor; e.engine = nil; e.canvas.engine = nil; e.canvas.reset(); e.canvas.page = nil; e.canvas.show(preview: nil); e.found = nil; e.search.value = ""; e.colours = []; e.coloursOf = nil; e.trial = nil; e.nextTry = nil; e.complete = false; library.data = nil; e.agents.edits.forget()
  }
  private func resume(_ s: Session) {
    let e = editor; e.started = Date(); clearEditor(); e.url = s.url; e.undo = s.undo; e.exported = s.exported; e.unsaved = s.unsaved; e.revision = s.revision; e.titled(); if let m = s.mode ?? begins { e.handover.enter(m) }
    e.pages.items = s.pages; e.pages.index = s.pageIndex; library.pages = s.pages
    if let p = s.problem { problem(p); return }; if s.page != nil, s.turn != s.file.turn { s.reread() }
    e.canvas.frameSize = s.frameSize; e.layout(); defer { e.modes.switched() }
    defer { e.seekAgain(s) }
    if let p = s.page, let g = s.engine {
      let c = e.canvas; e.engine = g; c.engine = g; e.pageIndex = s.pageIndex; e.complete = s.complete; e.colours = s.colours; e.coloursOf = s.coloursOf
      c.origin = s.origin; c.zoom = s.zoom; c.page = p; if let w = s.whole { s.whole = nil; c.fit(w) }
      if let k = s.tiles { c.restore(k) } else { c.show(preview: s.picture) }; s.tiles = nil; s.picture = nil
      c.select(s.selected); e.fill(c.selected); c.arrange(); e.window.makeFirstResponder(c); if !s.unsaved { e.safety.offer(s, g) }
      e.focusBoard.back(s)
      // The design first, then the list beside it.
      Later.run("list", of: editor) { [weak self] in guard let self else { return }; defer { self.listed = nil }; guard self.session === s, c.page === p else { return }
        e.layers.reloadData(); _ = e.layers.numberOfRows; if s.complete { self.reopen(s, p); self.listTop(s) }; if let n = c.selected { e.reveal(n); self.listTop(s) }; e.showCount(); self.showLibrary() }
    } else {
      e.fill(nil); e.layers.reloadData(); e.showCount()
      if let im = s.picture { e.canvas.show(preview: im) } else if !s.seen, let b = LastView.base(s.url) {
        // Unpacked away from the main thread, which would otherwise do it while putting the window on screen.
        DispatchQueue.global(qos: .userInteractive).async { [weak self] in
          guard let src = CGImageSourceCreateWithURL(b.appendingPathExtension("png") as CFURL, nil), let im = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return }; let out: Any = TileSurface.make(im) ?? im
          DispatchQueue.main.async { guard let self, self.session === s, !s.complete, e.canvas.blank else { return }; e.canvas.show(preview: out); e.mark("last view shown") } } }
      e.status.words = "Reading…"; library.data = nil
      if s.engine != nil { adopt(s) } else if !s.reading { read(s) }
    }
  }
  private func reopen(_ s: Session, _ page: Node) {
    guard let g = s.engine, !s.open.isEmpty else { return }; editor.quiet = true; defer { editor.quiet = false }
    // All at once, so the rows in view are made one time.
    NSAnimationContext.beginGrouping(); NSAnimationContext.current.duration = 0; editor.layers.beginUpdates(); defer { editor.layers.endUpdates(); NSAnimationContext.endGrouping() }
    for p in s.open.prefix(400) { if let n = g.peek({ Session.find(p, in: page, $0) }) { editor.layers.expandItem(n) } }
  }
  private func listTop(_ s: Session) { if let v = editor.layers.enclosingScrollView { v.contentView.scroll(to: NSPoint(x: 0, y: s.listTop)); v.reflectScrolledClipView(v.contentView) } }
  private func read(_ s: Session) {
    s.reading = true; s.problem = nil; s.savedAs = nil; s.exported = false; if s === session { editor.exported = false }
    let now = Session.stamp(s.url), changed = s.stamp != nil && s.stamp != now; s.stamp = now
    DispatchQueue.global(qos: .userInteractive).async {
      let r = Result { try Engine(s.url) }, trouble: Problem? = { if case .failure(let e) = r { return Problem.about(s.url, e) }; return nil }()
      DispatchQueue.main.async { [self] in
        s.reading = false; let b = Desk.live(s)?.browser     // it may have gone to another window by now
        guard Desk.sessions.contains(where: { $0.session === s }) else { if case .success(let e) = r { e.stop() }; return }
        if let trouble { s.problem = trouble; s.picture = nil; b?.problem(trouble); return }
        guard case .success(let e) = r else { return }
        s.engine = e; if let b { b.adopt(s); if changed, let v = b.editor.root { Toast.show("This file changed on disk. You are seeing the new version.", .info, in: v) } }
      } }
  }
  /// The active file has been read: show its page.
  func adopt(_ s: Session) {
    guard let g = s.engine else { return }; let e = editor; e.mark("file read"); e.engine = g; e.canvas.engine = g; Recent.add(s.url)
    if g.scene.pages.isEmpty { g.stop(); e.engine = nil; e.canvas.engine = nil; s.engine = nil; let p = Problem(icon: "doc", title: "There is nothing to show", detail: "“\(s.url.lastPathComponent)” opened, but it has no pages.", again: false); s.problem = p; problem(p); return }
    s.own = g.archive.own; e.showOwn()
    s.pages = g.scene.pages.map(g.scene.title); e.pages.items = s.pages; library.pages = s.pages
    var view: LastView?
    if s.seen { view = LastView(page: s.pageMark.flatMap(g.scene.pages.firstIndex(of:)) ?? s.pageIndex, x: s.origin.x, y: s.origin.y, zoom: s.zoom); if !s.chosen.isEmpty, s.goal == nil { s.goal = s.chosen; s.goalFits = false } }
    else if let b = LastView.base(s.url), let d = try? Data(contentsOf: b.appendingPathExtension("json")) { view = try? JSONDecoder().decode(LastView.self, from: d) }
    let first = g.scene.pages.indices.first { !PageList.isDivider(s.pages[$0]) } ?? 0
    s.seen = true; e.load(min(max(view?.page ?? first, 0), g.scene.pages.count - 1), view); showLibrary(); if !s.unsaved { editor.safety.offer(s, g) }
    if let id = s.linked { s.linked = nil; DispatchQueue.main.async { [weak self] in if self?.session === s { e.land(id) } } }
    if let f = s.then { s.then = nil; f() }
  }
  private func problem(_ p: Problem) {
    editor.ready = false; show(ProblemView(p, again: { [weak self] in self?.retry() }, other: { [weak self] in self?.editor.browse() }, close: { [weak self] in self?.closeTab() })) }
  private func retry() { guard let s = session, !s.reading else { return }; s.problem = nil; resume(s) }

  @objc func closeTab() { if let s = session, let i = sessions.firstIndex(where: { $0 === s }) { close(i) } else { Desk.close(editor.top) } }
  /// False when the file stays open, because someone wants to keep or save it first.
  @discardableResult func close(_ i: Int) -> Bool {
    guard sessions.indices.contains(i) else { return true }; let s = sessions[i], shared = s.isShared
    // A save that is under way decides what is left to lose. With the file in another tab too, nothing is lost.
    if !shared, s.own, s.exporting > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in guard let self, let k = self.sessions.firstIndex(where: { $0 === s }) else { return }; self.close(k) }; return true }
    if s === session { editor.endTrial() }     // text still being typed counts too
    if !shared, losing(s) {
      if s !== session { activate(i) } else if editor.host != nil { Desk.bring(editor) }     // show what this is about
      switch Safety.ask([s.title], quit: false, own: s.own) {
      case .stay: return false
      case .export: if s.own { editor.save { [weak self] in guard let self, let k = self.sessions.firstIndex(where: { $0 === s }) else { return }; self.close(k) } } else { editor.exportFile { [weak self] in guard let self, let k = self.sessions.firstIndex(where: { $0 === s }) else { return }; self.close(k) } }; return false
      case .delete: break
      case .keep: if !editor.safety.keep(s) { Safety.sayNotKept(s.title); return false } }
    }
    if let p = splits.first(where: { $0.partner === s }) { Desk.separate(p, in: editor, front: p.guest.browser.session) }
    let active = s === session, heir = place(tabPlan.heir(s.id)).map { sessions[$0] }; if active { stash() }
    if shared { if let p = s.page, let g = s.engine { g.sync { g.scene.loosenSteps(on: p) } } } else { editor.safety.forget(s); s.packClip(); s.engine?.stop(); s.engine = nil; s.undo.removeAllActions() }; s.page = nil; s.selected = []; sessions.removeAll { $0 === s }; groups.removeAll { g in !sessions.contains { $0.group == g.id } }; if !shared { closed.removeAll { $0 == s.url }; closed.append(s.url); editor.safety.dropDraft(s.url) }
    if active { if let heir { activate(heir) } else { emptied() } }; if editor.host != nil, sessions.isEmpty { Desk.part(editor) } else { showTabs() }; return true
  }
  /// Closing it now would lose something: changes that are neither exported nor undone.
  /// Undoing back past a save counts: the file has what was undone.
  func losing(_ s: Session) -> Bool { let here = s === session; return (here ? editor.unsaved : s.unsaved) && (s.savedAs != nil || (here ? editor.engine : s.engine)?.scene.doc.hasChanges == true) }
  @objc func reopenTab() { while let u = closed.popLast() { if FileManager.default.fileExists(atPath: u.path) { open(u); return } }; NSSound.beep() }
  private func turn(_ d: Int) { let b = editor.top.browser; guard let n = b.tabPlan.turn(editor.half.browser.session?.id, d), let x = b.strip.first(where: { $0.session.id == n }) else { return }; b.face(x.session) }
  @objc func nextTab() { turn(1) }
  @objc func previousTab() { turn(-1) }
  func goHome() { if let h = editor.host { h.browser.goHome() } else { emptied(); settle() } }
  private func emptied() { stash(); halve(); clearEditor(); editor.url = nil; editor.unsaved = false; editor.undo = FileUndo(); editor.titled(); editor.home(); showTabs(); tidy() }
  /// Waits for the pictures that are still being written.
  static func finish() { saver.sync {} }
  /// The Mac is short of memory. Everything that can be made again goes, also of the design in view; what is on screen stays there.
  private func short() {
    tidy(keep: 0, after: 0); editor.canvas.ease(); resting.short(); for s in sessions where s !== session && s.engine != nil { resting.away(s) }; let l = sessions.compactMap(\.engine) + (editor.engine.map { [$0] } ?? [])
    DispatchQueue.global(qos: .utility).async { l.forEach { $0.ease() }; malloc_zone_pressure_relief(nil, 0) } }
  /// Gives memory back. Unchanged files left alone for a while are put to sleep; the last one used stays awake a little longer.
  func tidy(keep: Int = 1, after: TimeInterval? = nil) {
    for s in sessions where s !== session || keep == 0 { s.places.lighten() }
    if after == nil { for s in sessions where s !== session && !s.canSleep && s.engine != nil { DispatchQueue.main.asyncAfter(deadline: .now() + Resting.after) { [weak self, weak s] in if let self, let s, s !== self.session { self.resting.away(s) } } } }
    let idle = sessions.filter { $0 !== session && $0.canSleep }.sorted { $0.lastSeen > $1.lastSeen }; var next: TimeInterval?, slept = false
    for (k, s) in idle.enumerated() {
      let limit = after ?? (k >= keep ? 0 : (s.engine?.scene.doc.message.count ?? 0) > 200 << 20 ? 20 : 60), left = limit - Date().timeIntervalSince(s.lastSeen)
      if left <= 0 { s.sleep(); slept = true } else { next = min(next ?? left, left) } }
    if slept { DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.5) { malloc_zone_pressure_relief(nil, 0) } }
    if let n = next { DispatchQueue.main.asyncAfter(deadline: .now() + n + 0.5) { [weak self] in self?.tidy() } }
  }
  /// Saves the place in the file, and a picture of it made from what is already on screen.
  func remember() {
    let e = editor, c = e.canvas; guard let u = e.url, e.engine != nil, c.page != nil, c.bounds.width > 10, showing == nil, !e.unsaved, e.engine?.scene.modes.look.isEmpty == true, e.engine?.scene.pagesMoved != true, let b = LastView.base(u) else { return }     // changes may still be thrown away, so they never end up in the picture
    let v = LastView(page: e.pageIndex, x: c.origin.x, y: c.origin.y, zoom: c.zoom); Self.saver.async { try? JSONEncoder().encode(v).write(to: b.appendingPathExtension("json")) }
    guard c.idle, !c.wires, let k = c.keep() else { return }
    Self.saver.async { guard let im = k.picture(), let d = CGImageDestinationCreateWithURL(b.appendingPathExtension("png") as CFURL, "public.png" as CFString, 1, nil) else { return }; CGImageDestinationAddImage(d, im, nil); CGImageDestinationFinalize(d) }
  }

  // Page progress, reported by Editor.load
  /// One of the page's own layers is there.
  func built(_ s: Session, _ index: Int) { if s === session, let g = s.goal, g.first == index { reach(s) } }
  func ready(_ s: Session) {
    guard s === session, let p = s.page else { return }
    editor.focusBoard.back(s)
    editor.modes.ready(); editor.fonts.look(); s.picture = nil; if s.goal != nil { reach(s) }; if !s.open.isEmpty { editor.steady("reopen") { [weak self] in guard let self, self.session === s, self.editor.canvas.page === p else { return }; self.reopen(s, p); self.listTop(s); s.open = [] } }; editor.canvas.names.changed()
  }
  private func reach(_ s: Session) {
    guard let g = s.goal, let e = s.engine, let p = s.page, let n = e.peek({ Session.find(g, in: p, $0) }) else { return }
    s.goal = nil; let fits = s.goalFits; s.goalFits = true; pickLayer(n); if fits { editor.bring(n) } }
  func pickLayer(_ n: Node) { editor.canvas.selected = n; editor.follow(n) }
  /// Brings a layer into view: a screen fills the view, a small layer keeps some of its surroundings.

  // Search
  func fileSearch(_ s: Session, _ g: Engine) -> (FileSearch, () -> Void) {
    let f = s.search ?? g.sync { FileSearch(g.scene) }; s.search = f; let stale = s.searchAt != editor.revision; s.searchAt = editor.revision
    return (f, { if !f.ready { f.prepare() }; if stale { g.sync { f.refresh() } } })
  }
  /// The list of pages and screens, over everything.
  @objc func goTo() {
    guard editor.ready, showing == nil, let s = session, let g = s.engine ?? editor.engine, let root = editor.root else { NSSound.beep(); return }
    if let p = Popup.current, let v = p.stage?.subviews.first as? SearchPanel { v.filter.index = 1; v.filter.pick(1); return }
    let (f, prep) = fileSearch(s, g), once = Once(prep), b = root.bounds, v = SearchPanel(f, pages: s.pages, current: editor.pageIndex, height: min(480, b.height - 110), queue: s.queue) { once.run() }
    v.goPage = { [weak self] in self?.goPage($0) }; v.goNode = { [weak self] in self?.go(to: $0) }; let top = root.isFlipped ? 60 : b.height - 60
    Popup.show(v, from: NSRect(x: b.midX - 280, y: top, width: 560, height: 0), in: root, focus: v.input) { [weak v] in v?.stop() }
  }
  /// Goes to a layer anywhere in the file, once the list of layers has been read.
  func visit(_ i: Int) {
    guard let s = session, let g = editor.engine else { return }; let (_, prep) = fileSearch(s, g)
    s.queue.async { prep(); DispatchQueue.main.async { [weak self] in guard let self, self.editor.engine === g else { return }; self.go(to: i) } }
  }
  private final class Once { var f: (() -> Void)?; init(_ f: @escaping () -> Void) { self.f = f }; func run() { f?(); f = nil } }
  @objc func searchFile() { editor.seek(replacing: false) }
  func goPage(_ i: Int) { guard i != editor.pageIndex else { return }; editor.pages.index = i; editor.changePage(i) }
  /// Shows a layer anywhere in the file, switching page if needed.
  func go(to i: Int) {
    guard let s = session, let g = editor.engine else { return }; let f = fileSearch(s, g).0
    guard f.ready, let p = f.page(i) else { NSSound.beep(); return }
    s.goal = f.path(i); s.goalFits = true
    if p != editor.pageIndex {
      // Go straight to the place, so its layers are read first.
      var view: LastView?; let c = editor.canvas
      if let top = s.goal?.first, let r = try? g.sync({ try g.scene.frame(top) }), !r.isNull, r.width > 0, r.height > 0 { let z = min(max(min((c.bounds.width - 80) / r.width, (c.bounds.height - 80) / r.height), 0.003), 1); view = LastView(page: p, x: r.midX - c.bounds.width / 2 / z, y: r.midY - c.bounds.height / 2 / z, zoom: z) }
      editor.pages.index = p; editor.changePage(p, view); return }
    if editor.found != nil { editor.found = nil; editor.search.value = ""; editor.layers.reloadData(); editor.showCount() }
    reach(s)
  }

  // Library
  func pickMode(_ i: Int) { layerViews.forEach { $0.isHidden = i != 0 || editor.seeking != nil }; editor.seeking?.isHidden = i != 0; library.isHidden = i == 0; if i > 0 { library.mode = i == 1 ? .components : .styles }; showLibrary(); editor.rail.update() }
  func refreshLibrary() { showLibrary() }
  private func showLibrary() {
    guard (mode.index ?? 0) > 0, let s = session, let g = editor.engine else { return }
    let d = s.library ?? { let d = LibraryData(); d.thumbs = Thumbs(g); s.library = d; return d }(); library.pages = s.pages; if library.data !== d { library.data = d }
    guard d.revision != editor.revision else { return }; d.revision = editor.revision
    let (f, prep) = fileSearch(s, g)
    s.queue.async { prep(); let c = g.sync { g.scene.heads }.isEmpty ? [] : g.scene.components(f)
      // A component in a section stands on the color of the section: https://help.figma.com/hc/en-us/articles/31010075634967
      let on = g.shared { _ in g.scene.grounds(c.map(\.node)) }.mapValues { NSColor(srgbRed: $0[0], green: $0[1], blue: $0[2], alpha: 1).seen(in: Desk.profile) }
      DispatchQueue.main.async { [weak self] in d.components = c; d.grounds = on; d.named = true; if self?.library.data === d { self?.library.show() } }     // no need to wait for the styles
      // Searching looks at the descriptions too: https://help.figma.com/hc/en-us/articles/7938814091287
      var told: [Int: String] = [:]; for k in stride(from: 0, to: c.count, by: 500) { g.shared { _ in told.merge(g.scene.notes(c[k..<min(c.count, k + 500)].map(\.node))) { a, _ in a } } }; let notes = told; DispatchQueue.main.async { d.notes = notes }
      let u = g.scene.componentUses { f in g.shared { _ in f() } }; var n: [Int: Int] = [:], no = Set<Int>(); for k in stride(from: 0, to: c.count, by: 1000) { g.shared { _ in for x in c[k..<min(c.count, k + 1000)] { let v = g.scene.copies(of: x.node, u); if v > 0 { n[x.node] = v } else if g.scene.isUnused(x.node, u) { no.insert(x.node) } } } }; let (counts, spare) = (n, no); DispatchQueue.main.async { [weak self] in d.uses = u; d.counts = counts; d.unused = spare; if self?.library.data === d { self?.library.show() } }
      g.run(urgent: true, keep: true) { let l = g.scene.library(); DispatchQueue.main.async { [weak self] in d.library = l; d.ready = true; if self?.library.data === d { self?.library.show() } } } }
  }

  // Panels
  /// Shows or hides what surrounds the canvas, keeping the design where it is on screen.
  func frame(panels: Bool, strip: Bool) {
    let c = editor.canvas, was = c.convert(NSPoint.zero, to: nil), top = editor.top.browser.shell; top.strip(strip); top.halves.solo = showing == nil || top.halves.other == nil ? nil : editor.host == nil ? shell.content : shell
    // They slide past the edge at their full size, so nothing inside them has to be laid out or drawn again.
    // Small: only the tools, and the properties while something is selected.
    let on = sides.indices.map { panels && (!slim || $0 == 0 || $0 != 1 && $0 != 3 && $0 < 5 && editor.canvas.selected != nil) }
    for (i, v) in sides.enumerated() { v.isHidden = !on[i] }; editor.slimHead.update()
    if sides.count > 2, let r = editor.root { for (i, a, d) in [(1, NSLayoutConstraint.Attribute.leading, -editor.leftWide.constant - Rail.wide - 1), (2, .trailing, editor.rightWide.constant + 1)] {
      r.constraints.first { $0.firstItem === sides[i] && $0.firstAttribute == a && $0.secondItem === r }?.constant = on[i] ? 0 : d } }
    top.layoutSubtreeIfNeeded(); let now = c.convert(NSPoint.zero, to: nil); c.origin.x += (now.x - was.x) / c.zoom; c.origin.y -= (now.y - was.y) / c.zoom; c.arrange()
  }
  @objc func togglePanels() { if let p = player { p.toggleUI(); return }; guard editor.ready, showing == nil else { return }; panelsHidden.toggle(); frame(panels: !panelsHidden, strip: true); editor.window.makeFirstResponder(editor.front)
    if panelsHidden, let r = editor.root { Toast.show("Panels hidden. Press \(KeyMap.label("⌘\\")) to bring them back.", .info, in: r) } else { Toast.clear() } }
  /// The design with as little as possible around it: the lists go, and the properties come with a selection.
  @objc func toggleSlim() { guard editor.ready, showing == nil else { return }; slim.toggle(); panelsHidden = false; frame(panels: true, strip: true); editor.window.makeFirstResponder(editor.front)
    Toast.clear() }
  /// Brings everything back, for what needs the panels.
  func wide() { guard slim || panelsHidden else { return }; slim = false; panelsHidden = false; frame(panels: true, strip: true) }
  /// After a new selection. The canvas doesn't change size under a finger that is still dragging.
  func trimmed() { guard slim, !panelsHidden, showing == nil, sides.count > 2, sides[2].isHidden != (editor.canvas.selected == nil) else { return }
    if NSEvent.pressedMouseButtons != 0 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in self?.trimmed() }; return }; frame(panels: true, strip: true) }
  @objc func nextPage() { if editor.ready, !editor.pages.step(1) { NSSound.beep() } }
  @objc func previousPage() { if editor.ready, !editor.pages.step(-1) { NSSound.beep() } }

  /// Keys that browse. Runs before the editor's own.
  func key(_ e: NSEvent) -> Bool {
    if showing != nil { return presentKey(e) }; if editor.modes.key(e) { return true }
    if e.keyCode == 49, e.modifierFlags.intersection([.command, .option, .control, .shift]) == .shift { previewPrototype(); return true }
    let f = e.modifierFlags.intersection([.command, .option, .control, .shift]), c = e.charactersIgnoringModifiers ?? ""
    switch e.keyCode {
    case 121 where f.isEmpty: nextPage(); return true
    case 116 where f.isEmpty: previousPage(); return true
    case 48 where f == .control: nextTab(); return true
    case 48 where f == [.control, .shift]: previousTab(); return true
    default: break }
    if f == .option, let i = [18: 0, 19: 1][Int(e.keyCode)] { look(i); return true }
    if f.isEmpty || f == .shift { if c.lowercased() == "n" { screen(f == .shift ? -1 : 1); return true }; }
    if f == [.control, .shift], e.keyCode == 44 { shortcuts(); return true }
    return false
  }
  /// "Press ⌘1 to open the file browser, and ⌘2, 3, 4 to open subsequent tabs": Figma's release notes.
  @objc func pickTab(_ i: NSMenuItem) { let b = editor.top.browser; if i.tag == 1 { b.goHome() } else { b.pick(i.tag == 9 ? b.strip.count - 1 : i.tag - 2) } }
  @objc func validateMenuItem(_ i: NSMenuItem) -> Bool {
    guard let a = i.action else { return true }; if player != nil, !Self.whilePlaying.contains(a), a != #selector(pickTab(_:)) { return false }
    let tabs = editor.top.browser.strip.count
    switch a {
    case #selector(hotspotHints): return player != nil || preview != nil
    case #selector(flipTabs): i.state = Prefs.tabsPresenting ? .on : .off; return true
    case #selector(Editor.flipIcons): i.state = Prefs.icons ? .on : .off; return editor.ready
    case #selector(pickTab(_:)): return i.tag == 1 || (i.tag == 9 ? tabs > 0 : i.tag <= tabs + 1)
    case #selector(nextTab), #selector(previousTab): return tabs > 1 || session == nil && tabs > 0
    case #selector(reopenTab): return !closed.isEmpty
    case #selector(tabToWindow): return session != nil && tabs > 1
    case #selector(separateTabs): return editor.top.browser.split != nil
    case #selector(splitTab): let b = editor.top.browser; return b.split == nil && b.session != nil && b.session?.problem == nil
    case #selector(searchFile), #selector(goTo), #selector(lookFile), #selector(lookAssets), #selector(lookStyles), #selector(togglePanels), #selector(toggleSlim), #selector(play), #selector(previewPrototype), #selector(present), #selector(nextScreen), #selector(previousScreen), #selector(nextPage), #selector(previousPage): return editor.ready || player != nil
    default: return true } }
  func menus(_ bar: NSMenu) {
    func item(_ m: NSMenu, _ t: String, _ a: Selector, _ k: String = "", _ f: NSEvent.ModifierFlags = .command, at: Int? = nil) { let i = NSMenuItem(title: t, action: a, keyEquivalent: k); i.keyEquivalentModifierMask = f; i.target = self; if let at { m.insertItem(i, at: at) } else { m.addItem(i) } }
    func key(_ v: Int) -> String { String(UnicodeScalar(UInt16(v))!) }
    let file = bar.items.first { $0.submenu?.title == "File" }?.submenu, edit = bar.items.first { $0.submenu?.title == "Edit" }?.submenu, view = bar.items.first { $0.submenu?.title == "View" }?.submenu
    if let m = file { m.addItem(.separator()); item(m, "Close Tab", #selector(closeTab), "w"); item(m, "Reopen Closed Tab", #selector(reopenTab), "t", [.command, .shift]) }
    if let m = edit { m.addItem(.separator()); item(m, "Find…", #selector(searchFile), "f") }
    if let m = view { let i = NSMenuItem(title: "Inspect", action: #selector(Handover.toggle), keyEquivalent: "i"); i.keyEquivalentModifierMask = [.command, .option]; i.target = editor.handover; m.insertItem(i, at: 0); m.insertItem(.separator(), at: 0); item(m, "Preview", #selector(previewPrototype), at: 0); item(m, "Present", #selector(play), "\r", [.command, .option], at: 1); editor.modes.menus(m); item(m, "Show Full Screen", #selector(present), at: 2); item(m, "Always Show Tabs When Presenting", #selector(flipTabs), at: 3); item(m, "Show Hotspot Hints", #selector(hotspotHints), at: 3); item(m, "Minimize UI", #selector(toggleSlim), "\\", [.command, .shift], at: 0); item(m, "Show/Hide UI", #selector(togglePanels), "\\", at: 0) }
    let go = NSMenu(title: "Go"); item(go, "Go to Page or Screen…", #selector(goTo), "p"); go.addItem(.separator())
    // Plain keys are handled on the canvas, so they stay free for typing. Here they are only shown in the shortcut sheet.
    item(go, "Next frame", #selector(nextScreen)); item(go, "Previous frame", #selector(previousScreen)); item(go, "Next page", #selector(nextPage)); item(go, "Previous page", #selector(previousPage)); go.addItem(.separator())
    item(go, "Next Tab", #selector(nextTab), "\t", .control); item(go, "Previous Tab", #selector(previousTab), "\t", [.control, .shift])
    let tabs = NSMenu(title: "Go to Tab"); for n in 1...9 { item(tabs, n == 1 ? "Home" : n == 9 ? "Last Tab" : "Tab \(n - 1)", #selector(pickTab(_:)), "\(n)"); tabs.items.last!.tag = n }; let t = NSMenuItem(title: "Go to Tab", action: nil, keyEquivalent: ""); t.submenu = tabs; go.addItem(t)
    let h = NSMenuItem(); h.submenu = go; bar.addItem(h)
    let win = NSMenu(title: "Window"), wi = NSMenuItem(); wi.submenu = win; item(win, "New Window", #selector(newWindow)); item(win, "Move Tab to New Window", #selector(tabToWindow)); item(win, "Open in Split Tab", #selector(splitTab)); item(win, "Separate Tabs", #selector(separateTabs)); for (t, a, k) in [("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"), ("Zoom", #selector(NSWindow.performZoom(_:)), "")] { win.addItem(withTitle: t, action: a, keyEquivalent: k) }; bar.addItem(wi)
    let help = NSMenu(title: "Help"); item(help, "Keyboard shortcuts", #selector(shortcuts), "?", [.control, .shift]); let q = NSMenuItem(); q.submenu = help; bar.addItem(q)
  }
}
