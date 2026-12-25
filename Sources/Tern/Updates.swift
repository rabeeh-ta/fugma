import AppKit
import CryptoKit

/// Looks on GitHub for a newer version, fetches it, checks it, and puts it in place of this app while it restarts.
/// Nothing about the person or their designs is sent: it only reads the public release page.
final class Updates {
  struct Release: Equatable { var version: String, file: URL, size: Int, sha: String }
  enum State: Equatable { case idle, looking, latest, found(Release), fetching(Release), ready(Release), failed(String) }
  struct Trouble: Error { let text: String; init(_ t: String) { text = t } }
  private var editor: Editor { Desk.front }
  private(set) var state = State.idle { didSet { if state != oldValue { show(); changed() } } }
  /// The settings listen while they are open.
  var changed: () -> Void = {}
  private let queue = DispatchQueue(label: "tern.updates", qos: .utility)
  private var staged: URL?, restart: Date?, timer: Timer?

  static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
  static var automatic: Bool { get { Share.store.object(forKey: "looksForUpdates") as? Bool ?? true } set { Share.store.set(newValue, forKey: "looksForUpdates") } }
  /// Test runs, which have settings of their own, may read a release from somewhere else.
  private static let trial = ProcessInfo.processInfo.environment["TERN_SETTINGS"] == nil ? nil : ProcessInfo.processInfo.environment["TERN_UPDATES"].flatMap(URL.init(string:))
  private static let source = trial ?? URL(string: "https://api.github.com/repos/rabeeh-ta/fugma/releases/latest")!
  static let page = URL(string: "https://github.com/rabeeh-ta/fugma/releases/latest")!

