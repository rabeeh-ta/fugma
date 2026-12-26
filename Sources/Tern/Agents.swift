import AppKit
import AgentKit
import FigCodec

/// How much an agent may do. Read from the settings on every call, so the menu always has the last word.
enum Access: String, CaseIterable {
  case off, read, write
  var title: String { ["off": "Off", "read": "Read only", "write": "Read and write"][rawValue]! }
  /// TERN_SETTINGS=<name> keeps test runs out of the person's own settings.
  private static let store = ProcessInfo.processInfo.environment["TERN_SETTINGS"].flatMap(UserDefaults.init(suiteName:)) ?? .standard
  static var current: Access { get { store.string(forKey: "agentAccess").flatMap(Access.init) ?? .off } set { store.set(newValue.rawValue, forKey: "agentAccess") } }
  static let refusal = "Agent access is off in \(appName), so nothing can be read or changed. Only the person can turn it on: in \(appName)'s menu bar, choose \(appName), Agent Access, then Read only or Read and write. Ask them to do that, then try again."
}

/// One agent in the file. Main thread only.
final class Agent {
  let session: String, name: String, color: NSColor, mark: AgentMark
  var lines = 0, busy = false, doing = "Joined", page = -1, file = 0, spot: CGRect?, last = Date()
  init(_ s: String, _ n: String, _ c: NSColor) { session = s; name = n; color = c; mark = AgentMark(n, c) }
}

/// Lets agents on this Mac join the open file. Tern only listens here: it never contacts anything itself.
final class Agents: NSObject, NSMenuDelegate {
  /// Agents work with the file the person has in front.
  var editor: Editor { Desk.front }
  private(set) var here: [Agent] = []
  private var away: [String: String] = [:]     // sessions the person disconnected
  private var sockets: [Int32: String] = [:], listening: Int32 = -1, trouble: String?
  let menu = NSMenu(title: "Agent Access")
  private static let limit = 24
  // No gold or yellow, and nothing near Tern's own green selection.
  private static let colors = [UI.c(112, 72, 190), UI.c(30, 98, 200), UI.c(184, 44, 100), UI.c(70, 84, 110), UI.c(150, 62, 34), UI.c(142, 50, 146)]
  lazy var edits = AgentEdits(self)

  override init() { super.init(); menu.delegate = self; menu.autoenablesItems = false }
  private func refresh() { for e in Desk.editors { e.agentChips.update() } }
  /// Another window is in front: the cursors go to its canvas.
  func change() { for a in here { a.mark.removeFromSuperlayer(); editor.canvas.layer?.addSublayer(a.mark) }; place(); refresh() }
  /// Every window's menu bar has one of its own, all with the same in them.
  func menuItem() -> NSMenuItem { let i = NSMenuItem(title: "Agent Access", action: nil, keyEquivalent: ""), m = NSMenu(title: "Agent Access"); m.delegate = self; m.autoenablesItems = false; i.submenu = m; return i }
  func owns(_ m: NSMenu?) -> Bool { m?.delegate === self }

  // Listening
  func start() {
    let dir = Wire.folder.path, pid = getpid(), path = Wire.path(pid)
    do {
      try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
      var s = stat(); guard lstat(dir, &s) == 0, s.st_mode & S_IFMT == S_IFDIR, s.st_uid == geteuid(), chmod(dir, 0o700) == 0 else { throw POSIXError(.EPERM) }
      for p in Wire.sockets() where p != pid { if let fd = Wire.connect(p) { close(fd) } else if kill(p, 0) != 0, errno == ESRCH { unlink(Wire.path(p)) } }     // left by a crash
      unlink(path)
      guard let a = Wire.address(path) else { throw POSIXError(.ENAMETOOLONG) }
      listening = socket(AF_UNIX, SOCK_STREAM, 0)
      guard listening >= 0, Wire.withAddress(a, { Darwin.bind(listening, $0, $1) }) == 0, chmod(path, 0o600) == 0, listen(listening, 16) == 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
      _ = fcntl(listening, F_SETFD, FD_CLOEXEC)
    } catch { trouble = error.localizedDescription; if listening >= 0 { close(listening); listening = -1 }; return }
    NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { _ in unlink(path) }
    let fd = listening
    thread { [weak self] in
      while true {
        let c = accept(fd, nil, nil)
        if c < 0 { if errno == EBADF || errno == EINVAL { return }; usleep(100_000); continue }
        guard Wire.sameUser(c) else { close(c); continue }
        Wire.prepare(c, wait: 20)
        self?.thread { self?.serve(c) }
      } }
  }
  private func thread(_ f: @escaping () -> Void) { let t = Thread { f() }; t.stackSize = 16 << 20; t.qualityOfService = .userInitiated; t.start() }     // deep designs need a deep stack

