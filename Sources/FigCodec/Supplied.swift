import Foundation
import CoreGraphics

/// In what an instance changes, Figma often writes only the link to a variable and leaves out the value it has there: the finished sizes and places stand elsewhere in the file.
/// Those hold until something in the instance changes. From then on the value has to come from the variable, or the one of the component would count.
extension Scene {
  private static let plain: [Int: String] = [2: "paragraphSpacing", 3: "paragraphIndent", 4: "strokeWeight", 5: "stackSpacing", 6: "stackHorizontalPadding", 7: "stackVerticalPadding", 8: "stackPaddingRight", 9: "stackPaddingBottom", 14: "rectangleTopLeftCornerRadius",
    15: "rectangleTopRightCornerRadius", 16: "rectangleBottomLeftCornerRadius", 17: "rectangleBottomRightCornerRadius", 18: "borderTopWeight", 19: "borderBottomWeight", 20: "borderLeftWeight", 21: "borderRightWeight", 23: "stackCounterSpacing", 32: "fontSize", 41: "gridRowGap", 42: "gridColumnGap"]
  /// The values that links among these fields lead to and that aren't written beside them. `picks`: the modes in force there. `base`: what the layer has otherwise, for a font or a size of which a variable decides one half.
  func supplied(_ f: [String: Data], _ picks: [GUID: GUID] = [:], base: [String: Data] = [:]) throws -> [String: Data] {
    guard Self.maps.contains(where: { f[$0] != nil }) else { return [:] }
    var out: [String: Data] = [:], size: [Int: CGFloat] = [:], font: [Int: Modes.Value] = [:]
    for m in Self.maps { for l in try leads(f[m]) { guard let g = l.to, let v = modes.follow(g, picks) else { continue }; let x: CGFloat? = if case .number(let d) = v { CGFloat(d) } else { nil }
      switch l.field {
      case 10: if f["visible"] == nil, let b = v.shows { out["visible"] = Data([b ? 1 : 0]) }
      case 12, 13: if let x { size[l.field] = max(x, 0) }
      case 28, 29: font[l.field] = v
      case 31: if f["opacity"] == nil, let x { out["opacity"] = encoded(min(max(x / 100, 0), 1)) }
      case 34, 36: let k = l.field == 34 ? "letterSpacing" : "lineHeight"; if f[k] == nil, let x { out[k] = try rewrite("Number", Data([0]), ["value": encoded(l.field == 36 ? max(x, 0.01) : x), "units": enumeration("NumberUnits", "PIXELS")]) }
      case 1: if let x { for k in ["cornerRadius", "rectangleTopLeftCornerRadius", "rectangleTopRightCornerRadius", "rectangleBottomLeftCornerRadius", "rectangleBottomRightCornerRadius"] where f[k] == nil { out[k] = encoded(max(x, 0)) } }
      default: if let k = Self.plain[l.field], f[k] == nil, let x { out[k] = encoded(x) } } } }
    if f["size"] == nil, !size.isEmpty { let has = try base["size"].map { try read($0) { try $0.point() } }; if let w = size[12] ?? has?.x, let h = size[13] ?? has?.y { out["size"] = encoded(w, h) } }
    if f["fontName"] == nil, !font.isEmpty, let was = base["fontName"], let q = try? fields("FontName", was) {
      func word(_ v: Modes.Value?) -> String? { if case .text(let t)? = v, !t.isEmpty { return t }; return nil }; let family = try word(font[28]) ?? q["family"].map { try read($0) { try $0.string() } } ?? "", style: String? = if case .number(let w)? = font[29] { Self.weight(w) } else { word(font[29]) }
      let face = try style ?? q["style"].map { try read($0) { try $0.string() } } ?? "Regular"; let now = try rewrite("FontName", was, ["family": encoded(text: family), "style": encoded(text: face), "postscript": encoded(text: "")]); if now != was { out["fontName"] = now } }
    return out }
  /// The width and the height that variables decide in these fields, nil when none does. Such a size counts as it stands, however much larger the layer shows its component:
  /// in real files an icon drawn at 0.875 of its component is 16 wide where the variable says 16. Any other size there is in the measure of the component.
  func sized(_ f: [String: Data]) throws -> (w: CGFloat?, h: CGFloat?)? {
    var out: (w: CGFloat?, h: CGFloat?)?; for m in Self.maps { for l in try leads(f[m]) where l.field == 12 || l.field == 13 { var o = out ?? (nil, nil); if let g = l.to, case .number(let d)? = modes.follow(g, [:]) { if l.field == 12 { o.w = CGFloat(max(d, 0)) } else { o.h = CGFloat(max(d, 0)) } }; out = o } }
    return out }
  /// The layer of a component that a change at this path is about, down through copies in copies.
  private func layer(at path: [GUID], in main: Int, _ list: [Change], _ known: inout [Int: [GUID: Int]]) throws -> Int? {
    var m = main; for (k, g) in path.enumerated() {
      if known[m] == nil { known[m] = Dictionary(try family(m).map { (try key($0), $0) }, uniquingKeysWith: { a, _ in a }) }; guard let i = known[m]![g] else { return nil }; if k == path.count - 1 { return i }
      let way = Array(path[0...k]), other = try list.first { $0.path == way }.flatMap { try fields("NodeChange", $0.data)["overriddenSymbolID"] }.map { try read($0) { try $0.guid() } }; guard let c = (try other ?? load(i).symbol).flatMap({ byGUID[$0] }) else { return nil }; m = c }
    return nil }
  /// A record of an instance with those values written beside the links in its changes, for a file that may not have the variables.
  func besides(_ d: Data, _ picks: [GUID: GUID]) throws -> Data {
    let f = try fields("NodeChange", d); guard let raw = f["symbolData"] else { return d }; var list = try overrides(f), hit = false, known: [Int: [GUID: Int]] = [:]
    let main = try fields("SymbolData", raw)["symbolID"].flatMap { byGUID[try read($0) { try $0.guid() }] }
    for i in list.indices { let e = try fields("NodeChange", list[i].data); var add = try supplied(e, picks)
      // Without its variable a size is read in the measure of the component again.
      if try sized(e) != nil, let z = try (add["size"] ?? e["size"]).map({ try read($0) { try $0.point() } }), let main, let l = try layer(at: list[i].path, in: main, list, &known), let k = try load(l).factor, abs(k - 1) > 1e-6, k > 0 { add["size"] = encoded(z.x / k, z.y / k) }
      if !add.isEmpty { hit = true; list[i].data = try rewrite("NodeChange", list[i].data, add.mapValues { .some($0) }) } }
    return hit ? try rewrite("NodeChange", d, ["symbolData": with(raw, list)]) : d }
}

