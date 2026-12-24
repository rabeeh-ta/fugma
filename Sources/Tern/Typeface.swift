import AppKit
import CoreText

/// The typeface of the interface: Inter, which Figma uses too (Open Font License, see assets/inter).
/// It is read from the app's own files and never registered, so designs, the list of fonts and the search for missing fonts don't know it is there.
enum Typeface {
  private static let file: CTFontDescriptor? = Bundle.main.url(forResource: "InterVariable", withExtension: "ttf").flatMap { (CTFontManagerCreateFontDescriptorsFromURL($0 as CFURL) as? [CTFontDescriptor])?.first }
  private static var made: [Int: NSFont] = [:]; private static let lock = NSLock()
  private static let wght = 0x77676874, opsz = 0x6F70737A
  /// Figma's interface has two weights: 450 for words and 550 for headings and what is chosen.
  private static func thick(_ w: NSFont.Weight) -> CGFloat { w.rawValue >= NSFont.Weight.bold.rawValue ? 650 : w.rawValue >= NSFont.Weight.semibold.rawValue ? 550 : 450 }
  static func font(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
    let t = thick(weight), key = Int(size * 100) * 1000 + Int(t); lock.lock(); defer { lock.unlock() }; if let f = made[key] { return f }
    let f: NSFont = file.map { CTFontCreateWithFontDescriptor(CTFontDescriptorCreateCopyWithAttributes($0, [kCTFontVariationAttribute: [wght: t, opsz: min(max(size, 14), 32)]] as CFDictionary), size, nil) as NSFont } ?? .systemFont(ofSize: size, weight: weight)
    made[key] = f; return f }
  /// Whether the file was found. A build started outside its app may be without it.
  static var there: Bool { file != nil }
}
