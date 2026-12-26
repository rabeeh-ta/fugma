import Foundation
import CoreText

/// Fonts on this Mac, found by the family and style names a design uses. Nothing is ever swapped for a similar font: a font is either here or it is not.
public enum Fonts {
  public struct Style: Hashable, Sendable { public let name: String, weight: CGFloat, italic: Bool }
  private static let lock = NSLock()
  private static var members: [String: [(style: Style, face: CTFontDescriptor)]] = [:], names: [String]?, digests: [URL: Data] = [:]

  /// Fonts the user has added to Tern. They are available to Tern only.
  public static let folder: URL = ProcessInfo.processInfo.environment["TERN_FONTS"].map { URL(fileURLWithPath: $0) }
    ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Tern/Fonts")
  private static let loaded: Void = {
    for u in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] { CTFontManagerRegisterFontsForURL(u as CFURL, .process, nil) } }()
  /// Copies a font file into Tern's folder. Returns the families in it, or nil if it is not a font.
  public static func add(_ u: URL) -> [String]? {
    guard let d = CTFontManagerCreateFontDescriptorsFromURL(u as CFURL) as? [CTFontDescriptor], !d.isEmpty else { return nil }
    let to = folder.appendingPathComponent(u.lastPathComponent), fm = FileManager.default
    try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
    if !fm.fileExists(atPath: to.path) { guard (try? fm.copyItem(at: u, to: to)) != nil else { return nil } }
    _ = loaded; CTFontManagerRegisterFontsForURL(to as CFURL, .process, nil)
    lock.lock(); members = [:]; names = nil; sorts = nil; found = [:]; made = [:]; near = [:]; lock.unlock()
    return Array(Set(d.compactMap { CTFontDescriptorCopyAttribute($0, kCTFontFamilyNameAttribute) as? String })).sorted()
  }
  /// Every family, in alphabetical order. The first call takes a moment, so ask for it away from the main thread.
  public static var families: [String] {
    _ = loaded; lock.lock(); defer { lock.unlock() }
    if let n = names { return n }
    let n = (CTFontManagerCopyAvailableFontFamilyNames() as? [String] ?? []).filter { !$0.hasPrefix(".") }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    names = n; return n
  }
  /// Families that didn't come with the Mac, and those with at least one variable axis. Read once, which takes a moment.
  public static var kinds: (own: Set<String>, variable: Set<String>) {
    _ = families; lock.lock(); defer { lock.unlock() }; if let k = sorts { return k }; var own = Set<String>(), moving = Set<String>()
    for d in CTFontCollectionCreateMatchingFontDescriptors(CTFontCollectionCreateFromAvailableFonts(nil)) as? [CTFontDescriptor] ?? [] {
      guard let f = CTFontDescriptorCopyAttribute(d, kCTFontFamilyNameAttribute) as? String, !f.hasPrefix(".") else { continue }
      if let u = CTFontDescriptorCopyAttribute(d, kCTFontURLAttribute) as? URL, !u.path.hasPrefix("/System/") { own.insert(f) }
      if !moving.contains(f), let a = CTFontDescriptorCopyAttribute(d, kCTFontVariationAxesAttribute) as? [Any], !a.isEmpty { moving.insert(f) } }
    sorts = (own, moving); return sorts! }
  private static var sorts: (own: Set<String>, variable: Set<String>)?
  private static func faces(_ family: String) -> [(style: Style, face: CTFontDescriptor)] {
    _ = loaded; lock.lock(); defer { lock.unlock() }
    if let m = members[family] { return m }
    let ask = CTFontDescriptorCreateWithAttributes([kCTFontFamilyNameAttribute: family] as CFDictionary)
    let got = CTFontDescriptorCreateMatchingFontDescriptors(ask, NSSet(object: kCTFontFamilyNameAttribute)) as? [CTFontDescriptor] ?? []
    var seen = Set<String>()
    let m: [(style: Style, face: CTFontDescriptor)] = got.compactMap { d in
      guard let n = CTFontDescriptorCopyAttribute(d, kCTFontStyleNameAttribute) as? String, seen.insert(plain(n)).inserted else { return nil }
      let t = CTFontDescriptorCopyAttribute(d, kCTFontTraitsAttribute) as? [CFString: Any] ?? [:]
      return (Style(name: called(n, family), weight: t[kCTFontWeightTrait] as? CGFloat ?? 0, italic: (t[kCTFontSlantTrait] as? CGFloat ?? 0) != 0), d)
    }.sorted { ($0.style.italic ? 1 : 0, $0.style.weight, $0.style.name) < ($1.style.italic ? 1 : 0, $1.style.weight, $1.style.name) }
    members[family] = m; return m
  }
  public static func styles(_ family: String) -> [Style] { faces(family).map(\.style) }
  public static func has(_ family: String, _ style: String) -> Bool { face(family, style) != nil }
  /// The style closest to another family's, for when the user has chosen a new family.
  public static func nearest(_ family: String, to style: String, of old: String) -> String? {
    let key = [family, style, old]; lock.lock(); let known = near[key]; lock.unlock(); if let known { return known }
    let n = closest(family, to: style, of: old); lock.lock(); if near.count > 2000 { near = [:] }; near[key] = .some(n); lock.unlock(); return n }
  private static var near: [[String]: String?] = [:]
  private static func closest(_ family: String, to style: String, of old: String) -> String? {
    let all = faces(family).map(\.style); if let s = all.first(where: { plain($0.name) == plain(style) }) { return s.name }
    let p = plain(style), italic = p.contains("italic") || p.contains("oblique")
    let known: [(String, CGFloat)] = [("thin", -0.6), ("extralight", -0.5), ("ultralight", -0.5), ("semibold", 0.3), ("demibold", 0.3), ("extrabold", 0.56), ("heavy", 0.56), ("light", -0.4), ("medium", 0.23), ("bold", 0.4), ("black", 0.62)]
    let w = faces(old).first { plain($0.style.name) == p }?.style.weight ?? known.first { p.contains($0.0) }?.1 ?? 0
    return all.min { (($0.italic == italic) ? 0 : 1, abs($0.weight - w)) < (($1.italic == italic) ? 0 : 1, abs($1.weight - w)) }?.name
  }
  /// Styles have the names Figma knows them by, or it would miss the font. Its own Inter says "Semi Bold" and "Extra Bold", as 1,329 of 1,331 texts in real files do;
  /// the fonts from Google, such as Poppins and Open Sans, say "SemiBold".
  static func called(_ style: String, _ family: String) -> String {
    guard family == "Inter" else { return style }; return ["Semi", "Extra"].reduce(style) { s, w in s.replacingOccurrences(of: w + "Bold", with: w + " Bold").replacingOccurrences(of: w + "Light", with: w + " Light") } }
  /// "Semi Bold" and "SemiBold" are the same style; so are "Regular Italic" and "Italic".
  private static func plain(_ s: String) -> String {
    let t = String(s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    return t != "regular" && t.hasPrefix("regular") ? String(t.dropFirst(7)) : t
  }
  private struct Named: Hashable { let family, style: String }
  private static var found: [Named: CTFontDescriptor?] = [:]
  private static func face(_ family: String, _ style: String) -> CTFontDescriptor? {
    let key = Named(family: family, style: style); lock.lock(); let known = found[key]; lock.unlock(); if let known { return known }
    let p = plain(style), d = faces(family).first { plain($0.style.name) == p }?.face; lock.lock(); if found.count > 2000 { found = [:] }; found[key] = .some(d); lock.unlock(); return d }

  /// Everything a font is made from. Fonts are kept, because making one takes longer than arranging a short text with it.
  private struct Look: Hashable { let name: Named, size, optical: CGFloat, features: [String: Int], axes: [TextStyle.Axis] }
  private static var made: [Look: CTFont] = [:]

  /// The font for a style, or nil if it is not on this Mac.
  static func font(_ s: TextStyle, size: CGFloat? = nil) -> CTFont? {
    var s = s; if s.position > 0 { s.features[s.position == 1 ? "subs" : "sups"] = 1 }
    let key = Look(name: Named(family: s.family, style: s.style), size: size ?? s.size, optical: s.size, features: s.features, axes: s.variations)
    lock.lock(); let known = made[key]; lock.unlock(); if let known { return known }
    guard let f = make(s, size) else { return nil }
    lock.lock(); defer { lock.unlock() }; if let f = made[key] { return f }; if made.count > 400 { made = [:] }; made[key] = f; return f
  }
  private static func make(_ s: TextStyle, _ size: CGFloat?) -> CTFont? {
    guard let d = face(s.family, s.style) else { return nil }
    let f = CTFontCreateWithFontDescriptor(d, size ?? s.size, nil)
    var more: [CFString: Any] = [:]
    let on = s.features.sorted { $0.key < $1.key }.map { [kCTFontOpenTypeFeatureTag: $0.key, kCTFontOpenTypeFeatureValue: $0.value] as [CFString: Any] }
    if !on.isEmpty { more[kCTFontFeatureSettingsAttribute] = on }
    // Fonts with an optical size follow the size of the text, whatever size the outlines are read at.
    let axes = CTFontCopyVariationAxes(f) as? [[CFString: Any]] ?? [], optical = 0x6f70737a
    var set = CTFontCopyVariation(f) as? [Int: CGFloat] ?? [:]; let before = set
    for v in s.variations { set[v.tag] = v.value }
    if let a = axes.first(where: { $0[kCTFontVariationAxisIdentifierKey] as? Int == optical }), !s.variations.contains(where: { $0.tag == optical }), let lo = a[kCTFontVariationAxisMinimumValueKey] as? CGFloat, let hi = a[kCTFontVariationAxisMaximumValueKey] as? CGFloat { set[optical] = min(max(s.size, lo), hi) }
    if set != before { more[kCTFontVariationAttribute] = set }
    return more.isEmpty ? f : CTFontCreateCopyWithAttributes(f, size ?? s.size, nil, CTFontDescriptorCreateWithAttributes(more as CFDictionary))
  }
  private static var tracked: [String: Bool] = [:]
  /// How wide letters are, in points. macOS sets some fonts of its own closer or wider at each size (SF Pro at 17 points by 0.026 of the size).
  /// The format doesn't: there a letter is as wide as the font file says, and any spacing is the designer's.
  public static func widths(_ f: CTFont, _ g: [CGGlyph]) -> [CGSize] {
    var out = [CGSize](repeating: .zero, count: g.count); guard !g.isEmpty else { return out }; CTFontGetAdvancesForGlyphs(f, .horizontal, g, &out, g.count)
    let name = CTFontCopyPostScriptName(f) as String; lock.lock(); let known = tracked[name]; lock.unlock()
    let has = known ?? (CTFontCopyTable(f, 0x7472616B, []) != nil && !CTFontGetSymbolicTraits(f).contains(.traitColorGlyphs)); if known == nil { lock.lock(); tracked[name] = has; lock.unlock() }
    guard has else { return out }; let c = CTFontCopyGraphicsFont(f, nil), k = CTFontGetSize(f) / CGFloat(max(1, c.unitsPerEm)); var raw = [Int32](repeating: 0, count: g.count)
    guard c.getGlyphAdvances(glyphs: g, count: g.count, advances: &raw) else { return out }; for i in g.indices { out[i].width = CGFloat(raw[i]) * k }; return out }
  static func url(_ f: CTFont) -> URL? { CTFontCopyAttribute(f, kCTFontURLAttribute) as? URL }
}
