import Foundation
import Carbon.HIToolbox

/// One press: a key by its place on the keyboard, and what is held with it.
public struct KeyPress: Hashable, Sendable {
  public struct Mods: OptionSet, Hashable, Sendable { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }
    public static let command = Mods(rawValue: 1), shift = Mods(rawValue: 2), option = Mods(rawValue: 4), control = Mods(rawValue: 8)
    /// The way shortcuts are written: ⌃⌥⇧⌘.
    public var signs: String { (contains(.control) ? "⌃" : "") + (contains(.option) ? "⌥" : "") + (contains(.shift) ? "⇧" : "") + (contains(.command) ? "⌘" : "") } }
  public var code: UInt16, mods: Mods
  public init(_ code: UInt16, _ mods: Mods = []) { self.code = code; self.mods = mods }
}

/// What the keys of a keyboard write, alone and with Shift.
public struct KeyBoard: Sendable {
  public let plain: [UInt16: String], shifted: [UInt16: String]
  /// Keys that write something: letters, numbers and signs, with the extra ones of European and Japanese keyboards.
  public static let writing: [UInt16] = (0...50).filter { ![36, 48, 49].contains($0) } + [93, 94]
  public init(_ write: (UInt16, Bool) -> String) {
    var a: [UInt16: String] = [:], b: [UInt16: String] = [:]; for k in Self.writing { let p = write(k, false), s = write(k, true); if !p.isEmpty { a[k] = p.lowercased() }; if !s.isEmpty { b[k] = s.lowercased() } }; plain = a; shifted = b }
  /// The key with a sign on it. One that writes it without Shift comes first.
  public func key(_ sign: String) -> (code: UInt16, shift: Bool)? {
    let s = sign.lowercased(); for k in Self.writing where plain[k] == s { return (k, false) }; for k in Self.writing where shifted[k] == s { return (k, true) }; return nil }
  /// It has the letters a to z. Greek, Cyrillic and others don't.
  public var isLatin: Bool { plain.values.contains("a") && plain.values.contains("e") }

  private init?(_ t: TISInputSource) {
    guard let p = TISGetInputSourceProperty(t, kTISPropertyUnicodeKeyLayoutData) else { return nil }; let d = Unmanaged<CFData>.fromOpaque(p).takeUnretainedValue() as Data, kind = UInt32(LMGetKbdType())
    self.init { k, shift in d.withUnsafeBytes { b in guard let l = b.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return "" }; var dead: UInt32 = 0, n = 0, u = [UniChar](repeating: 0, count: 4)
      UCKeyTranslate(l, k, UInt16(kUCKeyActionDown), shift ? 2 : 0, kind, OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &n, &u); return String(utf16CodeUnits: u, count: n) } } }
  private static func name(_ t: TISInputSource) -> String { TISGetInputSourceProperty(t, kTISPropertyInputSourceID).map { Unmanaged<CFString>.fromOpaque($0).takeUnretainedValue() as String } ?? "" }
  /// The keyboard the Mac uses now, and its name in the system. Main thread.
  public static func current() -> (board: KeyBoard?, id: String) {
    let l = TISCopyCurrentKeyboardLayoutInputSource().flatMap { KeyBoard($0.takeRetainedValue()) }, id = TISCopyCurrentKeyboardInputSource().map { name($0.takeRetainedValue()) } ?? ""; return (l, id) }
  /// One of the keyboards macOS knows, switched on or not.
  public static func named(_ id: String) -> KeyBoard? {
    (TISCreateInputSourceList([kTISPropertyInputSourceID as String: "com.apple.keylayout." + id] as CFDictionary, true)?.takeRetainedValue() as? [TISInputSource])?.first.flatMap { KeyBoard($0) } }
}