extension Scene {
  /// For tests: lets a variable decide the size of a layer in an instance, only as a link, as files from Figma have it on icons that are drawn smaller than their component.
  public func tieSize(of n: Node, to g: GUID) throws { _ = try step { s in note(n, s); try link(n, [12, 13], follows(g, "FLOAT")); if let h = n.outer { _ = try relist(h.index) { a, _ in let at = try spot(n).path; try set(&a, at, ["size": nil as Data?]) }; try renew(h) } } }
  /// For tests: takes the values away that stand beside links in what an instance changes, so that it is written the way Figma often does. Says how many.
  public func leaveLinksAlone(in copy: Node) throws -> Int {
    var n = 0; _ = try step { s in note(copy, s); try relist(copy.index) { a, _ in for i in a.indices { let e = try fields("NodeChange", a[i].data); var bare = e; for m in Self.maps { for l in try leads(e[m]) { for (k, c) in Bound.fields where c.contains(l.field) && k != "size" { bare[k] = nil } } }
      let gone = e.keys.filter { bare[$0] == nil }; if !gone.isEmpty { n += gone.count; a[i].data = try rewrite("NodeChange", a[i].data, Dictionary(uniqueKeysWithValues: gone.map { ($0, nil as Data?) })) } } }; try renew(copy) }
    return n }
}

/// For tests: whether reading those values changes how anything looks that nobody has touched.
public enum SuppliedSurvey {
  public static func run(_ s: Scene) throws -> [String] {
    var layers = 0, kinds: [String: Int] = [:], first: [String: [String]] = [:], hosts = 0
    for i in s.heads.indices where s.kind(i) == "INSTANCE" && !s.isGone(i) {
      func made(_ on: Bool) throws -> Node { Table.supplies = on; s.tables[i] = nil; defer { Table.supplies = true; s.tables[i] = nil }; let n = try s.layer(i); func all(_ n: Node) { n.children.forEach(all) }; all(n); return n }
      guard let a = try? made(false), let b = try? made(true) else { continue }; hosts += 1
      func go(_ a: Node, _ b: Node) { layers += 1; let p = a.p, q = b.p, x = p.flow, y = q.flow; func say(_ k: String, _ u: String, _ v: String) { if u != v { kinds[k, default: 0] += 1; if first[k, default: []].count < 5 { first[k, default: []].append("#\(a.index) in #\(i): \(u) -> \(v)") } } }
        func n(_ v: CGFloat?) -> String { v.map { "\(($0 * 100).rounded() / 100)" } ?? "-" }
        say("size", n(p.size?.width) + "x" + n(p.size?.height), n(q.size?.width) + "x" + n(q.size?.height)); say("padding", "\(x?.pads.map(n) ?? ["-", "-", "-", "-"])", "\(y?.pads.map(n) ?? ["-", "-", "-", "-"])"); say("gap", n(p.gap), n(q.gap)); say("corners", "\(p.radii?.map(n) ?? [])", "\(q.radii?.map(n) ?? [])")
        say("opacity", n(p.opacity), n(q.opacity)); say("stroke", n(p.strokeWeight), n(q.strokeWeight)); say("visible", "\(p.visible ?? true)", "\(q.visible ?? true)"); say("letters", n(p.fontSize), n(q.fontSize)); for (c, d) in zip(a.children, b.children) { go(c, d) } }
      go(a, b) }
    return ["\(hosts) instances, \(layers) layers; read differently: " + (kinds.isEmpty ? "none" : kinds.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))] + first.sorted { $0.key < $1.key }.map { "  \($0.key): " + $0.value.joined(separator: "; ") } }
}
