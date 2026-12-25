import AppKit
import FigCodec

/// Words the Mac's own spell checker doesn't know, in the text that is being edited. They get a red line on the canvas, never in the design or in an export.
/// https://help.figma.com/hc/en-us/articles/27323589692055
final class Spelling {
  private unowned let text: TextEditing; private(set) var wrong: [Range<Int>] = []
  private var seen: [Unicode.Scalar], turn = 0, typing = false, language: String?
  private let tag = NSSpellChecker.uniqueSpellDocumentTag()
  /// So much text around the caret is looked through at a time, in UTF-16 units.
  private static let most = 20_000
  init(_ t: TextEditing) { text = t; seen = t.model.chars; look(after: 0) }
  func stop() { turn += 1; wrong = []; NSSpellChecker.shared.closeSpellDocument(withTag: tag) }

  /// The caret moved, or letters changed. Marks stay with their words until those are checked again.
  func moved() {
    let now = text.model.chars; guard now != seen else { typing = false; return }
    var a = 0, b = 0; let most = min(now.count, seen.count); while a < most, now[a] == seen[a] { a += 1 }; while b < most - a, now[now.count - 1 - b] == seen[seen.count - 1 - b] { b += 1 }
    let end = seen.count - b, by = now.count - seen.count; seen = now; typing = true
    wrong = wrong.compactMap { r in r.upperBound < a ? r : r.lowerBound > end ? r.lowerBound + by..<r.upperBound + by : nil }; look(after: 0.3) }
  func look(after s: Double) {
    turn += 1; let t = turn; guard Prefs.spelling else { if !wrong.isEmpty { wrong = []; text.needsDisplay = true }; return }
    DispatchQueue.main.asyncAfter(deadline: .now() + s) { [weak self] in if let self, turn == t { check(t) } } }
  private func check(_ t: Int) {
    let s = text.model.text, long = (s as NSString).length, at = min(max(text.selectedRange().location - Self.most / 2, 0), max(long - Self.most, 0)), part = (s as NSString).paragraphRange(for: NSRange(location: at, length: min(long, Self.most))), c = NSSpellChecker.shared
    guard long > 0 else { wrong = []; return }
    // A chosen language counts for all of the text, otherwise the checker finds out by itself, sentence by sentence.
    var kinds: NSTextCheckingResult.CheckingType = .spelling, o: [NSSpellChecker.OptionKey: Any] = [:]; if let l = Prefs.spellLanguage { o[.orthography] = NSOrthography.defaultOrthography(forLanguage: l) } else { kinds.insert(.orthography) }
    c.requestChecking(of: s, range: part, types: kinds.rawValue, options: o, inSpellDocumentWithTag: tag) { [weak self] _, l, found, _ in
      let r = l.filter { $0.resultType == .spelling }.map(\.range), way = found.dominantLanguage; DispatchQueue.main.async { guard let self, self.turn == t else { return }; self.take(r, way) } } }
  private func take(_ l: [NSRange], _ way: String) {
    language = way; var out: [Range<Int>] = [], u = 0, i = 0; let c = seen
    // From UTF-16 units to letters, in one pass.
    func go(_ to: Int) -> Int { while i < c.count, u < to { u += c[i].value > 0xFFFF ? 2 : 1; i += 1 }; return i }
    for r in l.sorted(by: { $0.location < $1.location }) { let a = go(r.location), b = go(r.location + r.length); if a < b { out.append(a..<b) } }
    if out != wrong { wrong = out; text.needsDisplay = true } else if typing { text.needsDisplay = true } }

  /// Not the word that is still being typed.
  var marked: [Range<Int>] { typing && text.selection.isEmpty ? wrong.filter { $0.upperBound != text.selection.upperBound } : wrong }
  func word(at i: Int) -> Range<Int>? { marked.first { $0.lowerBound <= i && i <= $0.upperBound } }
  func words(_ r: Range<Int>) -> String { var s = String.UnicodeScalarView(); s.append(contentsOf: seen[r]); return String(s) }
  func guesses(_ r: Range<Int>) -> [String] {
    let s = text.model.text, a = seen[..<r.lowerBound].reduce(0) { $0 + ($1.value > 0xFFFF ? 2 : 1) }
    return Array((NSSpellChecker.shared.guesses(forWordRange: NSRange(location: a, length: (words(r) as NSString).length), in: s, language: Prefs.spellLanguage ?? language, inSpellDocumentWithTag: tag) ?? []).prefix(5)) }
  /// Adds a word to the Mac's own dictionary, for all files.
  func learn(_ r: Range<Int>) { NSSpellChecker.shared.learnWord(words(r)); look(after: 0) }

