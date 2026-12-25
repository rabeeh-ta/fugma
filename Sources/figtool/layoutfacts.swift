import Foundation
import FigCodec

/// figtool file layoutfacts : how a design program itself writes grids, wrapping downwards, and sizes of layers inside instances. Only values are told, no names.
func layoutFacts(_ s: Scene) {
  let grid: Set<String> = ["type", "stackMode", "stackPrimarySizing", "stackCounterSizing", "gridRows", "gridColumns", "gridRowsSizing", "gridColumnsSizing", "gridRowGap", "gridColumnGap", "gridAutoTracks", "gridReflowEnabled", "stackSpacing", "stackLayoutVersion", "bordersTakeSpace"]
  let cell: Set<String> = ["type", "gridRowAnchor", "gridColumnAnchor", "gridRowSpan", "gridColumnSpan", "gridChildVerticalAlign", "gridChildHorizontalAlign", "stackChildPrimaryGrow", "stackChildAlignSelf", "stackPositioning", "visible"]
  func say(_ d: [String: Any]) -> String { d.keys.sorted().map { k in "\(k)=\("\(d[k]!)".prefix(260))" }.joined(separator: " ") }
  var shown = 0, wraps: [String: Int] = [:], over: [String: Int] = [:]
  for i in 0..<s.total() where !s.isGone(i) {
    guard let d = try? s.fields(i, grid.union(["stackWrap", "stackCounterSpacing", "stackCounterAlignContent", "stackPrimaryAlignItems", "symbolData"])) else { continue }
    if d["stackWrap"] != nil { wraps["\(d["stackMode"] ?? "-") \(d["stackWrap"]!) \(d["stackPrimarySizing"] ?? "-")/\(d["stackCounterSizing"] ?? "-") gap \(d["stackCounterSpacing"] == nil ? "no" : "yes") content \(d["stackCounterAlignContent"] ?? "-") main \(d["stackPrimaryAlignItems"] ?? "-")", default: 0] += 1 }
    if d["gridReflowEnabled"] != nil || d["gridAutoTracks"] != nil || d["stackMode"] as? String == "GRID", shown < 12 { shown += 1
      print("grid #\(i)", say(d.filter { grid.contains($0.key) })); if let n = try? s.layer(i) { for k in n.children.prefix(14) { if let c = try? s.fields(k.index, cell) { print("   in it", say(c), k.p.size.map { "\($0.width)x\($0.height)" } ?? "") } } } }
    if let l = (d["symbolData"] as? [String: Any])?["symbolOverrides"] as? [Any] { for case let o as [String: Any] in l { let deep = ((o["guidPath"] as? [String: Any])?["guids"] as? [Any])?.count ?? 0, keys = ["stackPrimarySizing", "stackCounterSizing", "stackChildPrimaryGrow", "stackChildAlignSelf", "size"].filter { o[$0] != nil }
      if keys.count > (o["size"] == nil ? 0 : 1) { over["path of \(deep): " + keys.map { $0 == "size" ? $0 : "\($0)=\(o[$0]!)" }.joined(separator: " "), default: 0] += 1 } } } }
  for (k, v) in wraps.sorted(by: { $0.value > $1.value }) { print("wrap", v, k) }
  for (k, v) in over.sorted(by: { $0.value > $1.value }).prefix(40) { print("inside", v, k) } }