  // Looking
  /// Called once at the start: looks now and then, never more than once a day, and never in the way of opening a design.
  func start() {
    if let v = Share.store.string(forKey: "updatedFrom") { Share.store.removeObject(forKey: "updatedFrom")
      if v != Self.version { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.say("\(appName) is now version \(Self.version)", .done) } } }
    guard !Driver.hidden else { return }
    DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in self?.glance() }
    timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in self?.glance() }; timer?.tolerance = 600
  }
  private func glance() {
    guard Self.automatic, state == .idle || state == .latest, Date().timeIntervalSince1970 - Share.store.double(forKey: "lookedForUpdates") > 86400 else { return }
    look(quiet: true)
  }
  func look(quiet: Bool = false) {
    switch state { case .looking, .fetching, .ready: return; default: break }
    state = .looking; var r = URLRequest(url: Self.source, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15); r.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
    URLSession.shared.dataTask(with: r) { [weak self] d, a, _ in
      let answer = Result { () throws -> Release? in guard (a as? HTTPURLResponse)?.statusCode == 200, let d else { throw Trouble("Couldn’t look for updates. Check your internet connection.") }; return try Self.read(d, trial: Self.trial != nil) }
      DispatchQueue.main.async { guard let self else { return }
        switch answer {
        case .success(let r): Share.store.set(Date().timeIntervalSince1970, forKey: "lookedForUpdates")
          if let r, Self.newer(r.version, than: Self.version) { self.state = .found(r) } else { self.state = .latest }
        case .failure(let e): self.state = quiet ? .idle : .failed((e as? Trouble)?.text ?? "Couldn’t look for updates.") } }
    }.resume()
  }
  /// "0.10" is newer than "0.9".
  static func newer(_ a: String, than b: String) -> Bool { a.compare(b, options: .numeric) == .orderedDescending }
  /// The release in GitHub's answer. Only a finished one with a disk image on GitHub and its checksum counts.
  static func read(_ d: Data, trial: Bool = false) throws -> Release? {
    struct Answer: Decodable { struct Asset: Decodable { let name: String, size: Int, digest: String?, browser_download_url: URL }; let tag_name: String, draft: Bool, prerelease: Bool, assets: [Asset] }
    guard let a = try? JSONDecoder().decode(Answer.self, from: d) else { throw Trouble("Couldn’t read the answer from GitHub. Try again later.") }
    guard !a.draft, !a.prerelease, a.tag_name.range(of: #"^v[0-9]+(\.[0-9]+)*$"#, options: .regularExpression) != nil else { return nil }
    guard let f = a.assets.first(where: { $0.name == "Fugma.dmg" }), let s = f.digest, s.range(of: "^sha256:[0-9a-f]{64}$", options: .regularExpression) != nil, f.size > 0, f.size < 500_000_000 else { return nil }
    let u = f.browser_download_url; guard trial || u.scheme == "https" && u.host == "github.com" && u.path.hasPrefix("/rabeeh-ta/fugma/") else { return nil }
    return Release(version: String(a.tag_name.dropFirst()), file: u, size: f.size, sha: String(s.dropFirst(7)))
  }

  // Fetching
  func fetch() {
    guard case .found(let r) = state else { return }
    if let why = Self.obstacle() { say(why, .problem, page: true); return }
    state = .fetching(r); let app = Bundle.main.bundleURL, old = staged; staged = nil
    URLSession.shared.downloadTask(with: URLRequest(url: r.file, timeoutInterval: 60)) { [weak self] f, a, _ in
      let made = Result { () throws -> URL in
        guard (a as? HTTPURLResponse)?.statusCode == 200, let f else { throw Trouble("The download didn’t finish. Try again.") }
        if let old { try? FileManager.default.removeItem(at: old.deletingLastPathComponent()) }
        return try Self.unpack(f, r, beside: app) }
      DispatchQueue.main.async { guard let self else { return }
        switch made {
        case .success(let u): self.staged = u; self.state = .ready(r); self.relaunch()
        case .failure(let e): let t = (e as? Trouble)?.text ?? "The update couldn’t be prepared. Nothing was changed."; self.state = .found(r); self.say(t, .problem, page: true) } }
    }.resume()
  }
  /// Why this copy can't be replaced, if so.
  static func obstacle(_ app: URL = Bundle.main.bundleURL) -> String? {
    if app.path.contains("/AppTranslocation/") || app.path.hasPrefix("/Volumes/") { return "Move \(appName) to the Applications folder first, then update." }
    if app.pathExtension != "app" || !FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path) { return "\(appName) can’t replace itself in this folder. Download the new version instead." }
    return nil
  }
  /// Checks the disk image and copies the app out of it, onto the disk where this app is. Runs away from the main thread.
  private static func unpack(_ image: URL, _ r: Release, beside app: URL) throws -> URL {
    let m = FileManager.default, bad = Trouble("The download was damaged, so nothing was changed. Try again.")
    let d = try Data(contentsOf: image, options: .mappedIfSafe); guard d.count == r.size, SHA256.hash(data: d).map({ String(format: "%02x", $0) }).joined() == r.sha else { throw bad }
    let place = try m.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true); var done = false; defer { if !done { try? m.removeItem(at: place) } }
    let dmg = place.appendingPathComponent("new.dmg"), disk = place.appendingPathComponent("disk"), out = place.appendingPathComponent(app.lastPathComponent)
    try m.copyItem(at: image, to: dmg); try m.createDirectory(at: disk, withIntermediateDirectories: false)
    guard run("/usr/bin/hdiutil", "attach", "-quiet", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", disk.path, dmg.path) else { throw bad }
    let copied = run("/usr/bin/ditto", disk.appendingPathComponent("Fugma.app").path, out.path)
    if !run("/usr/bin/hdiutil", "detach", "-quiet", disk.path) { _ = run("/usr/bin/hdiutil", "detach", "-quiet", "-force", disk.path) }
    let info = NSDictionary(contentsOf: out.appendingPathComponent("Contents/Info.plist"))
    guard copied, info?["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier, info?["CFBundleShortVersionString"] as? String == r.version, sameMaker(out) else { throw bad }
    if let need = info?["LSMinimumSystemVersion"] as? String { let v = ProcessInfo.processInfo.operatingSystemVersion; if newer(need, than: "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)") { throw Trouble("Version \(r.version) needs macOS \(need) or later.") } }
    try? m.removeItem(at: dmg); done = true; return out
  }
  /// Whole, and signed with the same key as this copy. That is also what lets macOS carry the person's permissions over.
  static func sameMaker(_ app: URL) -> Bool {
    var me: SecCode?, still: SecStaticCode?, rule: SecRequirement?, new: SecStaticCode?
    guard SecCodeCopySelf([], &me) == errSecSuccess, let me, SecCodeCopyStaticCode(me, [], &still) == errSecSuccess, let still, SecCodeCopyDesignatedRequirement(still, [], &rule) == errSecSuccess, let rule,
      SecStaticCodeCreateWithPath(app as CFURL, [], &new) == errSecSuccess, let new else { return false }
    return SecStaticCodeCheckValidity(new, SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode), rule) == errSecSuccess
  }
  @discardableResult private static func run(_ tool: String, _ a: String...) -> Bool {
    let p = Process(); p.executableURL = URL(fileURLWithPath: tool); p.arguments = a; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return false }; p.waitUntilExit(); return p.terminationStatus == 0 }

  // Restarting
  /// Quits as usual, so unsaved changes are asked about first. Cancelling leaves the new version waiting.
  func relaunch() { guard case .ready = state else { return }; restart = Date(); NSApp.terminate(nil) }
  /// The last thing before the app goes: the new version takes its place, and the old one comes back if that fails.
  func finish() {
    guard case .ready = state, let new = staged else { return }
    let m = FileManager.default, app = Bundle.main.bundleURL, old = new.deletingLastPathComponent().appendingPathComponent("old.app"); guard m.fileExists(atPath: new.path) else { return }
    do { try m.moveItem(at: app, to: old) } catch { return }
    do { try m.moveItem(at: new, to: app) } catch { try? m.moveItem(at: old, to: app); return }
    try? m.removeItem(at: new.deletingLastPathComponent()); Share.store.set(Self.version, forKey: "updatedFrom")
    // Saving on the way out can take a while, but a restart asked for long ago is no longer wanted.
    guard let restart, Date().timeIntervalSince(restart) < 600 else { return }
    Share.store.set(true, forKey: "reopensOnce"); Share.store.synchronize()
    // Test runs stay out of the person's settings after the restart too.
    let keep = ProcessInfo.processInfo.environment.filter { $0.key.hasPrefix("TERN_") }.flatMap { ["--env", "\($0.key)=\($0.value)"] }
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.arguments = ["-c", "n=0; while kill -0 \"$1\" 2>/dev/null && [ $n -lt 300 ]; do sleep 0.1; n=$((n+1)); done; shift; exec /usr/bin/open \"$@\"", "sh", "\(ProcessInfo.processInfo.processIdentifier)", app.path] + keep; try? p.run()
  }
  /// The designs that were open come back after an update, whatever the settings say.
  static func reopens() -> Bool { let b = Share.store.bool(forKey: "reopensOnce"); if b { Share.store.removeObject(forKey: "reopensOnce") }; return b }

  // Showing
  var button: (title: String, help: String, on: Bool)? {
    switch state {
    case .found(let r): return ("Update", "Get \(appName) \(r.version) and restart", true)
    case .fetching: return ("Updating…", "Getting the new version", false)
    case .ready(let r): return ("Restart", "Restart to use \(appName) \(r.version)", true)
    default: return nil }
  }
  var line: String {
    switch state {
    case .idle: return "Version \(Self.version)"
    case .looking: return "Looking for updates…"
    case .latest: return "Version \(Self.version) is the latest."
    case .found(let r): return "Version \(r.version) is available. You have \(Self.version)."
    case .fetching(let r): return "Getting version \(r.version)…"
    case .ready(let r): return "Version \(r.version) is ready. It starts when \(appName) restarts."
    case .failed(let t): return t }
  }
  func press() { switch state { case .found: fetch(); case .ready: relaunch(); default: look() } }
  /// The button stands in every window.
  func show() { for e in Desk.editors { let b = e.browser.shell.update!; b.isHidden = button == nil; if let x = button { b.title = x.title; b.toolTip = x.help; b.isEnabled = x.on; b.setAccessibilityLabel(x.title) } } }
  private func say(_ t: String, _ k: Toast.Kind, page: Bool = false) {
    guard let v = editor.window.stage else { return }; Toast.show(t, k, in: v, action: page ? ("Open Download Page", { NSWorkspace.shared.open(Self.page) }) : nil) }
}