  func draw(_ c: CGContext, _ l: TextLayout, _ z: CGFloat) {
    let all = marked; guard !all.isEmpty else { return }; c.saveGState(); defer { c.restoreGState() }
    let p = CGMutablePath(), step = 2 / z, high = 1.25 / z
    for r in all { for b in l.boxes(r) { guard let k = l.lines.first(where: { $0.top == b.minY }), b.width > 0 else { continue }
      let y = min(k.baseline + max(3 / z, k.ascent * 0.12), max(b.maxY, k.baseline + 2 / z)); var x = b.minX, up = true; p.move(to: CGPoint(x: x, y: y + high))
      while x < b.maxX { x = min(x + step, b.maxX); p.addLine(to: CGPoint(x: x, y: up ? y - high : y + high)); up.toggle() } } }
    c.setStrokeColor(UI.danger.cgColor); c.setLineWidth(1 / z); c.setLineJoin(.round); c.addPath(p); c.strokePath() }
}

/// Text > Spell check: on or off, and the language.
final class SpellMenu: NSObject, NSMenuDelegate {
  static let shared = SpellMenu()
  func item() -> NSMenuItem {
    let i = NSMenuItem(title: "Spell check", action: nil, keyEquivalent: ""), m = NSMenu(title: i.title); m.autoenablesItems = false; m.delegate = self; i.submenu = m; fill(m, languages: false); return i }
  func menuNeedsUpdate(_ m: NSMenu) { fill(m, languages: true) }
  /// The languages are only read when the menu opens: asking for them takes a moment.
  private func fill(_ m: NSMenu, languages: Bool) {
    let first = m.items.first ?? add(m, "Check spelling", #selector(flip)); first.state = Prefs.spelling ? .on : .off; guard languages else { return }
    while m.items.count > 1 { m.removeItem(at: 1) }; m.addItem(.separator()); let now = Prefs.spellLanguage
    let auto = add(m, "Automatic", #selector(choose(_:))); auto.state = now == nil ? .on : .off; auto.isEnabled = Prefs.spelling
    for (name, id) in Self.languages { let i = add(m, name, #selector(choose(_:))); i.representedObject = id; i.state = id == now ? .on : .off; i.isEnabled = Prefs.spelling } }
  private static let languages: [(String, String)] = NSSpellChecker.shared.availableLanguages.map { (Locale(identifier: "en_US").localizedString(forIdentifier: $0) ?? $0, $0) }.sorted { $0.0.localizedCompare($1.0) == .orderedAscending }
  @discardableResult private func add(_ m: NSMenu, _ t: String, _ a: Selector) -> NSMenuItem { let i = NSMenuItem(title: t, action: a, keyEquivalent: ""); i.target = self; m.addItem(i); return i }
  @objc func flip() { Prefs.spelling.toggle(); renew() }
  @objc private func choose(_ i: NSMenuItem) { Prefs.spellLanguage = i.representedObject as? String; renew() }
  private func renew() { (NSApp.delegate as? App)?.editor?.texting?.spelling?.look(after: 0) }
}

extension Driver {
  /// spell : the marked words. spellfix n : the first suggestion for word n. spellmenu : what the Text menu offers.
  func spellLine(_ w: [String]) -> Bool {
    switch w[0] {
    case "spell": log += "   marked: \((editor.texting?.spelling).map { s in s.marked.map { "\(s.words($0)) \($0): \(s.guesses($0).count) suggestions" } } ?? [])\n"
    case "caret": if let k = Int(w[1]) { editor.texting?.choose(k..<k) }
    case "spellmenu": let m = SpellMenu.shared.item().submenu!; SpellMenu.shared.menuNeedsUpdate(m); log += "   \(m.items.prefix(4).map { ($0.state == .on ? "✓ " : "") + $0.title }), \(m.items.count > 5)\n"
    case "spellflip": SpellMenu.shared.flip()
    default: return false }
    return true }
}
