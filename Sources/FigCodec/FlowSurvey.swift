import Foundation
import CoreGraphics

/// How often Tern comes to what stands in a file: frames with auto layout, and texts. For figtool; only counts and record numbers are told, no names.
/// A design from Figma holds what Figma itself worked out, so each difference is a place to look at.
public enum FlowSurvey {
  /// `deep`: also what is inside component copies.
  public static func run(_ s: Scene, deep: Bool) throws -> [String] {
    var all: [String: Int] = [:], bad: [String: Int] = [:], ex: [String: [Int]] = [:], texts = 0, noFont = 0, odd: [String: (n: Int, ex: [Int])] = [:]
    func kind(_ n: Node) -> String {
      let f = n.p.flow, m = n.p.stack ?? 0; var l = [m == 1 ? "row" : m == 2 ? "column" : "grid"]
      if f?.wrap == true { l.append("wraps") }; if n.autoGap != nil { l.append("auto gap") }; if f?.alignCross == 3 { l.append("baseline") }; if f?.borders == true { l.append("strokes count") }
      if (n.p.gap ?? 0) < 0 { l.append("overlaps") }; if n.newLayout { l.append("new layout") }
      if n.insideInstance || n.p.type == "INSTANCE" { l.append(n.enlargement == 1 ? "in a copy" : "in a scaled copy") }
      return l.joined(separator: ", ") }
    func turned(_ n: Node) -> Bool { n.children.contains { k in k.flows && k.p.transform.map { abs($0.b) > 1e-6 || abs($0.c) > 1e-6 } == true } }
    func limited(_ n: Node) -> Bool { ([n] + n.children).contains { $0.p.flow?.least != nil || $0.p.flow?.most != nil } }
    for i in s.pages.indices { try autoreleasepool { let page = try s.page(i); var todo = page.children
      while let n = todo.popLast() { if deep || n.p.type != "INSTANCE" { todo += n.children }
        if n.arranges { let k = kind(n); all[k, default: 0] += 1
          if let why = Solver.off(n) { let w = k + ": " + why + (turned(n) ? ", something turned in it" : "") + (limited(n) ? ", with limits" : ""); bad[w, default: 0] += 1; if ex[w, default: []].count < 4 { ex[w, default: []].append(n.index) } } }
        if n.p.type == "TEXT", !n.insideInstance, let m = try? s.textModel(n), !m.text.isEmpty { texts += 1
          guard m.missingFonts.isEmpty else { noFont += 1; continue }; guard let l = s.laid(m) else { continue }
          func no(_ w: String) { odd[w, default: (0, [])].n += 1; if odd[w]!.ex.count < 6 { odd[w]!.ex.append(n.index) } }
          let rows = Set((n.p.glyphs ?? []).map { ($0.position.y * 2).rounded() }).count, z = n.p.size ?? .zero
          if rows > 0, rows != l.listed.filter({ !$0.range.isEmpty }).count { no("other number of lines, kind \(m.autoSize)") } else if m.autoSize > 0, !m.truncates, abs(l.size.height - z.height) > 0.6 { no("other height, kind \(m.autoSize)") }
          else if m.autoSize == 1, abs(l.size.width - z.width) > 1.1 { no("other width") } } }
      withExtendedLifetime(page) {} } }
    var out = all.sorted { $0.value > $1.value }.map { k, v in "\(v) \(k)" }; let wrong = bad.values.reduce(0, +)
    out.append("--- \(wrong) of \(all.values.reduce(0, +)) frames come out differently")
    out += bad.sorted { $0.value > $1.value }.prefix(40).map { "\($0.value) \($0.key) \(ex[$0.key]!)" }
    out.append("--- \(odd.values.reduce(0) { $0 + $1.n }) of \(texts - noFont) texts come out differently, \(noFont) without their font"); out += odd.sorted { $0.value.n > $1.value.n }.map { "\($0.value.n) \($0.key) \($0.value.ex)" }
    return out }
}

/// Lengths in component copies: how often what a design program worked out for a layer differs from what Tern comes to. For figtool; only counts are told.
public enum CopySurvey {
  public static func run(_ s: Scene) throws -> [String] {
    struct One { let id: Int, scaled: Bool, v: [(String, [CGFloat])] }
    func all(_ i: Int) throws -> [One] { try autoreleasepool { s.trim(); let page = try s.page(i); var todo = page.children, out: [One] = []
      while let n = todo.popLast() { todo += n.children; guard n.insideInstance || n.p.type == "INSTANCE" else { continue }; let p = n.p, f = p.flow
        out.append(One(id: n.index, scaled: abs(n.enlargement - 1) > 1e-6, v: [("stroke", [p.strokeWeight ?? -1]), ("corners", p.radii ?? []), ("sides", p.sides ?? []), ("gap", [p.gap ?? 0]), ("padding", f?.pads.map { $0 ?? 0 } ?? [0, 0, 0, 0]), ("row gap", [f?.crossGap ?? 0]), ("limits", [f?.least, f?.most].flatMap { [$0?.width ?? 0, $0?.height ?? 0] }),
          ("effects", (p.effects ?? []).flatMap { [$0.radius, $0.spread, $0.offset.x, $0.offset.y, CGFloat($0.type)] + $0.color.prefix(4) }), ("letters", [p.fontSize ?? 0]), ("size", [p.size?.width ?? 0, p.size?.height ?? 0])])) }
      withExtendedLifetime(page) {}; return out } }
    var n = [0, 0], bad: [String: (n: Int, ex: [String])] = [:]; defer { Table.keepsLengths = false; s.trim() }
    for i in s.pages.indices { Table.keepsLengths = true; let a = try all(i); Table.keepsLengths = false; let b = try all(i); guard a.count == b.count else { bad["another number of layers", default: (0, [])].n += 1; continue }
      for (x, y) in zip(a, b) { n[x.scaled ? 1 : 0] += 1
        for (u, w) in zip(x.v, y.v) where u.1.count != w.1.count || zip(u.1, w.1).contains(where: { abs($0 - $1) > 0.01 && !($0.isNaN && $1.isNaN) }) { let k = u.0 + (x.scaled ? ", scaled" : ""); bad[k, default: (0, [])].n += 1
          if bad[k]!.ex.count < 3 { func t(_ l: [CGFloat]) -> String { l.map { "\(($0 * 1000).rounded() / 1000)" }.joined(separator: " ") }; bad[k]!.ex.append("#\(x.id) file \(t(u.1)) | here \(t(w.1))") } } } }
    return ["\(n[0]) layers in copies, \(n[1]) in scaled ones"] + bad.sorted { $0.value.n > $1.value.n }.map { "\($0.value.n) \($0.key)\n    " + $0.value.ex.joined(separator: "\n    ") } + (bad.isEmpty ? ["all lengths the same"] : []) }
}
