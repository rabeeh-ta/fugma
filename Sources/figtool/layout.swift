import Foundation
import CoreGraphics
import FigCodec

/// Checks for frames that arrange their own layers.
struct LayoutCheck {
  let zip: Archive, doc: FigDocument, scene: Scene
  func run(_ a: [String]) throws -> Bool {
    switch a[2] {
    case "layoutsurvey": try survey()
    case "layoutcheck": try check(false); try check(true)
    case "layoutshow": for i in a[3...] { print(Solver.show(try scene.layer(Int(i)!))) }
    default: return false }
    return true
  }
  func survey() throws {
    let names: Set<String> = ["type", "visible", "stackMode", "stackPadding", "stackJustify", "stackAlign", "stackCounterAlign", "stackWidth", "stackHeight", "stackPrimarySizing", "stackPrimaryAlignItems", "stackCounterAlignItems", "stackChildPrimaryGrow", "stackChildAlignSelf", "stackPositioning", "stackReverseZIndex",
      "stackWrap", "stackPercentChildrenShrink", "minSize", "maxSize", "stackCounterAlignContent", "stackLayoutVersion", "stackCounterSizing", "bordersTakeSpace", "horizontalConstraint", "verticalConstraint", "textAutoResize", "targetAspectRatio", "proportionsConstrained", "stackChildMarginTop", "stackChildMarginLeft", "stackSpacing"]
    var t: [String: Int] = [:]
    for i in 0..<scene.total() where scene.climb(i) != nil { let f = try scene.fields(i, names), k = f["type"] as? String ?? "?", stacked = (f["stackMode"] as? String ?? "NONE") != "NONE"
      for (n, v) in f where n != "type" { if n == "visible" { continue }
        let s: String = n.hasSuffix("Size") || n == "targetAspectRatio" || n.contains("Margin") || n == "stackSpacing" || n == "stackLayoutVersion" ? "" : "\(v)"; let kind = n.hasPrefix("stack") && !n.contains("Child") && n != "stackPositioning" ? (stacked ? "" : "(no layout) ") : k + " "
        t["\(n) \(kind)\(s)", default: 0] += 1 }
      if stacked { t["frames \(f["stackMode"]!) \(k)", default: 0] += 1; for n in ["stackPrimarySizing", "stackCounterSizing", "stackPrimaryAlignItems", "stackCounterAlignItems", "bordersTakeSpace"] where f[n] == nil { t["missing \(n)", default: 0] += 1 } } }
    for (k, v) in t.sorted(by: { $0.key < $1.key }) { print(v, k) }
  }

  /// Every layer on every page, without the contents of component copies. One page is held in memory at a time.
  func pages(hidden: Bool = true, _ f: (Node, Int) throws -> Void) throws {
    func go(_ n: Node, _ p: Int) throws { if !hidden, n.p.visible == false { return }; try f(n, p); if n.p.type != "INSTANCE" { for k in n.children { try go(k, p) } } }
    for p in scene.pages.indices { try autoreleasepool { scene.trim(); for i in try scene.emptyPage(p).1 { try autoreleasepool { try go(scene.layer(i), p) } } } } }
  /// Arranges every frame again and compares with where the file has things. Sizes of contents are the file's.
  func check(_ hidden: Bool) throws {
    var all = 0, ok = 0, fine = 0, why: [String: (Int, [String])] = [:], t = 0.0
    try pages(hidden: hidden) { n, _ in
      guard let m = n.p.stack, m != 0, n.p.type != "INSTANCE" else { return }
      all += 1; if m == 3 { why["grid", default: (0, [])].0 += 1; return }
      let t0 = Date(), bad = Solver.off(n); if Solver.off(n, 0.005) == nil { fine += 1 }; t += Date().timeIntervalSince(t0)
      guard let bad else { ok += 1; return }
      let f = n.p.flow, kids = n.children.filter { $0.p.visible != false && $0.p.absolute != true }
      let l = [bad, f?.wrap == true ? "wrap" : "", f?.alignCross == 3 ? "baseline" : "", kids.isEmpty ? "empty" : "", f?.borders == true && (n.p.strokes ?? []).contains(where: \.visible) ? "lines" : "", kids.contains { abs($0.p.transform?.b ?? 0) > 1e-6 } ? "turned" : "", f?.alignMain == 4 || f?.alignMain == 3 ? "between\(f!.alignMain!)" : "", f?.least != nil || f?.most != nil ? "limits" : "", kids.contains { $0.p.flow?.least != nil || $0.p.flow?.most != nil } ? "kid limits" : ""].filter { !$0.isEmpty }.joined(separator: " ")
      why[l, default: (0, [])].0 += 1; if why[l]!.1.count < 4 { why[l]!.1.append("\(n.index)") } }
    print(hidden ? "Hidden ones too:" : "Shown:", "frames \(all), same within 0.05: \(ok) (\(String(format: "%.3f", Double(ok) / Double(all) * 100))%), within 0.005: \(fine), \(String(format: "%.1f", t / Double(all) * 1e6)) us each")
    for (k, v) in why.sorted(by: { $0.value.0 > $1.value.0 }) { print(v.0, k, v.1) }
  }
}
