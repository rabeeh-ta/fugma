import AppKit
import FigCodec

/// Which sides of a box have a stroke: "All, Top, Bottom, Left, Right, Custom. When you select Custom, you'll see four individual fields", https://help.figma.com/hc/en-us/articles/360049283914
enum StrokeSide: Int, CaseIterable {
  case all, top, bottom, left, right, custom
  var title: String { ["All", "Top", "Bottom", "Left", "Right", "Custom"][rawValue] }
  var icon: String { ["square", "arrow.up.to.line", "arrow.down.to.line", "arrow.left.to.line", "arrow.right.to.line", "tern.sides"][rawValue] }
  /// Its place among the four weights, which go round from the top. nil for all of them and for Custom.
  var place: Int? { [nil, 0, 2, 3, 1, nil][rawValue] }
  /// Custom was chosen, so the four numbers show although only one side has a stroke.
  static var opened = false
  init(_ n: Node) { let w = n.strokeSides, on = w.indices.filter { w[$0] > 0 }; self = n.p.sided != true ? .all : Self.opened || on.count != 1 ? .custom : Self.allCases.first { $0.place == on[0] } ?? .custom }
  /// nil when they differ.
  static func of(_ l: [Node]) -> StrokeSide? { let v = Set(l.map(StrokeSide.init)); return v.count == 1 ? v.first : nil }
  /// One side gets the largest weight there is, and the others none.
  func edit(_ n: Node) -> Edit { let w = max(n.strokeSides.max() ?? 1, 0), v = w > 0 ? w : 1; if let place { return .look(.sides((0..<4).map { $0 == place ? v : 0 })) }; return self == .all ? .strokeWeight(v) : .look(.sides([nil, nil, nil, nil])) }
}
extension Editor {
  func sideButton(_ l: [Node]) -> Button {
    let now = StrokeSide.of(l); var b: Button!
    b = Button("", icon: now.flatMap { $0 == .all || $0 == .custom ? nil : $0.icon } ?? "tern.sides", .ghost, help: "Individual strokes") { [weak self] in guard let self else { return }
      let entries = StrokeSide.allCases.map { s in var m = MenuEntry(s.title, icon: s.icon, checked: s == now) { [weak self] in StrokeSide.opened = s == .custom; self?.change { n in [s.edit(n)] }; self?.fill(self?.canvas.selected) }; m.tries = { [weak self] in self?.hands.attempt(l) { g in try g.scene.change(l.map { ($0, [s.edit($0)]) }) } }; return m }
      let m = MenuList.show(entries, from: b.bounds, in: b) { [weak self] in self?.hands.stop() }; m?.rows.untry = { [weak self] in self?.hands.stop() } }
    b.chosen = now != .all; b.setAccessibilityValue(now?.title ?? "Mixed"); return b }
}

/// How gently corners go over into the sides, as a bar with a mark where iOS has it: "Use the slider to adjust corner smoothing or click iOS to set corner smoothing to 60%", https://help.figma.com/hc/en-us/articles/360050986854
final class SmoothBar: NSView {
  let bar = AxisBar.Track("Corner smoothing"); private var mark: Button!; static let ios: CGFloat = 0.6
  init(_ v: CGFloat?, _ tried: @escaping (CGFloat) -> Void, _ done: @escaping (CGFloat) -> Void) {
    super.init(frame: .zero); bar.at = v ?? 0; bar.alphaValue = v == nil ? 0.5 : 1; bar.moved = tried; bar.done = done; addSubview(bar)
    mark = Button("iOS", .ghost, size: .compact, help: "Corner smoothing of iOS, 60%") { done(Self.ios) }; mark.chosen = v.map { abs($0 - Self.ios) < 0.005 } ?? false; addSubview(mark); heightAnchor.constraint(equalToConstant: 44).isActive = true }
  required init?(coder: NSCoder) { nil }
  override var isFlipped: Bool { true }
  private var spot: CGFloat { 7 + (bounds.width - 14) * Self.ios }
  override func layout() { super.layout(); bar.frame = NSRect(x: 0, y: 0, width: bounds.width, height: 20); let w = mark.fittingSize.width; mark.frame = NSRect(x: (spot - w / 2).rounded(), y: 23, width: w, height: 20) }
  override func draw(_ r: NSRect) { UI.dim.setFill(); NSRect(x: spot.rounded(), y: 18, width: 1, height: 4).fill() }
}