extension Editor {
  @objc func lookForUpdates() { if !updates.busy { updates.look() }; browser.settingsSheet(updating: true) }
}
extension Updates { var busy: Bool { switch state { case .looking, .found, .fetching, .ready: return true; default: return false } } }

extension Driver {
  /// updates : the parts that need no internet. wheeldrag x y x y : hold the scroll wheel and drag.
  func updating(_ w: [String]) -> Double? {
    switch w[0] {
    case "updates":
      func ok(_ t: String, _ b: Bool) { log += "   \(b ? "ok" : "FAILED") \(t)\n" }
      ok("0.10 after 0.9", Updates.newer("0.10", than: "0.9")); ok("same is not newer", !Updates.newer("0.3", than: "0.3")); ok("0.2 is older", !Updates.newer("0.2", than: "0.3")); ok("0.3.1 after 0.3", Updates.newer("0.3.1", than: "0.3"))
      let sha = String(repeating: "a", count: 64), good = "https://github.com/rabeeh-ta/fugma/releases/download/v9/Fugma.dmg"
      func at(_ tag: String = "v9", _ url: String? = nil, _ digest: String? = nil, pre: Bool = false) -> Updates.Release? { let d = digest ?? "sha256:" + sha
        return (try? Updates.read(Data("{\"tag_name\":\"\(tag)\",\"draft\":false,\"prerelease\":\(pre),\"assets\":[{\"name\":\"Fugma.dmg\",\"size\":5,\"digest\":\"\(d)\",\"browser_download_url\":\"\(url ?? good)\"}]}".utf8))) ?? nil }
      ok("a release is read", at()?.version == "9"); ok("another site is refused", at("v9", "https://example.com/rabeeh-ta/fugma/Fugma.dmg") == nil); ok("http is refused", at("v9", good.replacingOccurrences(of: "https", with: "http")) == nil)
      ok("another project is refused", at("v9", "https://github.com/someone/fugma/Fugma.dmg") == nil); ok("no checksum is refused", at("v9", nil, "") == nil); ok("a trial release is skipped", at(pre: true) == nil); ok("an odd name is skipped", at("nightly") == nil)
      ok("nonsense is an error", (try? Updates.read(Data("hello".utf8))) == nil)
      ok("not from the disk image", Updates.obstacle(URL(fileURLWithPath: "/Volumes/Fugma/Fugma.app")) != nil)
    case "wheeldrag":
      let c = editor.canvas, a = c.origin, n = c.selection.count, p = at(w[1], w[2]), q = at(w[3], w[4])
      func go(_ t: CGEventType, _ l: NSPoint, _ dx: Double = 0, _ dy: Double = 0) { guard let g = CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: .zero, mouseButton: .center) else { return }
        g.setDoubleValueField(.mouseEventDeltaX, value: dx); g.setDoubleValueField(.mouseEventDeltaY, value: dy); guard let e = NSEvent(cgEvent: g), let v = editor.window.contentView!.hitTest(l) else { return }
        t == .otherMouseDown ? v.otherMouseDown(with: e) : t == .otherMouseUp ? v.otherMouseUp(with: e) : v.otherMouseDragged(with: e) }
      go(.otherMouseDown, p); for _ in 0..<10 { go(.otherMouseDragged, p, (q.x - p.x) / 10, -(q.y - p.y) / 10) }; go(.otherMouseUp, q)
      let dx = (a.x - c.origin.x) * c.zoom, dy = (a.y - c.origin.y) * c.zoom
      log += String(format: "   %@ wheel drag moved the view %.0f,%.0f, selection %d to %d\n", abs(dx - (q.x - p.x)) < 1 && abs(dy + (q.y - p.y)) < 1 && c.selection.count == n ? "ok" : "FAILED", dx, dy, n, c.selection.count)
    default: return nil }
    return 0.3 }
}
