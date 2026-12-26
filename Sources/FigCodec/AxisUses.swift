import Foundation
import CoreGraphics

extension Scene {
  /// How the axes of a variable font are set in this file, apart from its named styles, the most used first: "the most frequently used axis settings", https://help.figma.com/hc/en-us/articles/5579502031511.
  /// Call through `Engine.shared`. nil if `pause` ended it.
  public func axisUses(_ family: String, most: Int = 5, _ pause: () -> Bool = { true }) -> [(axes: [TextStyle.Axis], count: Int)]? {
    var plain = TextStyle(); plain.family = family; let named = Fonts.styles(family).map { s -> [Int: CGFloat] in plain.style = s.name; return Dictionary(Fonts.axes(plain).map { ($0.tag, $0.now) }) { a, _ in a } }; guard named.contains(where: { !$0.isEmpty }) else { return [] }
    var out: [[TextStyle.Axis]: Int] = [:], order: [[TextStyle.Axis]] = []
    for i in heads.indices { if i % 256 == 0, !pause() { return nil }; guard kind(i) == "TEXT", !doc.bytes(i).isEmpty else { continue }
      // Layers as they came with the file are only looked through, those changed since are read.
      var some = i >= doc.nodes.count || doc.edits[i] != nil; if !some { try? doc.visit(i) { f, _ in if f.name == "fontVariations" { some = true } } }; guard some, let f = try? own(i) else { continue }
      var s = TextStyle(); guard (try? apply(f.filter { ["fontName", "fontVariations"].contains($0.key) }, to: &s)) != nil, s.family == family, !s.variations.isEmpty else { continue }
      let v = s.variations.map { TextStyle.Axis(tag: $0.tag, value: ($0.value * 100).rounded() / 100) }.sorted { $0.tag < $1.tag }
      // What a named style says already is in the list under its name.
      guard !named.contains(where: { n in v.allSatisfy { a in n[a.tag].map { abs($0 - a.value) < 0.5 } ?? true } }) else { continue }; if out[v] == nil { order.append(v) }; out[v, default: 0] += 1 }
    return order.enumerated().sorted { (-out[$0.element]!, $0.offset) < (-out[$1.element]!, $1.offset) }.prefix(most).map { ($0.element, out[$0.element]!) } }
}