  /// One connection, on its own thread. Anything it asks of the app goes through the main thread.
  private func serve(_ fd: Int32) {
    var session: String?, seen = 0
    let room = DispatchQueue.main.sync { () -> Bool in guard sockets.count < Self.limit else { return false }; sockets[fd] = ""; return true }
    guard room else { Wire.send(fd, Wire.failure(nil, -32000, "Too many agents are connected to \(appName).")); close(fd); return }
    let lines = LineReader(fd, limit: Wire.requestLimit)
    reading: while true {
      switch lines.next() {
      case .closed: break reading
      case .tooLong: Wire.send(fd, Wire.failure(nil, -32600, "That request is larger than \(Wire.requestLimit >> 20) MB.")); break reading
      case .line(let d):
        let ok = autoreleasepool { () -> Bool in
          guard let o = (try? JSONSerialization.jsonObject(with: d)) as? JSON, let method = o["method"] as? String else { return Wire.send(fd, Wire.failure(nil, -32700, "Not a JSON-RPC request")) }
          let p = o["params"] as? JSON ?? [:], id = o["id"]
          switch method {
          case "status": return Wire.send(fd, Wire.reply(id, DispatchQueue.main.sync { status() }))
          case "join":
            let s = String((p["session"] as? String ?? UUID().uuidString).prefix(200)), name = Wire.displayName(p["name"] as? String ?? "")
            guard Access.current != .off else { return Wire.send(fd, Wire.failure(id, -32001, Access.refusal)) }
            if let no = DispatchQueue.main.sync(execute: { join(fd, s, name, was: session) }) { return Wire.send(fd, Wire.failure(id, -32002, no)) }
            session = s; return Wire.send(fd, Wire.reply(id, [:]))
          case "call":
            guard let s = session else { return Wire.send(fd, Wire.failure(id, -32600, "Send join first")) }
            return Wire.send(fd, Wire.reply(id, call(s, p["name"] as? String ?? "", p["arguments"] as? JSON ?? [:], &seen)))
          default: return Wire.send(fd, Wire.failure(id, -32601, "Unknown method")) }
        }
        if !ok { break reading }
      } }
    DispatchQueue.main.sync { sockets[fd] = nil; if let session { left(session) } }
    close(fd)
  }

