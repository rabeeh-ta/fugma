import AppKit
import FigCodec

/// Telling developers what is ready.
extension Editor {
  func handoffRow(_ n: Node) {
    guard let g = engine, n.p.type == "SECTION" || ["CANVAS", "SECTION"].contains(n.parent?.p.type ?? ""), g.scene.canMark(n) else { return }
    let d = Dropdown(help: "Tell developers whether this is ready"); d.icon = "hammer"; d.items = ["Not marked", "Ready to build", "Built"]; d.index = g.sync { g.scene.handoff(n) }.rawValue; d.pick = { [weak self] in self?.mark([n], .init(rawValue: $0) ?? .none) }
    let q = Group("Development", [d]); extra.addArrangedSubview(q); q.widthAnchor.constraint(equalTo: extra.widthAnchor).isActive = true }
  func mark(_ l: [Node], _ h: Scene.Handoff) { act { g in (try g.scene.mark(l, h), nil) } }
  @objc func markReady() { guard let g = engine, !picked.isEmpty else { say(Refusal("Select a frame or section first")); return }; let all = g.sync { picked.allSatisfy { g.scene.handoff($0) == .ready } }; mark(picked, all ? .none : .ready)
    if let r = root { Toast.show(all ? "No longer marked as ready" : "Marked as ready to build", .done, in: r) } }
}
