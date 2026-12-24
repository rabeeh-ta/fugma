import Foundation

/// The place the colour picker is open for, such as the second fill, told in a way that outlives its row in the panel. Every change of a paint makes the rows anew, so the picker looks for its place again each time.
public struct PickSeat: Equatable {
  public var role: String, list: PaintList?
  public init(role: String, list: PaintList? = nil) { self.role = role; self.list = list }
  public init(_ list: PaintList, _ i: Int) { self.init(role: "\(list.rawValue) \(i)", list: list) }

  /// How often it looks before it gives up. A place without a name can only be one that is there at once.
  public var patience: Int { role.isEmpty ? 1 : 40 }
  /// Which of the places in view is this one. Another layer may have fewer fills, then it is the one on top.
  public func find(_ l: [PickSeat]) -> Int? { if role.isEmpty { return nil }; if let i = l.firstIndex(where: { $0.role == role }) { return i }; return list.flatMap { k in l.firstIndex { $0.list == k } } }
  /// Nothing was found and it may look `left` times, this one included. `due`: the layer has a paint of this kind, so its row is only late.
  public static func waits(_ left: Int, due: Bool) -> Bool { left > 28 || left > 1 && due }
}

extension Paint {
  /// What the picker shows for it. `kept`: a paint that is only told about.
  public enum Part { case colour, gradient, picture, pattern, kept }
  public var part: Part { switch type { case 0: return .colour; case 1...4: return stops.count > 1 ? .gradient : .kept; case 5: return .picture; case 8: return .pattern; default: return .kept } }
}
