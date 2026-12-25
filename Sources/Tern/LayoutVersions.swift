import AppKit
import FigCodec

/// The layout version of a frame, in the auto layout settings, and the two commands that update many frames.
extension FlowPanel {
  func versions() -> [MenuEntry] {
    let l = nodes, new = l.allSatisfy(\.newLayout), old = l.allSatisfy { !$0.newLayout }, can = editor.engine.map { g in l.allSatisfy(g.scene.canSwitchLayout) } == true
    return [.header("Layout version"), MenuEntry("New", checked: new, enabled: can) { [weak self] in if !new { self?.set(.newer(true)) } }, MenuEntry("Legacy", checked: old, enabled: can) { [weak self] in if !old { self?.set(.newer(false)) } }] }
}
extension Editor {
  /// Updates every frame with the old layout version among these layers and in them. Where something would look different, it asks first and names it.
  func updateLayout(_ l: [Node]) {
    guard engine != nil else { return }; var told: (Int, [String]) = (0, [])
    // Worked out once. When nothing looks different it stays, or a large page would have to wait for it twice.
    act { g in let (s, u) = try g.scene.updateLayout(l)
      told = (u.frames, u.changed.map { n, was in let z = n.p.size ?? .zero, name = n.p.name ?? "Frame", same = abs(z.width - was.width) < 0.01 && abs(z.height - was.height) < 0.01
        return same ? name : "\(name): \(Field.text(Double(was.width))) × \(Field.text(Double(was.height))) → \(Field.text(Double(z.width))) × \(Field.text(Double(z.height)))" })
      if told.1.isEmpty { return (s, nil) }; _ = g.scene.revert(s, g.archive); return (Step(), nil) }
    guard told.0 > 0 else { return }
    let (count, changed) = told, frames = count == 1 ? "1 frame" : "\(count) frames"
    if !changed.isEmpty { let a = NSAlert(), some = changed.prefix(8)
      a.messageText = "Update layout version of \(frames)?"; a.informativeText = (changed.count == 1 ? "1 of them will look different:" : "\(changed.count) of them will look different:") + "\n\n" + some.joined(separator: "\n") + (changed.count > some.count ? "\nand \(changed.count - some.count) more" : "")
      if count == 1 { a.informativeText = "It will look different:\n\n" + changed[0] }
      a.addButton(withTitle: "Update"); a.addButton(withTitle: "Cancel"); guard a.ask() == .alertFirstButtonReturn else { return } }
    if !changed.isEmpty { act { g in (try g.scene.updateLayout(l).0, nil) } }; if let r = root { Toast.show("Layout version updated for \(frames)", .done, in: r) } }
}