/// Which keyboard the shortcuts are for. https://help.figma.com/hc/en-us/articles/5665442977431
/// The tables of that article stand one place off from their headings; each was put back by the signs that exist on the keyboard. Swedish is missing there and has the keys of Finnish.
public enum KeyLayout: String, CaseIterable, Sendable {
  case pinyin, danish, finnish, french, german, italian, japanese, korean, norwegian, portuguese, spanish, latin, swedish, british, generic
  public var name: String { switch self { case .pinyin: "Chinese (Pinyin)"; case .danish: "Danish"; case .finnish: "Finnish"; case .french: "French (AZERTY)"; case .german: "German (QWERTZ)"; case .italian: "Italian"; case .japanese: "Japanese (Kana)"; case .korean: "Korean"; case .norwegian: "Norwegian"; case .portuguese: "Portuguese"
    case .spanish: "Spanish"; case .latin: "Spanish (Latin America)"; case .swedish: "Swedish"; case .british: "U.K. (QWERTY)"; case .generic: "U.S. QWERTY (Generic)" } }
  /// The one that belongs to a keyboard of the Mac.
  public init(system id: String) {
    let s = id.replacingOccurrences(of: "com.apple.keylayout.", with: ""); func any(_ l: String...) -> Bool { l.contains { s.hasPrefix($0) } }
    self = s.contains("Kotoeri") || any("Japanese") ? .japanese : s.contains("inputmethod.Korean") || s.contains("Hangul") || s.contains("Sebulshik") ? .korean : s.contains("SCIM") || s.contains("TCIM") || s.contains("Pinyin") ? .pinyin : any("ABC-AZERTY") || s == "French" || any("French-PC", "French-numerical") ? .french
      : any("German", "Austrian", "ABC-QWERTZ") ? .german : any("Italian") ? .italian : any("Danish") ? .danish : any("Finnish") ? .finnish : any("Norwegian") ? .norwegian : any("Swedish") ? .swedish : any("Portuguese") ? .portuguese : any("Spanish") ? .spanish : any("LatinAmerican") ? .latin : any("British") ? .british : .generic }
  /// The keyboard of the Mac to draw it from.
  public var board: KeyBoard? {
    let id = switch self { case .danish: "Danish"; case .finnish: "Finnish"; case .french: "French"; case .german: "German"; case .italian: "Italian-Pro"; case .norwegian: "Norwegian"; case .portuguese: "Portuguese"; case .spanish: "Spanish-ISO"; case .latin: "LatinAmerican"; case .swedish: "Swedish-Pro"; case .british: "British"; default: "US" }
    guard let b = KeyBoard.named(id) else { return nil }; let own: [UInt16: (String, String)]
    // Keyboards sold with keys of their own, which the system only tells apart when one is connected.
    switch self { case .japanese: own = [24: ("^", "~"), 93: ("¥", "|"), 33: ("゛", "`"), 30: ("[", "{"), 42: ("]", "}"), 39: (":", "*"), 41: (";", "+"), 27: ("-", "="), 94: ("_", "_")]; case .korean: own = [50: ("₩", "~")]; default: return b }
    return KeyBoard { k, s in own[k].map { s ? $0.1 : $0.0 } ?? (s ? b.shifted[k] : b.plain[k]) ?? "" } }

