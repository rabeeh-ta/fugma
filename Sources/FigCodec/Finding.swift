import Foundation

// Which layers the filters of the search let through.
extension FileSearch {
  private static let shapes: Set = ["ROUNDED_RECTANGLE", "RECTANGLE", "ELLIPSE", "VECTOR", "LINE", "STAR", "REGULAR_POLYGON", "BOOLEAN_OPERATION"]
  /// What none of the other filters shows, such as a slice.
  static func isOther(_ type: String) -> Bool { !shapes.contains(type) && !["FRAME", "SECTION", "SYMBOL", "INSTANCE", "TEXT"].contains(type) }
  /// Reads the record only where the type leaves it open. Nothing is held: the message never changes, and edits are a copy.
  func fits(_ h: Hit, _ kinds: Set<LayerKind>) -> Bool {
    if h.kind == .text { return kinds.contains(.text) }
    let i = h.node, t = type(i)
    switch t {
    case "TEXT": return kinds.contains(.text)
    case "SECTION": return kinds.contains(.section)
    case "SYMBOL": return kinds.contains(.component)
    case "INSTANCE": return kinds.contains(.instance)
    case "FRAME":
      guard !kinds.isDisjoint(with: [.frame, .group, .component, .image]) else { return false }; let r = record(i)
      return kinds.contains(r.set ? .component : r.group ? .group : .frame) || r.picture && kinds.contains(.image)
    default:
      if Self.shapes.contains(t) { return kinds.contains(.shape) || kinds.contains(.image) && record(i).picture }
      return kinds.contains(.other) }
  }
  private func record(_ i: Int) -> (group: Bool, set: Bool, picture: Bool) {
    var out = (group: false, set: false, picture: false)
    func take(_ f: F, _ r: inout Reader) throws {
      switch f {
      case .resizeToFit: out.group = try r.bool()
      case .isStateGroup: out.set = try r.bool()
      case .fillPaints: out.picture = try r.list { try self.scene.paint(&$0) }.contains { $0.type == 5 && $0.visible }
      default: break } }
    if let d = edits[i] {
      d.withUnsafeBytes { raw in guard let b = raw.bindMemory(to: UInt8.self).baseAddress else { return }; var r = Reader(b, count: raw.count); try? scene.each(.NodeChange, &r) { f, r in try take(f, &r) } }
    } else { try? scene.node(i) { f, r in try take(f, &r) } }
    return out
  }
}
