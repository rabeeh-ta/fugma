import AppKit
import FigCodec

/// Turns what is pressed on any keyboard into the shortcuts the rest of the app knows, and writes shortcuts the way they are on this keyboard.
enum KeyMap {
  /// The keyboard shortcuts are for. Nil follows the Mac.
  static var choice: KeyLayout? { get { Share.store.string(forKey: "keyLayout").flatMap(KeyLayout.init(rawValue:)) } set { Share.store.set(newValue?.rawValue, forKey: "keyLayout"); refresh() } }
  /// Tests: a keyboard of macOS by name instead of the one in use.
  static var pretend: String? { didSet { refresh() } }
  static private(set) var system = KeyLayout.generic, turner = read()
  static let changed = Notification.Name("KeyMapChanged")
  private static var watch: NSObjectProtocol?, made: NSEvent?, items: [(item: NSMenuItem, key: String, mods: NSEvent.ModifierFlags)] = []

  private static func read() -> KeyTurner {
    let now = pretend.map { (board: KeyBoard.named($0), id: "com.apple.keylayout." + $0) } ?? KeyBoard.current(); system = KeyLayout(system: now.id); return KeyTurner(choice ?? system, now.board ?? KeyBoard { k, s in KeyTurner.writes(KeyPress(k, s ? .shift : [])) }) }
  static func refresh() {
    turner = read(); for i in items { show(i) }; NotificationCenter.default.post(name: changed, object: nil) }
  /// Follows the Mac when another keyboard is chosen in its menu bar.
  static func start() { if watch == nil { watch = NotificationCenter.default.addObserver(forName: NSTextInputContext.keyboardSelectionDidChangeNotification, object: nil, queue: .main) { _ in refresh() } } }
  /// The shortcuts are for another keyboard than the one of the Mac.
  static var mismatch: Bool { choice.map { $0 != system && !([.generic, .pinyin].contains($0) && [.generic, .pinyin].contains(system)) } ?? false }

  private static let pairs: [(NSEvent.ModifierFlags, KeyPress.Mods)] = [(.command, .command), (.shift, .shift), (.option, .option), (.control, .control)]
  static func mods(_ f: NSEvent.ModifierFlags) -> KeyPress.Mods { pairs.reduce(into: []) { if f.contains($1.0) { $0.insert($1.1) } } }
  static func flags(_ m: KeyPress.Mods) -> NSEvent.ModifierFlags { pairs.reduce(into: []) { if m.contains($1.1) { $0.insert($1.0) } } }

  /// The event the rest of the app gets. While text is typed only shortcuts with Command are turned.
  static func turn(_ e: NSEvent, typing: Bool = false) -> NSEvent {
    guard !turner.idle, e !== made, e.type == .keyDown || e.type == .keyUp, !typing || e.modifierFlags.contains(.command), let p = turner.turn(KeyPress(e.keyCode, mods(e.modifierFlags))) else { return e }
    let own = p.code == KeyTurner.nothing ? e.charactersIgnoringModifiers ?? "" : KeyTurner.writes(p), rest = e.modifierFlags.subtracting([.command, .shift, .option, .control])
    guard let n = NSEvent.keyEvent(with: e.type, location: e.locationInWindow, modifierFlags: rest.union(flags(p.mods)), timestamp: e.timestamp, windowNumber: e.windowNumber, context: nil, characters: own, charactersIgnoringModifiers: own, isARepeat: e.isARepeat, keyCode: p.code) else { return e }
    made = n; return n }

  // MARK: Menus