  /// What a sign key does. Everything else goes by letters and numbers, the same on every keyboard.
  public enum Deed: CaseIterable, Sendable { case parent, panels, slim, grid, snap, actions, fill, stroke, sheet, back, backward, backAll, front, forward, frontAll, larger, smaller, heavier, lighter, looser, tighter, taller, lower, zoomIn, zoomOut
    /// The keys on a U.S. keyboard. The rest of the app only knows these.
    public var usual: KeyPress { switch self { case .parent: .init(42); case .panels: .init(42, .command); case .slim: .init(42, [.shift, .command]); case .grid: .init(39, .shift); case .snap: .init(39, [.shift, .command]); case .actions: .init(44, .command); case .fill: .init(44, .option); case .stroke: .init(44, .shift); case .sheet: .init(44, [.control, .shift])
      case .back: .init(33); case .backward: .init(33, .command); case .backAll: .init(33, [.option, .command]); case .front: .init(30); case .forward: .init(30, .command); case .frontAll: .init(30, [.option, .command])
      case .larger: .init(47, [.shift, .command]); case .smaller: .init(43, [.shift, .command]); case .heavier: .init(47, [.option, .command]); case .lighter: .init(43, [.option, .command]); case .looser: .init(47, .option); case .tighter: .init(43, .option); case .taller: .init(47, [.option, .shift]); case .lower: .init(43, [.option, .shift])
      case .zoomIn: .init(24); case .zoomOut: .init(27) } }
  }
  /// The signs to press for each, the first one being the one shown.
  public func signs(_ d: Deed) -> [(mods: KeyPress.Mods, sign: String)] {
    func own(_ s: String) -> [(KeyPress.Mods, String)] { [(d.usual.mods, s)] }; let comma = ![.pinyin, .generic, .british, .korean, .japanese, .french].contains(self)
    switch d {
    case .actions, .fill, .stroke: return own(self == .french ? ":" : comma ? "," : "/")
    case .sheet: return own("?")
    case .zoomIn: return [([], "+"), (.command, "+")] + (self == .japanese ? [([], "^"), (.command, "^")] : [])
    case .zoomOut: return [([], "-"), (.command, "-")]
    case .back, .backward, .backAll: return own([.danish: "æ", .finnish: "ö", .swedish: "ö", .german: "ö", .french: "^", .italian: "ò", .norwegian: "ø", .portuguese: "ç", .spanish: "ñ", .latin: "{"][self] ?? "[")
    case .front, .forward, .frontAll: return own([.danish: "ø", .finnish: "ä", .swedish: "ä", .german: "ä", .french: "$", .italian: "à", .norwegian: "æ", .portuguese: "~", .spanish: "ç", .latin: "}"][self] ?? "]")
    case .larger, .heavier, .looser, .taller: return own([.danish: "¨", .finnish: "¨", .swedish: "¨", .norwegian: "¨", .german: "´", .french: ",", .italian: "ì", .portuguese: "º", .spanish: "¡", .latin: "¿"][self] ?? ">")
    case .smaller, .lighter, .tighter, .lower: return own([.danish: "å", .finnish: "å", .swedish: "å", .norwegian: "å", .german: "ß", .french: ";", .italian: "'", .portuguese: "'", .spanish: "'", .latin: "'"][self] ?? "<")
    case .parent, .grid, .snap:
      let s = [.danish: "'", .finnish: "'", .swedish: "'", .french: "£", .german: "#", .italian: "ù", .japanese: "¥", .norwegian: "@", .portuguese: "\\", .spanish: "`", .latin: "´"][self] ?? (d == .parent ? "\\" : "'")
      if d == .grid, self == .french || self == .german { return [(.command, s)] }; if d == .snap, self == .german { return [(.shift, s)] }; return own(s)
    case .panels:
      switch self { case .french: return [([], "#"), (.command, "#"), (.command, ".")]; case .german: return [([], "^"), (.command, "."), (.command, "^")]; case .portuguese: return [([], "§"), (.command, "."), (.command, "§")]; case .japanese: return [([], "゛"), (.command, "゛")]; case .korean: return [([], "₩"), (.command, "\\"), (.command, ".")]
        case .danish: return [([], "$")]; case .finnish, .swedish, .british: return [([], "§")]; case .italian: return [([], "\\")]; case .norwegian: return [([], "'")]; case .spanish: return [([], "º")]; case .latin: return [([], "|")]; default: return own("\\") }
    // Italian: the article says ⇧⌘', which also makes text smaller. The key that hides the panels goes with ⇧⌘ everywhere else.
    case .slim: return own([.danish: "$", .finnish: "§", .swedish: "§", .french: "#", .german: "^", .italian: "\\", .japanese: "゛", .norwegian: "'", .portuguese: "§", .spanish: "º", .latin: "|", .british: "`"][self] ?? "\\")
    } }
}

