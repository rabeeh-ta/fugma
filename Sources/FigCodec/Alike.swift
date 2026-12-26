import Foundation
import CoreGraphics

/// What two layers can have in common.
public enum Alike: Int, CaseIterable, Sendable { case all, fill, stroke, effect, text, font, component, variant
  public var title: String { ["Properties", "Fill", "Stroke", "Effect", "Text properties", "Font", "Instance", "Variant"][rawValue] } }

extension Scene {
  /// Goes through layers and everything in them, building what isn't there yet. `f` says whether to look inside a layer.
  /// Call through `Engine.shared`; `pause` lets others in and ends the walk by returning false.
  func walk(_ from: [Node], _ pause: () -> Bool, _ f: (Node) -> Bool) {
    var todo = Array(from.reversed()), n = 0
    while let k = todo.popLast() {
      n += 1; if n % 32 == 0, !pause() { return }
      guard f(k), k.hasChildren else { continue }
      if !k.loaded, !k.prepare(pause) { return }; todo += k.children.reversed() }
  }
  private func locked(_ n: Node) -> Bool { n.p.pinned == true }

  private func mark(_ l: [Paint]?) -> String? {
    let l = (l ?? []).filter { $0.visible && $0.opacity > 0 }; if l.isEmpty { return nil }
    func c(_ v: [CGFloat]) -> String { SwapFinder.bytes(v).map(String.init).joined(separator: ",") }
    return l.map { p in "\(p.type) \(Int((p.opacity * 100).rounded())) \(p.blend) " + (p.type == 0 ? c(p.color) : p.type < 5 ? p.stops.map { "\(c($0.0))@\(Int(($0.1 * 100).rounded()))/\(Int(($0.0[3] * 100).rounded()))" }.joined(separator: " ") : p.image ?? "\(p.pattern?.source ?? 0)") }.joined(separator: "|") }
  /// What a layer has of this kind, for comparing. nil when it has none.
  func mark(_ n: Node, _ a: Alike) -> String? {
    let p = n.p; if ["CANVAS", "SECTION"].contains(p.type ?? ""), a != .fill { return nil }
    switch a {
    // Fill, stroke, effect and how a text is set, all at once.
    case .all: let l = [Alike.fill, .stroke, .effect, .text].map { mark(n, $0) }; return l.allSatisfy { $0 == nil } ? nil : (p.type == "TEXT" ? "text " : "") + l.map { $0 ?? "-" }.joined(separator: " / ") + (l[1] == nil ? "" : " \(n.strokeSides) \(p.strokeAlign ?? 0)")
    case .fill: return p.type == "LINE" || p.type == "CANVAS" || n.isGroup ? nil : mark(p.fills)
    case .stroke: return n.isGroup ? nil : mark(p.strokes)
    case .text: guard p.type == "TEXT", let f = p.font else { return nil }; return f.prefix(2).joined(separator: "|") + "|\(p.fontSize ?? 0)"
    case .font: return p.type == "TEXT" ? p.font?.first : nil
    case .effect: let l = (p.effects ?? []).filter(\.visible); return l.isEmpty ? nil : l.map { "\($0.type) \($0.offset) \($0.radius) \($0.spread) \($0.type < 2 ? $0.color.map { Int(($0 * 255).rounded()) } : [])" + ($0.mixes ? " \($0.blend)" : "") }.joined(separator: "|")
    // Instances of the same component, whatever variant they show, and those that show the same variant.
    case .component: return component(of: n).map { String(setOf($0) ?? $0) }
    case .variant: return component(of: n).flatMap { setOf($0) == nil ? nil : String($0) } }
  }
  /// The rest of how a text is set, which takes longer to read.
  private func setting(_ n: Node) -> String { guard let m = try? textModel(n) else { return "" }; let s = m.style(at: 0); return "\(s.line) \(s.spacing) \(s.textCase) \(s.decoration)" }

  /// The kinds of likeness that mean something for these layers.
  public func likenesses(_ l: [Node]) -> [Alike] { Alike.allCases.filter { a in l.prefix(2000).contains { mark($0, a) != nil } } }
  /// Every locked layer on the page, outside of instances. nil if `pause` ended it.
  public func lockedLayers(on page: Node, _ pause: @escaping () -> Bool) -> [Node]? {
    var out: [Node] = [], ended = false; walk(page.children, { if !pause() { ended = true }; return !ended }) { n in if locked(n) { out.append(n) }; return n.p.type != "INSTANCE" }; return ended ? nil : out }
  /// Every layer on the page that has the same fill, font and so on as one of `l`, up to `most`. Hidden and locked layers, and what is in them, are left out. nil if `pause` ended it.
  public func alike(_ l: [Node], _ a: Alike, on page: Node, most: Int = 20_000, _ pause: @escaping () -> Bool) -> [Node]? {
    var want: [String: Set<String>] = [:], ended = false, out: [Node] = []
    for n in l { if let m = mark(n, a) { want[m, default: []].insert(a == .text || a == .all && n.p.type == "TEXT" ? setting(n) : "") } }; guard !want.isEmpty else { return [] }
    walk(page.children, { if !pause() { ended = true }; return !ended }) { n in
      guard n.p.visible != false, out.count < most, !locked(n) else { return false }
      if let m = mark(n, a), let w = want[m], !(a == .text || a == .all && n.p.type == "TEXT") || w.contains(setting(n)) { out.append(n) }
      return true }
    return ended ? nil : out
  }
}
