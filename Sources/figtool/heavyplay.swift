import CoreGraphics
import Foundation
import FigCodec

/// figtool folder heavyplay heavy.fig : writes a design with two screens of some thousand layers, in auto layout, with a color and a width that follow variables and copies that have two states. For measuring what a press in a prototype costs, see `playthree`.
func heavyPlay(_ dir: URL, _ out: URL, rows: Int = 40, cells: Int = 24) throws {
  let k = try PartsKit("heavyplay", dir), s = k.s, m = s.modes
  func shell(_ n: String, _ r: (Int, Int, Int, Int), in q: Node? = nil, _ c: [CGFloat] = [1, 1, 1]) throws -> Node { let f = try k.make("FRAME", n, r, in: q); _ = try s.change([(f, [.fill(c)])]); return f }
  func flow(_ n: Node, _ way: Int, _ gap: CGFloat) throws { _ = try s.change([(n, [.flow(.direction(way)), .flow(.gap(gap)), .flow(.size(0, .hug)), .flow(.size(1, .hug))])]) }
  let set = try m.addSet("Look").1, v = try m.add([.init("tint", .color, [.color([0.3, 0.5, 0.9, 1])]), .init("wide", .number, [.number(12)])], to: set).1
  func face(_ n: String, _ y: Int, _ w: Int) throws -> Node { let f = try shell(n, (3000, y, w, 16)), a = try k.make("ROUNDED_RECTANGLE", "Dot", (2, 2, 12, 12), in: f), _ = try k.words("7", "Word", in: f, at: CGPoint(x: 16, y: 2), size: 9); _ = try s.change([(a, [.paint(.fills, .follow(0, v[0]))])]); return try s.makeComponent([f]).1 }
  let faces = try s.makeSet([face("Off", 0, 26), face("On", 40, 34)]).1
  for (n, x) in [("Heavy 1", 0), ("Heavy 2", 1200)] {
    let f = try shell(n, (x, 0, 1100, 900)); try flow(f, 2, 2)
    for r in 0..<rows { let row = try shell("Row \(r)", (0, 0, 900, 16), in: f, [0.96, 0.97, 1]); try flow(row, 1, 2); for _ in 0..<cells { _ = try s.placeCopy(of: faces.children[0].index, in: row, at: CGPoint(x: 4000, y: 8)) } } }
  try? FileManager.default.removeItem(at: out); try s.export(from: k.g.archive, to: out, changes: s.doc.changes); print("heavyplay: \(rows * cells * 3 + rows) layers on each screen"); k.g.stop() }