/// Turns presses on any keyboard into the ones of a U.S. keyboard, which is what the rest of the app understands, and writes shortcuts the way they are on this keyboard.
public struct KeyTurner: Sendable {
  public let layout: KeyLayout, board: KeyBoard
  /// Nothing to turn: a U.S. keyboard with the shortcuts of one.
  public let idle: Bool
  private var claims: [KeyPress: KeyPress] = [:]; private let same: Bool
  static let us: [UInt16: String] = [0: "a", 1: "s", 2: "d", 3: "f", 4: "h", 5: "g", 6: "z", 7: "x", 8: "c", 9: "v", 11: "b", 12: "q", 13: "w", 14: "e", 15: "r", 16: "y", 17: "t", 18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7", 27: "-", 28: "8", 29: "0", 30: "]", 31: "o", 32: "u", 33: "[", 34: "i", 35: "p", 37: "l", 38: "j", 39: "'", 40: "k", 41: ";", 42: "\\", 43: ",", 44: "/", 45: "n", 46: "m", 47: ".", 50: "`"]
  private static let above = ["=": "+", "-": "_", "[": "{", "]": "}", "'": "\"", ";": ":", "\\": "|", ",": "<", ".": ">", "/": "?", "`": "~", "1": "!", "2": "@", "3": "#", "4": "$", "5": "%", "6": "^", "7": "&", "8": "*", "9": "(", "0": ")"]
  private static let places = Dictionary(uniqueKeysWithValues: us.map { ($1, $0) }), numbers: Set<UInt16> = [18, 19, 20, 21, 22, 23, 25, 26, 28, 29]
  /// Which deed a press has on a U.S. keyboard. Zooming works with and without Command.
  private static let deeds: [KeyPress: KeyLayout.Deed] = { var d = Dictionary(uniqueKeysWithValues: KeyLayout.Deed.allCases.map { ($0.usual, $0) }); d[.init(24, .command)] = .zoomIn; d[.init(27, .command)] = .zoomOut; return d }()
  /// Stands for a key that does nothing here.
  public static let nothing: UInt16 = 127

  public init(_ l: KeyLayout, _ real: KeyBoard) {
    // Greek, Cyrillic and other keyboards have the signs of a U.S. one printed beside their own.
    let b = real.isLatin ? real : KeyBoard { k, shift in Self.us[k].map { shift ? Self.above[$0] ?? $0.uppercased() : $0 } ?? "" }
    layout = l; board = real; same = Self.us.allSatisfy { $0 == 50 || real.plain[$0] == $1 }; idle = same && (l == .generic || l == .pinyin); var loose: [(KeyPress, KeyPress)] = []
    for d in KeyLayout.Deed.allCases { let zooms = d == .zoomIn || d == .zoomOut
      for (i, s) in l.signs(d).enumerated() {
        let k = b.key(Self.other(s.sign, b)); if k == nil, i > 0, !zooms { continue }; let at = k?.code ?? d.usual.code, p = KeyPress(at, k == nil && !zooms ? d.usual.mods : s.mods), to = zooms ? KeyPress(d.usual.code, s.mods) : d.usual; if claims[p] == nil { claims[p] = to }
        // A sign that takes Shift is often written with it too.
        if k?.shift == true, !s.mods.contains(.shift), zooms || s.mods.isEmpty { loose.append((KeyPress(at, s.mods.union(.shift)), to)) } } }
    for (p, to) in loose where claims[p] == nil { claims[p] = to } }
  /// Japanese and Korean keyboards write some signs in two ways.
  private static func other(_ s: String, _ b: KeyBoard) -> String { b.key(s) != nil ? s : ["゛": "@", "¥": "￥", "₩": "￦"][s] ?? s }

  /// What a press is on a U.S. keyboard. Nil when it stays as it is.
  public func turn(_ p: KeyPress) -> KeyPress? {
    guard !idle, KeyBoard.writing.contains(p.code) else { return nil }; if let to = claims[p] { return to == p && board.plain[p.code] == Self.us[p.code] ? nil : to }
    let now = board.plain[p.code] ?? "", at = Self.us[p.code]; if same || now == at { return nil }; if Self.numbers.contains(p.code) || !board.isLatin && at != nil { return p }
    if let k = Self.places[now], now.first!.isLetter { return KeyPress(k, p.mods) }
    // Keyboards without a table keep the signs they lack where these are on a U.S. one.
    if layout == .generic, let at, board.key(at) == nil { return p }
    return KeyPress(Self.places[now] ?? Self.nothing, p.mods) }
  /// What a U.S. keyboard writes for a press.
  public static func writes(_ p: KeyPress) -> String { guard let s = us[p.code] else { return "" }; return p.mods.contains(.shift) ? above[s] ?? s.uppercased() : s }

  /// A shortcut written for a U.S. keyboard, the way it is on this one: "⌘\\" becomes "#" in French. Empty when the press does something else here.
  public func label(_ s: String) -> String {
    guard layout != .generic, layout != .pinyin, let last = s.last else { return s }; var m: KeyPress.Mods = []; for c in s.dropLast() { switch c { case "⌘": m.insert(.command); case "⇧": m.insert(.shift); case "⌥": m.insert(.option); case "⌃": m.insert(.control); default: return s } }
    guard let k = Self.places[String(last)] ?? ["<": 43, ">": 47, "+": 24, "−": 27, "?": 44][String(last)] else { return s }
    guard let d = Self.deeds[KeyPress(k, m)] else { return KeyLayout.Deed.allCases.contains { layout.signs($0).contains { $0.mods == m && $0.sign == String(last) } } ? "" : s }
    let l = layout.signs(d), q = l.first { d.usual.mods != $0.mods || d != .zoomIn && d != .zoomOut || $0.mods == m } ?? l[0]; return q.mods.signs + (q.sign == "-" ? "−" : q.sign == "ß" ? "ß" : q.sign.uppercased()) }
  /// The key a menu shows for a shortcut of a U.S. keyboard. Empty when this keyboard has none that may stand there: a sign alone would write itself in a text.
  public func menu(_ key: String, _ m: KeyPress.Mods) -> (key: String, mods: KeyPress.Mods) {
    guard !idle, let k = Self.places[key.lowercased()] else { return (key, m) }
    guard let d = Self.deeds[KeyPress(k, m)] else { if let b = board.key(key), let to = claims[KeyPress(b.code, m)], to != KeyPress(k, m) { return ("", []) }; return (key, m) }
    guard let q = layout.signs(d).first(where: { !$0.mods.isDisjoint(with: [.command, .control]) }) else { return ("", []) }; let c = board.key(Self.other(q.sign, board))?.code; return (c.flatMap { board.plain[$0] } ?? key, q.mods) }
}
