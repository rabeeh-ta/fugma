import Foundation
import CoreGraphics

extension StyleKind {
  /// Where a style of this kind keeps what it holds. Text has many fields instead.
  var field: String { switch self { case .fill: return "fillPaints"; case .text: return ""; case .effect: return "effects"; case .grid: return "layoutGrids" } }
}

/// A style that is being put together. Nothing of it is in the design before it is made.
public struct StyleDraft {
  public let kind: StyleKind
  public var name = "", note = ""
  /// What it holds now, for showing and changing it.
  public fileprivate(set) var look: SharedStyle
  /// How its text is set, for a text style.
  public fileprivate(set) var words: TextModel?
  /// Its values as they are written, and what else a text says about how it is laid out.
  fileprivate var values: [String: Data], extra: [String: Data] = [:]
  fileprivate let bench: Bench?
  /// Why it can't be made yet, or nil.
  public var isNamed: Bool { !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}
/// A record that is only there while a draft is changed, so that a draft can do whatever a style can. `gone` is the step that brings it back.
private final class Bench { var gone: Step, node: Int; init(_ s: Step, _ i: Int) { gone = s; node = i } }

extension Scene {
  /// A new style with the values it starts from.
  public func draft(_ k: StyleKind) throws -> StyleDraft {
    switch k {
    case .text: return try drafted(text: ["fontName": encoded(text: "Inter") + encoded(text: "Regular") + encoded(text: ""), "fontSize": encoded(12.0 as CGFloat), "lineHeight": encoded(100.0 as CGFloat) + encoded(2), "letterSpacing": encoded(0.0 as CGFloat) + encoded(2)], [:])
    case .grid: var l: [Data] = []; try turn(&l, .add(LayoutGrid(.squares))); return try drafted(k, encoded(list: l))
    case .fill: return try draft(drafted(k, Data([0])), .paint(.add))
    case .effect: return try draft(drafted(k, Data([0])), .effect(.add(1))) } }
  /// A new style with what a layer has in this place.
  public func draft(_ slot: StyleSlot, from n: Node) throws -> StyleDraft {
    let v = try merged(n); if slot == .text { return try drafted(text: settled(v), v) }
    var raw = v[slot.values]; if slot == .grid, let i = styleRecord(v[slot.link]), style(at: i) != nil { raw = try own(i)[slot.values] ?? raw }
    guard let d = raw, try !items(slot.kind == .effect ? "Effect" : slot == .grid ? "LayoutGrid" : "Paint", d).isEmpty else { throw Refusal(message: slot == .effect ? "This layer has no effects to make a style from" : slot == .grid ? "This frame has no layout guide to make a style from" : "This layer has no \(slot == .fill ? "fill" : "stroke") to make a style from") }
    return try drafted(slot.kind, d) }
  /// A new style with one fill.
  public func draft(_ f: LooseFill) throws -> StyleDraft { try drafted(.fill, encoded(list: [f.data])) }
  private func drafted(text set: [String: Data], _ v: [String: Data]) throws -> StyleDraft {
    var x = SharedStyle(node: -1, id: 0, kind: .text, name: "", note: "", key: nil, version: "", order: ""); let own = set.filter { Self.textFields.contains($0.key) }; try apply(own, to: &x.text)
    var m = try textModel(own); m.replace(0..<0, with: "Ag", style: 0); m.autoSize = 1; var all = own; if let t = v["textTracking"] { all["textTracking"] = t }
    return StyleDraft(kind: .text, look: x, words: m, values: all, extra: v.filter { ["textUserLayoutVersion", "textExplicitLayoutVersion", "textBidiVersion"].contains($0.key) }, bench: nil) }
  private func drafted(_ k: StyleKind, _ d: Data) throws -> StyleDraft {
    if k == .grid { return StyleDraft(kind: k, look: blank(k, d), values: [k.field: d], bench: nil) }
    var made = 0, x: SharedStyle?; let s = try step { s in made = try record(style: k, "", "", [k.field: d], s) }; x = style(at: made); let gone = revert(s)
    guard let x else { throw Refusal(message: "The style couldn't be made") }; return StyleDraft(kind: k, look: x, values: [k.field: d], bench: Bench(gone, made)) }
  private func blank(_ k: StyleKind, _ d: Data) -> SharedStyle {
    var x = SharedStyle(node: -1, id: 0, kind: k, name: "", note: "", key: nil, version: "", order: ""); x.grids = worth((try? items("LayoutGrid", d).map { guide(try plainMessage("LayoutGrid", $0)) }) ?? [], [:]); return x }
  /// The draft after one change to it. The design stays as it is.
  public func draft(_ d: StyleDraft, _ c: StyleChange) throws -> StyleDraft {
    var out = d
    switch c {
    case .name(let t): out.name = t; return out
    case .note(let t): out.note = t; return out
    case .grid(let c): var l = try items("LayoutGrid", d.values["layoutGrids"]); try turn(&l, c); let e = encoded(list: l); out.values["layoutGrids"] = e; out.look = blank(.grid, e); return out
    case .text(let t):
      guard var m = d.words else { return d }; try restyle(&m, nil, t); if let f = m.missingFonts.first { throw Refusal(message: "\(f) isn't on this Mac") }
      for (k, v) in m.layer where Self.textFields.contains(k) || k == "textTracking" { out.values[k] = v }
      let new = try drafted(text: out.values, out.values); out.words = new.words; out.look = new.look; return out
    case .like(let n, let slot): let new = try draft(slot, from: n); out.values = new.values; out.words = new.words; out.look = new.look; return out
    case .paint, .effect:
      guard let b = d.bench else { return d }; let there = revert(b.gone); defer { b.gone = revert(there) }; let k = d.kind.field
      let s = try step { s in note(b.node, s); try patch(b.node, [k: d.values[k]]); let n = try layer(b.node)
        if case .paint(let p) = c { try edit(n, .paint(.fills, p)) } else if case .effect(let e) = c { try edit(n, .effect(e)) } }
      defer { _ = revert(s) }; out.values[k] = try own(b.node)[k] ?? Data([0]); if let x = style(at: b.node) { out.look = x }; return out }
  }
  /// Puts the style in the design, at the end of those of its kind, and gives it to these layers.
  public func newStyle(_ d: StyleDraft, for l: [Node] = [], _ slot: StyleSlot? = nil) throws -> (Step, SharedStyle) {
    let name = d.name.trimmingCharacters(in: .whitespacesAndNewlines); guard !name.isEmpty else { throw Refusal(message: "A style needs a name") }; var made = 0
    let s = try step { s in
      let v: [String: Data?] = d.kind == .text ? try sample(d.values.filter { $0.key != "textTracking" }, d.values.merging(d.extra) { a, _ in a }) : d.values.mapValues { .some($0) }
      made = try record(style: d.kind, name, d.note.trimmingCharacters(in: .whitespacesAndNewlines), v, s); guard let st = style(at: made) else { throw Refusal(message: "The style couldn't be made") }
      // A layer that looks like this already only gets the link.
      guard let slot else { return }; for n in l { if slot != .text, slot != .grid, try merged(n)[slot.values] == d.values[d.kind.field] { try place(n, [slot.link: link(st)], s) } else { try wear(n, slot, st, s) } } }
    return (s, style(at: made)!) }
}
