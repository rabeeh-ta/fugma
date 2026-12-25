import Foundation

/// Keys as prototypes know them: by the numbers browsers give them, wherever the letters are on this keyboard.
public enum Keys {
  /// ⌃ ⌥ ⇧ ⌘, in the order a Mac writes them.
  public static let modifiers = [17, 18, 16, 91]
  /// Keys known by their place: those that write nothing, the row of digits, and the pad of numbers.
  private static let places: [UInt16: Int] = [36: 13, 76: 13, 53: 27, 49: 32, 48: 9, 51: 8, 117: 46, 123: 37, 126: 38, 124: 39, 125: 40, 115: 36, 119: 35, 116: 33, 121: 34, 114: 45,
    122: 112, 120: 113, 99: 114, 118: 115, 96: 116, 97: 117, 98: 118, 100: 119, 101: 120, 109: 121, 103: 122, 111: 123, 105: 124, 107: 125, 113: 126, 18: 49, 19: 50, 20: 51, 21: 52, 23: 53, 22: 54, 26: 55, 28: 56, 25: 57, 29: 48,
    82: 96, 83: 97, 84: 98, 85: 99, 86: 100, 87: 101, 88: 102, 89: 103, 91: 104, 92: 105, 67: 106, 69: 107, 78: 109, 65: 110, 75: 111, 81: 187]
  private static let signs: [Character: Int] = [";": 186, "=": 187, ",": 188, "-": 189, ".": 190, "/": 191, "`": 192, "[": 219, "\\": 220, "]": 221, "'": 222]
  /// Where letters and signs are on an American keyboard, for alphabets that browsers have no numbers for.
  private static let american: [UInt16: Character] = [0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V", 11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T", 31: "O", 32: "U", 34: "I", 35: "P", 37: "L", 38: "J", 40: "K", 45: "N", 46: "M",
    41: ";", 24: "=", 43: ",", 27: "-", 47: ".", 44: "/", 50: "`", 33: "[", 42: "\\", 30: "]", 39: "'"]
  /// `place` is the number the Mac gives the key, `plain` what it writes when nothing else is held.
  public static func code(_ place: UInt16, _ plain: String?) -> Int? {
    if let c = places[place] { return c }
    for w in [plain?.uppercased().first, american[place]] { guard let w else { continue }; if let c = signs[w] { return c }; if w.isASCII, w.isLetter, let v = w.unicodeScalars.first { return Int(v.value) } }; return nil }
  /// Which of ⌃ ⌥ ⇧ ⌘ a key is.
  public static func modifier(_ place: UInt16) -> Int? { [59: 17, 62: 17, 58: 18, 61: 18, 56: 16, 60: 16, 55: 91, 54: 91][place] }
  /// One number for keys that have several: the ⌘ on the right, signs in other browsers, and two that earlier versions of Fugma wrote.
  public static func one(_ c: Int) -> Int { [92: 91, 93: 91, 224: 91, 59: 186, 61: 187, 173: 189, 44: 188, 47: 191][c] ?? c }
  private static let words = [8: "Delete", 9: "Tab", 13: "Return", 27: "Esc", 32: "Space", 33: "Page up", 34: "Page down", 35: "End", 36: "Home", 37: "←", 38: "↑", 39: "→", 40: "↓", 45: "Insert", 46: "Forward delete", 16: "⇧", 17: "⌃", 18: "⌥", 91: "⌘", 106: "Num *", 107: "Num +", 109: "Num -", 110: "Num .", 111: "Num /"]
  /// "⇧ K". ⌃ ⌥ ⇧ ⌘ come first, whatever order the file has them in.
  public static func name(_ l: [Int]) -> String {
    let l = l.map(one), front = modifiers.filter(l.contains); return (front + l.filter { !modifiers.contains($0) }).map { c in
      if let w = words[c] { return w }; if let s = signs.first(where: { $0.value == c }) { return String(s.key) }; if (96...105).contains(c) { return "Num \(c - 96)" }; if (112...126).contains(c) { return "F\(c - 111)" }
      if (48...57).contains(c) || (65...90).contains(c), let u = UnicodeScalar(c) { return String(Character(u)) }; return "Key \(c)" }.joined(separator: " ") }
}

/// The keys held down while a prototype plays.
public struct KeysDown {
  public private(set) var modifiers: Set<Int> = [], last: Int?; private var others: [UInt16: Int] = [:]
  public init() {}
  var all: Set<Int> { modifiers.union(others.values) }
  /// `now`: which of ⌃ ⌥ ⇧ ⌘ are down. While ⌘ is, the Mac never tells that another key was let go, so only the newest counts.
  public mutating func press(_ place: UInt16, _ code: Int, _ now: Set<Int>) { modifiers = now; if now.contains(91) { others = [:] }; others[place] = code; last = code }
  public mutating func release(_ place: UInt16) { others[place] = nil; last = nil }
  /// One of ⌃ ⌥ ⇧ ⌘ went down, true, or up.
  public mutating func turn(_ code: Int, _ now: Set<Int>) -> Bool { let new = now.contains(code) && !modifiers.contains(code); if modifiers.contains(91), !now.contains(91) { others = [:] }; modifiers = now; last = new ? code : nil; return new }
  /// The window lost the keyboard: whatever is let go from now on, nobody tells.
  public mutating func letGo() { self = KeysDown() }
}

extension Link {
  /// Whether the keys that are down start it: all of its own, the newest among them, and no other ⌃ ⌥ ⇧ ⌘. Another key still held, as in games, doesn't matter.
  public func answers(_ k: KeysDown) -> Bool {
    guard event == .key, !pad, let last = k.last, !keys.isEmpty else { return false }; let mine = Set(keys.map(Keys.one))
    return mine.contains(Keys.one(last)) && mine.isSubset(of: k.all) && k.modifiers == mine.intersection(Keys.modifiers) }
}

/// Hears which keys someone presses together. Complete at the first one that is not ⌃ ⌥ ⇧ ⌘, or when those are let go without one.
public struct KeyCatch {
  public private(set) var held: [Int] = []
  public init() {}
  /// One of ⌃ ⌥ ⇧ ⌘ went up or down, `now` are down. Returns the whole once it is complete.
  public mutating func turn(_ now: Set<Int>) -> [Int]? { if held.contains(where: { !now.contains($0) }) { return held }; held = Keys.modifiers.filter(now.contains); return nil }
  public func press(_ code: Int, _ now: Set<Int>) -> [Int] { Keys.modifiers.filter(now.contains) + [code] }
}
