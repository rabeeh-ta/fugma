import AppKit
import FigCodec

extension Keys {
  static func now(_ f: NSEvent.ModifierFlags) -> Set<Int> { Set([(NSEvent.ModifierFlags.control, 17), (.option, 18), (.shift, 16), (.command, 91)].filter { f.contains($0.0) }.map(\.1)) }
  static func code(_ e: NSEvent) -> Int? { code(e.keyCode, e.characters(byApplyingModifiers: [])) }
}

/// Hears the keys for a trigger until they are complete, someone clicks, or the window or the app loses the keyboard.
final class KeyWait {
  private var monitor: Any?, seen: [NSObjectProtocol] = [], got = KeyCatch(); private weak var view: NSView?
  private let show: ([Int]) -> Void, done: ([Int]?) -> Void
  init(_ v: NSView, show s: @escaping ([Int]) -> Void, done d: @escaping ([Int]?) -> Void) {
    view = v; show = s; done = d; monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown]) { [weak self] e in guard let self else { return e }; return self.hear(e) ? nil : e }
    for (n, o) in [(NSApplication.didResignActiveNotification, nil), (NSWindow.didResignKeyNotification, v.window)] as [(NSNotification.Name, NSWindow?)] { seen.append(NotificationCenter.default.addObserver(forName: n, object: o, queue: .main) { [weak self] _ in self?.done(nil) }) } }
  /// Whether the event ends here.
  func hear(_ e: NSEvent) -> Bool {
    let now = Keys.now(e.modifierFlags)
    switch e.type {
    case .flagsChanged: if let l = got.turn(now) { done(l) } else { show(got.held) }; return true
    case .keyDown:
      // Quit, hide, close and the like are for the app.
      if now.contains(91), !PlayTouch.swallows(e) { done(nil); return false }
      if e.isARepeat { return true }; guard let c = Keys.code(e) else { NSSound.beep(); return true }; done(got.press(c, now)); return true
    default: let hit = view.map { $0.window === e.window && $0.bounds.contains($0.convert(e.locationInWindow, from: nil)) } ?? false; done(nil); return hit } }
  func end() { if let m = monitor { NSEvent.removeMonitor(m) }; monitor = nil; seen.forEach(NotificationCenter.default.removeObserver); seen = [] }
  deinit { end() }
}

extension LinkMode {
  static func keyName(_ l: Link) -> String { l.pad ? "Gamepad " + l.keys.map { "\($0)" }.joined(separator: " ") : l.keys.isEmpty ? "None" : Keys.name(l.keys) }
  /// Shows the keys of a trigger. Pressed, it waits for others and shows them as they go down.
  func keys(_ l: Link, mixed: Bool) -> Button {
    let name = mixed ? "Mixed" : Self.keyName(l), me = Me(), b = Button(name, icon: "keyboard", .secondary, help: "Choose other keys") { [weak self] in guard let self, let b = me.button else { return }; b.title = "Press keys"; b.chosen = true
      keyWait = KeyWait(b, show: { me.button?.title = $0.isEmpty ? "Press keys" : Keys.name($0) + " …" }) { [weak self] k in self?.keyWait = nil; me.button?.chosen = false; me.button?.title = name; if let k, mixed || k != l.keys || l.pad, let self { change(picks) { _, _ in [.keys(k)] } } } }
    me.button = b; return b }
  /// The button that its own closures speak of.
  private final class Me { weak var button: Button? }
}

/// The keys while a prototype plays.
extension Player {
  /// What the keys that are down start: in what lies on top before what is behind it, and more keys together before fewer.
  func answer() -> Bool {
    let l: [(n: Node, l: Link)] = engine.sync {
      let st = now.stage, over = st.over.map(\.node); func level(_ n: Node) -> Int { var k: Node? = n; while let c = k { if let i = over.firstIndex(where: { $0 === c }) { return i }; k = c.parent }; return -1 }
      return now.spots.flatMap { q -> [(n: Node, l: Link)] in guard let n = q.node, case let l = q.links.filter({ $0.answers(keysDown) }), !l.isEmpty, st.holds(n) else { return [] }; return l.map { (n: n, l: $0) } }.enumerated().map { (at: $0, level: level($1.n), it: $1) }
        .sorted { ($0.level, $0.it.l.keys.count, $1.at) > ($1.level, $1.it.l.keys.count, $0.at) }.map(\.it) }
    for (n, k) in l { if run(k, n) { return true } }; return false }
  func turned(_ e: NSEvent) { guard let c = Keys.modifier(e.keyCode) else { return }; if keysDown.turn(c, Keys.now(e.modifierFlags)) { _ = answer() } }
  /// A key went down. True when the prototype did something with it.
  func struck(_ e: NSEvent) -> Bool { guard let c = Keys.code(e) else { return false }; keysDown.press(e.keyCode, c, Keys.now(e.modifierFlags)); return answer() }
}
