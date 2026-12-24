import Foundation
import CoreGraphics

/// What a layer says about arranging: how its contents are placed, and how it wants to be placed itself. Anything the file leaves out is nil.
/// Never changed once it is shared; `over` and `with` make copies.
public final class Flow {
  /// left, top, right, bottom
  public internal(set) var pads: [CGFloat?] = [nil, nil, nil, nil]
  public internal(set) var alignMain: Int?, alignCross: Int?, sizeMain: Int?, sizeCross: Int?, wrap: Bool?, crossGap: CGFloat?, spread: Int?, borders: Bool?, reversed: Bool?
  /// Newer frames share room and spread layers by slightly different rules. nil for the older ones.
  public internal(set) var version: Int?
  /// As something arranged by the frame around it.
  public internal(set) var grow: CGFloat?, alignSelf: Int?
  /// Zero means no limit.
  public internal(set) var least: CGSize?, most: CGSize?
  /// What happens when an ordinary frame around it changes size: 0 start, 1 centre, 2 end, 3 stretch, 4 scale.
  public internal(set) var across: Int?, down: Int?
  /// Text only. 0 fixed, 1 grows both ways, 2 grows down.
  public internal(set) var autoSize: Int?
  public internal(set) var ratio: CGSize?, locked: Bool?
  /// Rows and columns, and which of them a layer stands in. See `Lattice`.
  public internal(set) var grid: Lattice?
  public init() {}
  func copy() -> Flow {
    let f = Flow(); f.pads = pads; f.alignMain = alignMain; f.alignCross = alignCross; f.sizeMain = sizeMain; f.sizeCross = sizeCross; f.wrap = wrap; f.crossGap = crossGap; f.spread = spread; f.borders = borders; f.reversed = reversed
    f.grow = grow; f.alignSelf = alignSelf; f.least = least; f.most = most; f.across = across; f.down = down; f.autoSize = autoSize; f.ratio = ratio; f.locked = locked; f.version = version; f.grid = grid; return f }
  /// These values on top of `o`.
  func over(_ o: Flow) -> Flow {
    let f = Flow(); f.pads = zip(pads, o.pads).map { $0 ?? $1 }
    f.alignMain = alignMain ?? o.alignMain; f.alignCross = alignCross ?? o.alignCross; f.sizeMain = sizeMain ?? o.sizeMain; f.sizeCross = sizeCross ?? o.sizeCross; f.wrap = wrap ?? o.wrap; f.crossGap = crossGap ?? o.crossGap
    f.spread = spread ?? o.spread; f.borders = borders ?? o.borders; f.reversed = reversed ?? o.reversed; f.grow = grow ?? o.grow; f.alignSelf = alignSelf ?? o.alignSelf; f.least = least ?? o.least; f.most = most ?? o.most
    f.across = across ?? o.across; f.down = down ?? o.down; f.autoSize = autoSize ?? o.autoSize; f.ratio = ratio ?? o.ratio; f.locked = locked ?? o.locked; f.version = version ?? o.version; f.grid = grid.map { $0.over(o.grid) } ?? o.grid; return f }
  /// What a copy of a component takes over from it. How the component itself was placed is not part of that.
  func inherited() -> Flow { let f = copy(); f.grow = nil; f.alignSelf = nil; f.across = nil; f.down = nil; f.grid = grid?.tracks; return f }
  /// How a copy sits in the frame around it. That is its own, the rest of its record only repeats the component.
  func placed() -> Flow { let f = Flow(); f.grow = grow; f.alignSelf = alignSelf; f.across = across; f.down = down; f.least = least; f.most = most; f.ratio = ratio; f.locked = locked; f.grid = grid?.seat; return f }
  func enlarged(_ k: CGFloat) -> Flow {
    let f = copy(); f.pads = pads.map { $0.map { $0 * k } }; f.crossGap = crossGap.map { $0 * k }; f.grid = grid?.enlarged(k)
    f.least = least.map { CGSize(width: $0.width * k, height: $0.height * k) }; f.most = most.map { CGSize(width: $0.width * k, height: $0.height * k) }; return f }
}
extension Node {
  /// The space between lines of layers. Automatic is the same as between the layers.
  public var rowGap: CGFloat { guard let v = p.flow?.crossGap else { return 0 }; return v.isNaN ? p.gap ?? 0 : v }
}
extension Scene {
  /// Reads one field if it is about arranging. Called for every field that has no other meaning.
  @inline(__always) func flow(_ n: F, _ r: inout Reader, _ p: inout PropsData) throws {
    guard n.rawValue >= F.stackHorizontalPadding.rawValue, n.rawValue <= F.gridChildHorizontalAlign.rawValue else { return }
    let f = p.flow ?? Flow(); p.flow = f      // still ours alone while a record is being read
    func pair(_ r: inout Reader) throws -> CGSize { var z = CGSize.zero; try each(.OptionalVector, &r) { n, r in if n == .value { let v = try r.point(); z = CGSize(width: v.x, height: v.y) } }; return z }
    switch n {
    case .stackHorizontalPadding: f.pads[0] = try r.float()
    case .stackVerticalPadding: f.pads[1] = try r.float()
    case .stackPaddingRight: f.pads[2] = try r.float()
    case .stackPaddingBottom: f.pads[3] = try r.float()
    case .stackPrimaryAlignItems: f.alignMain = try r.varuint()
    case .stackCounterAlignItems: f.alignCross = try r.varuint()
    case .stackPrimarySizing: f.sizeMain = try r.varuint()
    case .stackCounterSizing: f.sizeCross = try r.varuint()
    case .stackChildPrimaryGrow: f.grow = try r.float()
    case .stackChildAlignSelf: f.alignSelf = try r.varuint()
    case .stackWrap: f.wrap = try r.varuint() == 1
    case .stackCounterSpacing: let s = r.pos, v = try r.float(); f.crossGap = v == 0 && r.pos - s > 1 ? .nan : v      // not a number: automatic
    case .stackCounterAlignContent: f.spread = try r.varuint()
    case .minSize: f.least = try pair(&r)
    case .maxSize: f.most = try pair(&r)
    case .bordersTakeSpace: f.borders = try r.bool()
    case .stackReverseZIndex: f.reversed = try r.bool()
    case .stackLayoutVersion: f.version = try r.varuint()
    case .horizontalConstraint: f.across = try r.varuint()
    case .verticalConstraint: f.down = try r.varuint()
    case .textAutoResize: f.autoSize = try r.varuint()
    case .targetAspectRatio: f.ratio = try pair(&r)
    case .proportionsConstrained: f.locked = try r.bool()
    default: try gridded(n, &r, f) }
  }
}
