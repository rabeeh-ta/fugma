import Foundation
import CoreGraphics

/// A picture or an icon that can be taken out of a design.
public struct Asset {
  public enum Kind: Equatable, Sendable { case picture(String), icon }
  /// `node` is the first layer that has it, `uses` how many there are.
  public let kind: Kind, node: Node, name: String; public internal(set) var uses = 1
  /// The file only names the picture and doesn't have it.
  public internal(set) var missing = false
  public var picture: String? { if case .picture(let h) = kind { h } else { nil } }
}
public struct AssetSurvey { public internal(set) var list: [Asset] = [], seen = 0
  /// There were more layers than are looked at.
  public internal(set) var cut = false
  public init() {} }

extension Asset {
  /// The pictures a layer shows, the topmost first: fills lie under strokes.
  static func pictures(_ n: Node) -> [String] {
    guard !n.isGroup, n.p.type != "CANVAS" else { return [] }; var out: [String] = []
    for p in (n.p.allFills + (n.p.strokes ?? [])).reversed() where p.type == 5 && p.visible && p.opacity > 0 { if let h = p.image ?? p.gif?.hash, !h.isEmpty, !out.contains(h) { out.append(h) } }; return out }
  private static func painted(_ n: Node) -> Bool { (n.p.allFills + (n.p.strokes ?? [])).contains { $0.visible && $0.opacity > 0 } }
  private static let homes: Set<String> = ["FRAME", "SYMBOL", "INSTANCE"], drawn: Set<String> = ["VECTOR", "BOOLEAN_OPERATION", "STAR", "REGULAR_POLYGON"]
  static let icon: CGFloat = 64
  /// A small drawing without words or pictures: one shape, or a frame that only holds shapes. A frame with a color of its own is a button or a badge around one,
  /// and a frame with several drawings in it is a row of them. `kids` gives what is in a layer.
  public static func isIcon(_ n: Node, _ kids: (Node) -> [Node]) -> Bool {
    guard let z = n.p.size, max(z.width, z.height) <= icon, min(z.width, z.height) >= 1, max(z.width, z.height) >= 4, let t = n.p.type else { return false }
    if drawn.contains(t) { return painted(n) && pictures(n).isEmpty }; guard homes.contains(t) else { return false }; var count = 0, found = false
    func only(_ n: Node, _ deep: Int) -> Bool {
      guard deep < 8, n.isGroup || !painted(n) else { return false }; var frames = 0
      for k in kids(n) where k.p.visible != false {
        count += 1; guard count <= 80, let t = k.p.type else { return false }
        if homes.contains(t) { if !k.isGroup { frames += 1 }; guard frames < 2, only(k, deep + 1) else { return false }; continue }
        guard t != "TEXT", t != "TEXT_PATH", pictures(k).isEmpty else { return false }; if drawn.contains(t) { found = true } }
      return true }
    return only(n, 0) && found }
}

extension Scene {
  /// The pictures and icons in `l` and in everything inside it, each once, from the top. Call through `Engine.shared`. nil if `pause` ended it.
  public func assets(in l: [Node], _ a: Archive, icons: Bool = true, most: Int = 20_000, _ pause: @escaping () -> Bool) -> AssetSurvey? {
    var out = AssetSurvey(), at: [String: Int] = [:], ended = false, seen = Set<ObjectIdentifier>(); let first = Set(l.map(ObjectIdentifier.init))
    func go() -> Bool { if !ended, !pause() { ended = true }; return !ended }
    func kids(_ n: Node) -> [Node] { guard n.hasChildren, n.loaded || n.prepare(go) else { return [] }; return n.children }
    func add(_ key: String, _ x: Asset) { if let i = at[key] { out.list[i].uses += 1 } else { at[key] = out.list.count; out.list.append(x) } }
    walk(l, go) { n in
      guard seen.count < most else { out.cut = true; return false }; guard seen.insert(ObjectIdentifier(n)).inserted, n.p.visible != false || first.contains(ObjectIdentifier(n)) else { return false }
      let name = n.p.name ?? ""; for h in Asset.pictures(n) { var x = Asset(kind: .picture(h), node: n, name: name); x.missing = !a.has("images/" + h); add("p" + h, x) }
      guard icons, Asset.isIcon(n, kids) else { return n.p.type != "BOOLEAN_OPERATION" }
      // Many loose shapes beside each other are parts of a larger drawing.
      if !n.hasChildren || n.p.type == "BOOLEAN_OPERATION", !first.contains(ObjectIdentifier(n)), let up = n.parent, kids(up).filter({ !$0.hasChildren && $0.p.type != "TEXT" }).count > 4 { return false }
      add(key(icon: n, kids), Asset(kind: .icon, node: n, name: name)); return false }
    out.seen = seen.count; return ended ? nil : out }
  /// The same icon in the same size and colors is one. Without a component only the layer itself is.
  private func key(icon n: Node, _ kids: (Node) -> [Node]) -> String {
    guard let c = component(of: n) ?? (n.p.type == "SYMBOL" ? n.index : nil), let z = n.p.size else { return "l\(ObjectIdentifier(n).hashValue)" }; var looks: [String] = []
    func go(_ n: Node) { for k in kids(n) where k.p.visible != false { looks.append((mark(k, .fill) ?? "") + "/" + (mark(k, .stroke) ?? "")); go(k) } }; go(n)
    return "c\(c) \(Int(z.width.rounded()))x\(Int(z.height.rounded())) " + looks.joined(separator: ";") }
}

extension Archive {
  /// Whether something of this name is in the file, or was added since.
  public func has(_ name: String) -> Bool { entries[name].map { $0.size > 0 } ?? (added[name]?.isEmpty == false) }
}
/// What kind of file some bytes are, from how they begin. nil when that isn't known.
public func fileEnding(of d: Data) -> String? {
  let b = [UInt8](d.prefix(16)); func at(_ i: Int, _ s: String) -> Bool { b.count >= i + s.utf8.count && b[i..<i + s.utf8.count].elementsEqual(s.utf8) }
  if b.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "png" }; if b.starts(with: [0xFF, 0xD8, 0xFF]) { return "jpg" }; if at(0, "GIF8") { return "gif" }; if at(0, "RIFF"), at(8, "WEBP") { return "webp" }
  if b.starts(with: [0x49, 0x49, 0x2A, 0]) || b.starts(with: [0x4D, 0x4D, 0, 0x2A]) { return "tiff" }; if at(0, "BM") { return "bmp" }
  if at(4, "ftyp") { return at(8, "avif") || at(8, "avis") ? "avif" : ["heic", "heix", "hevc", "mif1", "msf1"].contains { at(8, $0) } ? "heic" : at(8, "qt") ? "mov" : "mp4" }
  return nil }
