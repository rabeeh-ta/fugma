import AppKit
import FigCodec

/// What a link puts back when it is used. Without that, states of components and scroll positions stay as they were left, and matching layers share them.
/// https://help.figma.com/hc/en-us/articles/14397859494295
extension LinkMode {
  /// Only what matters where the link leads is offered. `put` changes the action in every chosen link.
  func resets(_ all: [Link.Action], _ g: Engine, _ put: @escaping (@escaping (inout Link.Action) -> Void) -> Void) -> [NSView] {
    let goes: Bool; switch all.first?.kind { case .go: goes = true; case .state: goes = false; default: return [] }; guard !all.contains(where: \.older) else { return goes ? [preserve(all, put)] : [] }
    let aims = Set(all.compactMap(\.target)), there = g.sync { aims.map { g.scene.resets($0, within: 0.008 / Double(aims.count)) } }
    // How large the frame around the prototype will be isn't known here, so any screen may turn out to scroll.
    func box(_ s: String, _ help: String, _ k: WritableKeyPath<Link.Action, Bool>) -> Toggle { let on = Set(all.map { $0[keyPath: k] }), t = Toggle(s, isOn: on.count == 1 ? on.first! : nil, help: help); t.changed = { v in put { $0[keyPath: k] = v } }; return t }
    var out: [NSView] = []
    if goes || there.contains(where: \.places) { out.append(box("Reset scroll position", "Reset to original scroll location", \.resetsPlaces)) }
    if there.contains(where: \.states) { out.append(box("Reset component state", "Reset to original component state, as set on the canvas", \.resetsStates)) }
    if there.contains(where: \.videos) { out.append(box("Reset video state", "Restart the video from the beginning, and reset to its original play state", \.resetsVideos)) }
    return out.isEmpty ? [] : [SideLine(), Setting.head("State management")] + out }
  /// What older links have in its place.
  private func preserve(_ all: [Link.Action], _ put: @escaping (@escaping (inout Link.Action) -> Void) -> Void) -> NSView {
    let on = Set(all.map(\.keepsPlace)), t = Toggle("Preserve scroll position", isOn: on.count == 1 ? on.first! : nil, help: "The next frame is scrolled as far as this one"); t.changed = { v in put { $0.keepsPlace = v } }; return t }

  /// Older links can be brought up to date, one by one or all of the file.
  func older(_ l: [Live], _ g: Engine) -> [NSView] {
    let old = l.filter(\.item.link.older); guard !old.isEmpty, old.contains(where: { $0.item.link.leads || !$0.item.link.actions.isEmpty }), g.sync({ g.scene.canUpdateLinks }) else { return [] }
    let b = Button("Update", .secondary, help: "Update to the new state management") { [weak self] in self?.update(old.count) }
    return [SideLine(), Setting.head("State management"), words(l.count == 1 ? "This interaction was made before prototypes kept component states and scroll positions by themselves." : "\(old.count == l.count ? "These interactions were" : old.count == 1 ? "One of them was" : "\(old.count) of them were") made before prototypes kept component states and scroll positions by themselves."), b] }
  private func update(_ n: Int) {
    let was = picks; change(picks) { _, i in i?.link.older == true ? [.update] : [] }; guard let g = editor.engine, let v = editor.root, !live(g).contains(where: \.item.link.older), was.count == picks.count else { return }
    Toast.show(n == 1 ? "Interaction updated" : "\(n) interactions updated", in: v, action: ("Update all", { [weak self, weak g] in guard let self, let g, editor.engine === g else { return }; updateAll() })) }
  func updateAll() {
    guard editor.browser.player == nil else { return }; var n = 0
    editor.act(sizes: false, filling: false) { [weak self] g in let r = try g.scene.updateLinks(); n = r.count; self?.swept.append(Sweep(engine: g, layer: r.sample, seen: g.scene.doc.edits[r.sample])); return (r.step, nil) }
    guard n > 0 else { return }; reread(); editor.fill(editor.canvas.selected); refill(); if let v = editor.root { Toast.show(n == 1 ? "1 interaction updated" : "\(n) interactions updated", in: v) } }
}
