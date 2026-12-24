import AppKit
import FigCodec

/// Telling developers what is ready.
extension Editor {
  func handoffRow(_ n: Node) {
    guard let g = engine, n.p.type == "SECTION" || ["CANVAS", "SECTION"].contains(n.parent?.p.type ?? ""), g.scene.canMark(n) else { return }
    let now = g.sync { g.scene.handoff(n) }, words = ["No status", "Ready for dev", "Completed"]; weak var b: Button?
    let v = Button("", icon: "chevron.left.forwardslash.chevron.right", .ghost, help: now == .none ? "Mark as ready for dev" : words[now.rawValue]) { [weak self] in guard let b else { return }
      MenuList.show(words.enumerated().map { i, t in MenuEntry(t, checked: i == now.rawValue) { self?.mark([n], .init(rawValue: i) ?? .none) } }, from: b.bounds, in: b) }
    b = v; v.chosen = now != .none; v.identifier = .init("status"); inspector.addAct(v) }
  func mark(_ l: [Node], _ h: Scene.Handoff) { act { g in (try g.scene.mark(l, h), nil) } }
  @objc func markReady() { guard let g = engine, !picked.isEmpty else { say(Refusal("Select a frame or section first")); return }; let all = g.sync { picked.allSatisfy { g.scene.handoff($0) == .ready } }; mark(picked, all ? .none : .ready)
    if let r = root { Toast.show(all ? "No longer marked as ready for dev" : "Marked as ready for dev", .done, in: r) } }
}