  /// Every item of the menu bar with a key. They keep the one of a U.S. keyboard here and show the one of this keyboard.
  static func dress(_ m: NSMenu) { items = []; func go(_ m: NSMenu) { for i in m.items { if let s = i.submenu { go(s) } else if !i.keyEquivalent.isEmpty { items.append((i, i.keyEquivalent, i.keyEquivalentModifierMask)) } } }; go(m); for i in items { show(i) } }
  private static func show(_ i: (item: NSMenuItem, key: String, mods: NSEvent.ModifierFlags)) {
    let k = turner.menu(i.key, mods(i.mods)); guard i.item.keyEquivalent != k.key || i.item.keyEquivalentModifierMask != flags(k.mods) || !turner.idle else { return }
    i.item.allowsAutomaticKeyEquivalentLocalization = turner.idle; i.item.keyEquivalent = k.key; i.item.keyEquivalentModifierMask = turner.idle ? i.mods : flags(k.mods) }
  /// The shortcut of a menu item on a U.S. keyboard, whatever it shows now.
  static func usual(_ i: NSMenuItem) -> (key: String, mods: NSEvent.ModifierFlags) { items.first { $0.item === i }.map { ($0.key, $0.mods) } ?? (i.keyEquivalent, i.keyEquivalentModifierMask) }
  /// Does what the menu bar has for a turned press. Its items show other keys, so they don't answer by themselves.
  static func runs(_ e: NSEvent) -> Bool {
    let m = mods(e.modifierFlags), s = (KeyTurner.writes(KeyPress(e.keyCode, m.subtracting(.shift)))); guard !m.isDisjoint(with: [.command, .control]), let i = items.first(where: { $0.key.lowercased() == s && mods($0.mods).union($0.key != $0.key.lowercased() ? .shift : []) == m })?.item else { return false }
    i.menu?.update(); guard i.isEnabled, !i.isHidden || i.allowsKeyEquivalentWhenHidden, let a = i.action else { return false }; return NSApp.sendAction(a, to: i.target, from: i) }
  /// A shortcut as people read it on this keyboard.
  static func label(_ s: String) -> String { turner.idle ? s : turner.label(s) }
}

/// The shortcuts someone has used already. The panel shows them lit up.
enum KeyUse {
  static let changed = Notification.Name("KeyUseChanged")
  private(set) static var used = Set(Share.store.stringArray(forKey: "usedKeys") ?? [])
  private static let known = Set(ShortcutPanel.groups.flatMap(\.1).flatMap { ShortcutPanel.keys($0.1) })
  static func did(_ k: String) { guard known.contains(k), used.insert(k).inserted else { return }; Share.store.set(used.sorted(), forKey: "usedKeys"); NotificationCenter.default.post(name: changed, object: nil) }
  /// A press, as it is on a U.S. keyboard.
  static func saw(_ e: NSEvent, typing: Bool) {
    guard !e.isARepeat else { return }; let m = KeyMap.mods(e.modifierFlags); if typing, m.isDisjoint(with: [.command, .control]) { return }
    let named: [UInt16: String] = [36: "↩", 76: "↩", 48: "⇥", 49: "Space", 53: "Esc", 51: "⌫", 117: "⌫", 123: "←", 124: "→", 125: "↓", 126: "↑", 116: "Pg↑", 121: "Pg↓", 97: "F6", 24: "+", 27: "−"]
    if (123...126).contains(e.keyCode) { did([[]: "Arrows", .shift: "⇧ arrows", .command: "⌘ arrows", [.shift, .command]: "⇧⌘ arrows"][m] ?? "") }
    if let d = Int(e.charactersIgnoringModifiers ?? ""), m.isEmpty { did(d == 0 ? "0" : "1 – 9"); return }; if m == .command, let d = Int(e.charactersIgnoringModifiers ?? ""), (1...8).contains(d) { did(d == 1 ? "⌘1" : "⌘2 – ⌘8"); return }
    if m.contains(.option), !m.contains(.command), !m.contains(.control), let s = [43: "<", 47: ">"][e.keyCode] { did(m.signs + s); return }; if m.contains(.command), m != .command, let s = [43: "<", 47: ">"][e.keyCode] { did(m.signs + s); return }
    let k = named[e.keyCode] ?? KeyTurner.writes(KeyPress(e.keyCode)).uppercased(); if m.signs + k == Helpers.outlineKeys { did("⇧⌘O") } else if k == "+" || k == "−" { did(k) } else { did(m.signs + k); if m == [.control, .shift], k == "/" { did("⌃⇧?") } } }
}

extension Editor {
  /// What the rest of the app hears of a press in the window: the shortcut of a U.S. keyboard. Nil when a menu took it.
  func heard(_ raw: NSEvent) -> NSEvent? {
    let r = window.firstResponder, typing = r is NSText || r is TextEditing, e = KeyMap.turn(raw, typing: typing); KeyUse.saw(e, typing: typing); return e !== raw && KeyMap.runs(e) ? nil : e }
}
