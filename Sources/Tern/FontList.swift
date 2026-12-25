import AppKit
import FigCodec

/// The list of fonts to choose from: each name in its own letters, the ones this file uses and the ones marked with a star first.
enum FontList {
  static var starred: [String] { get { Share.store.stringArray(forKey: "starredFonts") ?? [] } set { Share.store.set(newValue, forKey: "starredFonts") } }
  /// Fonts a file uses, by how often. Read once per file, away from the main thread, when a list opens.
  private static let used = NSMapTable<Engine, NSArray>.weakToStrongObjects()
  static func inFile(_ e: Editor) -> [String] { e.engine.flatMap { used.object(forKey: $0) as? [String] } ?? [] }
  static func look(_ e: Editor) {
    guard let g = e.engine, let s = e.browser.session, s.complete else { return }; let (f, prepare) = e.browser.fileSearch(s, g)
    s.queue.async { prepare(); let l = g.sync { SwapFinder(g.scene, f) }.families(only: nil).map(\.name) as NSArray; DispatchQueue.main.async { used.setObject(l, forKey: g) } } }

  static func entries(_ all: [String], now: String?, file: [String], _ pick: @escaping (String) -> Void) -> [MenuEntry] {
    let have = Set(all), stars = Set(starred)
    func one(_ f: String) -> MenuEntry { var m = MenuEntry(f, checked: f == now) { pick(f) }; m.face = f; m.star = starred.contains(f); m.starred = { on in starred.removeAll { $0 == f }; if on { starred.append(f); starred.sort() } }; return m }
    func part(_ t: String, _ l: [String]) -> [MenuEntry] { l.isEmpty ? [] : [.header(t)] + l.map(one) }
    let a = part("Starred", all.filter(stars.contains)), b = part("In this file", file.filter(have.contains))
    return a + b + (a.isEmpty && b.isEmpty ? all.map(one) : part("All fonts", all)) }

  /// The filters over the list. The one used last stays until the app quits.
  private static var last = 0
  static func sieve(_ file: [String]) -> MenuSieve {
    let used = Set(file); return MenuSieve(names: ["All fonts", "In this file", "Installed by you", "Variable fonts"], now: last, lets: [nil, { used.contains($0) }, { Fonts.kinds.own.contains($0) }, { Fonts.kinds.variable.contains($0) }]) { last = $0 } }

  // Letters of a font, ready to draw. A list draws only the rows in view.
  private static var faces: [String: NSFont] = [:]
  static func face(_ family: String, _ bold: Bool) -> NSFont {
    if let f = faces[family] { return f }; let plain = UI.font(13)
    guard let f = NSFont(descriptor: NSFontDescriptor(fontAttributes: [.family: family]), size: 13), f.familyName == family else { faces[family] = plain; return plain }
    // Fonts of signs only can't spell their own name.
    let set = CTFontCopyCharacterSet(f) as CharacterSet, ok = family.unicodeScalars.allSatisfy { $0 == " " || set.contains($0) }; if faces.count > 1500 { faces = [:] }
    faces[family] = ok ? f : plain; return faces[family]! }
}

extension Editor {
  /// Find and Replace, with fonts of the whole file.
  func replaceFont(_ family: String) { replaceAll(); replacing?.fonts(family) }
}