  /// Main thread. Every tab has its own number, so ids from one file are never used in another.
  private func document() -> (engine: Engine, id: Int)? {
    guard let e = editor.engine, editor.canvas.page != nil, let s = editor.browser.session else { return nil }; return (e, s.id) }
  private var file: Int { editor.browser.session?.id ?? 0 }
  private func inView(_ a: Agent) -> Bool { a.spot != nil && a.file == file && a.page == editor.pageIndex && editor.engine != nil }
  private var fileName: String { editor.url?.deletingPathExtension().lastPathComponent ?? "" }
  private func fileID(_ n: Int) -> String { "\(getpid())-\(n)" }
  private func status() -> JSON {
    guard Access.current != .off else { return ["access": "off", "message": Access.refusal] }
    guard let d = document() else { return ["access": Access.current.rawValue] }
    return ["access": Access.current.rawValue, "file_id": fileID(d.id), "name": fileName]
  }
  private func join(_ fd: Int32, _ s: String, _ name: String, was: String?) -> String? {
    if let n = away[s] { return "The person disconnected \(n) from \(appName). Stop using \(appName) unless they ask you to carry on; they can let you back in from the Agent Access menu." }
    let known = here.first { $0.session == s }
    if let was, was == s, known != nil { return nil }
    if let was, was != s { left(was) }
    let a = known ?? {
      let used = here.map(\.color), names = Set(here.map(\.name)); var n = name, k = 2; while names.contains(n) { n = "\(name) \(k)"; k += 1 }
      let a = Agent(s, n, Self.colors.first { !used.contains($0) } ?? Self.colors[here.count % Self.colors.count])
      here.append(a); editor.canvas.layer?.addSublayer(a.mark); return a }()
    a.lines += 1; sockets[fd] = s; refresh(); return nil
  }
  private func left(_ s: String) {
    guard let a = here.first(where: { $0.session == s }) else { return }
    a.lines -= 1; guard a.lines <= 0 else { return }
    // Single calls come and go, so they stay visible for a moment.
    if s.hasPrefix("cli:") { DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self, weak a] in if let a, a.lines <= 0 { self?.remove(a) } } } else { remove(a) }
  }
  private func remove(_ a: Agent) { a.mark.removeFromSuperlayer(); here.removeAll { $0 === a }; refresh() }

  // Calls
  private func call(_ session: String, _ name: String, _ given: JSON, _ seen: inout Int) -> JSON {
    func no(_ s: String) -> JSON { Wire.text(s, error: true) }
    guard Access.current != .off else { return no(Access.refusal) }
    guard let tool = Tool.named[name] else { return no("There is no tool called \(name.prefix(80)).") }
    if tool.writes, Access.current != .write { return no(AgentEdits.readOnly) }
    if let e = problem(given, tool.schema) { return no("\(name): \(e)." + (tool.writes ? " Nothing was changed." : "")) }
    guard let (agent, doc) = DispatchQueue.main.sync(execute: { here.first { $0.session == session }.map { ($0, document()) } }) else { return no(away(session)) }
    guard let doc else { return no("No file is open in \(appName). Ask the person to open a .fig file.") }
    var args = given; let file = args.removeValue(forKey: "file") as? String
    if let file, file != fileID(doc.id) { return no("The person isn't looking at that file now, so it can't be read or changed. Call list_open_files to see which one they have in front.") }
    if seen != 0, seen != doc.id, name != "get_file", file == nil { return no("The person switched to a different file since your last call, so ids you have may not match. Call get_file to see which one, then carry on.") }
    seen = doc.id
    DispatchQueue.main.async { agent.busy = true; self.refresh() }
    defer { DispatchQueue.main.async { agent.busy = false; agent.last = Date(); self.refresh() } }
    do {
      if tool.writes { return try edits.run(agent, doc.engine, name, args) }
      return try AgentReads(self, agent, doc.engine).run(name, args)
    } catch let e as AgentRefusal { return no(e.text) } catch { return no("\(appName) couldn't do that (\(error)).") }
  }
  private func away(_ s: String) -> String { DispatchQueue.main.sync { self.away[s] } != nil ? "The person disconnected you from \(appName). Stop using it unless they ask you to carry on." : "Not joined." }
  func fileInfo(_ e: Engine) -> JSON { DispatchQueue.main.sync { ["file_id": fileID(file), "name": fileName, "access": Access.current == .write ? "read and write" : "read only", "unsaved_changes": editor.unsaved] } }

  /// Shows where an agent is working. Any thread.
  func show(_ a: Agent, _ doing: String, page: Int = -1, _ boxes: [CGRect] = []) {
    DispatchQueue.main.async { [self] in
      a.doing = doing; a.last = Date()
      if let b = boxes.last { a.page = page; a.file = file; a.spot = b; a.mark.point(boxes); place(a, glide: true) }
      refresh() }
  }
  func place() { for a in here { place(a, glide: false) } }
  private func place(_ a: Agent, glide: Bool) { let c = editor.canvas; a.mark.place(origin: c.origin, zoom: c.zoom, visible: inView(a), glide: glide) }

  // Menu
  func menuNeedsUpdate(_ m: NSMenu) { build(m) }
  func build(_ m: NSMenu) {
    m.removeAllItems(); m.autoenablesItems = false
    func item(_ t: String, _ a: Selector?, _ o: Any? = nil, in n: NSMenu? = nil) -> NSMenuItem { let i = (n ?? m).addItem(withTitle: t, action: a, keyEquivalent: ""); i.target = self; i.representedObject = o; i.isEnabled = a != nil; return i }
    if let trouble { _ = item("Agents can't connect: \(trouble)", nil); m.addItem(.separator()) }
    for a in Access.allCases { item(a.title, #selector(choose), a.rawValue).state = a == Access.current ? .on : .off }
    m.addItem(.separator())
    if here.isEmpty { _ = item(Access.current == .off ? "Agents can't join while this is off" : "No agents connected", nil) }
    for a in here {
      let i = item(a.name, #selector(nothing)), s = NSMenu(); s.autoenablesItems = false; i.submenu = s
      i.image = NSImage(size: NSSize(width: 10, height: 10), flipped: false) { r in a.color.setFill(); NSBezierPath(ovalIn: r).fill(); return true }
      _ = item(a.doing, nil, in: s); s.addItem(.separator())
      item("Go to \(a.name)", #selector(follow), a.session, in: s).isEnabled = inView(a)
      _ = item("Disconnect", #selector(disconnect), a.session, in: s)
    }
    for (s, n) in away.sorted(by: { $0.value < $1.value }) { _ = item("Let \(n) Back In", #selector(allow), s) }
    m.addItem(.separator())
    _ = item("Copy Setup Command for Claude Code", #selector(copySetup), "claude mcp add --scope user \(appName.lowercased()) -- "); _ = item("Copy Setup Command for Codex", #selector(copySetup), "codex mcp add \(appName.lowercased()) -- ")
  }
  /// The same choices in Tern's own menu, opened from the chip.
  func entries() -> [MenuEntry] {
    var o = [MenuEntry.header("Agent access")] + Access.allCases.map { a in MenuEntry(a.title, checked: a == Access.current) { [weak self] in self?.set(a) } }
    for a in here { o += [.separator, .header("\(a.name) · \(a.doing)"),
      MenuEntry("Go to \(a.name)", icon: "scope", enabled: inView(a)) { [weak self, weak a] in if let a { self?.go(a) } },
      MenuEntry("Disconnect", icon: "xmark.circle", destructive: true) { [weak self, weak a] in if let a { self?.cut(a) } }] }
    if !away.isEmpty { o.append(.separator) }
    return o + away.sorted { $0.value < $1.value }.map { s, n in MenuEntry("Let \(n) back in", icon: "arrow.uturn.backward") { [weak self] in self?.away[s] = nil } }
  }
  @objc private func nothing() {}
  @objc private func choose(_ i: NSMenuItem) {
    if let a = (i.representedObject as? String).flatMap(Access.init) { set(a) } }
  func set(_ a: Access) { Access.current = a; if a == .off { here.forEach(remove) }; refresh(); editor.rail.update() }
  private func agent(_ i: NSMenuItem) -> Agent? { here.first { $0.session == i.representedObject as? String } }
  @objc private func follow(_ i: NSMenuItem) { if let a = agent(i) { go(a) } }
  private func go(_ a: Agent) { if let b = a.spot { editor.canvas.fit(b.insetBy(dx: -60, dy: -60)) } }
  @objc private func disconnect(_ i: NSMenuItem) { if let a = agent(i) { cut(a) } }
  private func cut(_ a: Agent) { away[a.session] = a.name; for (fd, q) in sockets where q == a.session { shutdown(fd, SHUT_RD) }; remove(a) }
  @objc private func allow(_ i: NSMenuItem) { if let s = i.representedObject as? String { away[s] = nil } }
  static var helper: String { Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/tern-mcp").path }
  static func setup(_ c: String) -> String { c + "'" + helper.replacingOccurrences(of: "'", with: "'\\''") + "'" }
  @objc private func copySetup(_ i: NSMenuItem) {
    guard let c = i.representedObject as? String else { return }
    NSPasteboard.general.clearContents(); NSPasteboard.general.setString(Self.setup(c), forType: .string)
    if let r = editor.root, editor.ready { Toast.show("Copied. Paste it into Terminal and press Return.", .done, in: r) }
  }
  func pick(_ title: String) -> Bool {     // used by the test driver
    build(menu); func find(_ m: NSMenu) -> NSMenuItem? { for i in m.items { if i.title == title { return i }; if let s = i.submenu, let k = find(s) { return k } }; return nil }
    guard let i = find(menu), i.isEnabled, let a = i.action else { return false }; NSApp.sendAction(a, to: i.target, from: i); return true
  }
}

struct AgentRefusal: Error { let text: String; init(_ t: String) { text = t } }

extension Editor {
  /// Undo and Redo say what they will change and who changed it. Nil for any other menu item.
  func undoItem(_ i: NSMenuItem) -> Bool? {
    // While typing they are about the letters, also in a file where nothing else was changed yet.
    if let t = texting, i.action == #selector(undoEdit) || i.action == #selector(redoEdit) { let on = i.action == #selector(undoEdit); i.title = on ? "Undo" : "Redo"; return on ? t.canGoBack : t.canGoForward }
    if onlyLooks, i.action == #selector(undoEdit) || i.action == #selector(redoEdit), !mayTakeBack(again: i.action == #selector(redoEdit)) { i.title = i.action == #selector(undoEdit) ? "Undo" : "Redo"; return false }
    if i.action == #selector(undoEdit) { i.title = undo.undoMenuItemTitle; return undo.canUndo }
    if i.action == #selector(redoEdit) { i.title = undo.redoMenuItemTitle; return undo.canRedo }
    return nil }
}
