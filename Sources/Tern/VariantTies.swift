import AppKit
import FigCodec

/// The variable behind a variant property in the panel: its name when there is one, how to choose another, and how to let go.
struct VariantTie { var name: String?, choose: (NSView) -> Void, drop: () -> Void
  /// Before the values in the list of the property.
  func entries(_ from: @escaping () -> NSView?) -> [MenuEntry] {
    [MenuEntry(name == nil ? "Apply variable…" : "Change variable…", icon: "hexagon") { if let v = from() { DispatchQueue.main.async { choose(v) } } }] + (name == nil ? [] : [.detach(drop)]) + [.separator] }
  /// What stands at the end of the row while the pointer is over it.
  func button(_ axis: String) -> Button {
    weak var place: Button?; let b = Button("", icon: name == nil ? "hexagon" : "xmark", .ghost, help: name == nil ? "Apply variable" : "Detach variable") { if name != nil { drop() } else if let place { choose(place) } }
    place = b; b.shy = true; b.setAccessibilityLabel((name == nil ? "Apply variable to " : "Detach variable from ") + axis); return b } }

/// A row with a button at its end that shows while the pointer is over the row.
final class HoverRow: NSStackView {
  private let end: Button
  init(_ main: NSView, _ end: Button) {
    self.end = end; super.init(frame: .zero); distribution = .fill; spacing = 8; main.setContentHuggingPriority(.init(1), for: .horizontal); end.setContentHuggingPriority(.required, for: .horizontal)
    addArrangedSubview(main); addArrangedSubview(end); end.widthAnchor.constraint(equalToConstant: 24).isActive = true }
  required init?(coder: NSCoder) { nil }
  override func updateTrackingAreas() { super.updateTrackingAreas(); trackingAreas.filter { $0.owner === self }.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self)) }
  override func mouseEntered(with e: NSEvent) { end.near = true }
  override func mouseExited(with e: NSEvent) { end.near = false }
  override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window == nil { end.near = false } }
}

extension Editor {
  /// What each variant property of an instance follows. Nothing is offered where the file has no variables that could decide one.
  func variantTies(_ n: Node, _ axes: [VariantAxis], _ g: Engine) -> (String) -> VariantTie? {
    guard !axes.isEmpty, g.sync({ g.scene.modes.any }) else { return { _ in nil } }
    var l: [String: (id: GUID?, name: String)] = [:]
    g.sync { for a in axes { guard let k = g.scene.variantLink(n, a.name) else { continue }; l[a.name] = (id: k.to, name: k.to.flatMap { g.scene.modes.about($0, at: n)?.name } ?? "Missing variable") } }
    let ties = l
    return { [weak self] axis in let now = ties[axis]
      return VariantTie(name: now?.name, choose: { [weak self] v in guard let self else { return }
        VariablePicker.show(self, colors: false, kinds: [.text, .number, .bool], at: n, now: now?.id, from: v) { [weak self] id in self?.tie(n, axis, id) } }, drop: { [weak self] in self?.tie(n, axis, nil) }) } }
  private func tie(_ n: Node, _ axis: String, _ id: GUID?) { let l = multi.mates(n); act { g in (try g.scene.bindVariant(l, axis, to: id), nil) } }
}
