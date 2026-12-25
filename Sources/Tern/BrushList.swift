import AppKit
import FigCodec

/// The list of brushes: a picture of a line made with each one, in the order stretched and repeated.
extension Editor {
  /// `at`: the brush in use, or nil when it isn't among them.
  func brushList(_ l: [BrushChoice], at: Int?, _ pick: @escaping (Int) -> Void) -> Dropdown {
    let b = Dropdown(help: "Brush"); b.items = l.map(\.name) + (at == nil ? ["Brush from another file"] : []); b.index = at ?? l.count; b.searchAbove = .max; b.pick = { if l.indices.contains($0) { pick($0) } }
    b.custom = { [weak self, weak b] in
      guard let b, let g = self?.engine else { return [] }; let z = MenuEntry.artSize, art = g.sync { l.map { g.scene.picture(of: $0, z) } }
      var out: [MenuEntry] = []; for (i, e) in b.entries.enumerated() { guard l.indices.contains(i) else { continue }; if i == 0 || l[i].scatters != l[i - 1].scatters { if i > 0 { out.append(.separator) }; out.append(.header(l[i].scatters ? "Scatter" : "Stretch")) }; var e = e; e.art = art[i]; out.append(e) }
      return out }
    return b }
}
