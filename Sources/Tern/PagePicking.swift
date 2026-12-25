import AppKit
import FigCodec

/// Several pages at once: ⌘ and a click adds one or takes it away, ⇧ and a click takes all between. They are moved, renamed and deleted together.
extension PageList {
  /// True when the press was about choosing.
  func choose(_ p: Int, _ keys: NSEvent.ModifierFlags) -> Bool {
    guard !keys.isDisjoint(with: [.command, .shift]), items.indices.contains(p) else { return false }
    // The open page is part of it from the start, as it is the one that is lit.
    if chosen.isEmpty { pivot = nil }; var l = chosen.isEmpty ? [index] : chosen
    if keys.contains(.shift) { let a = listed.firstIndex(of: pivot ?? index) ?? 0, b = listed.firstIndex(of: p) ?? 0; l = Set(listed[min(a, b)...max(a, b)]) }
    else { if l.contains(p) { l.remove(p) } else { l.insert(p) }; pivot = p }
    choosing(); chosen = l == [index] ? [] : l; if chosen.isEmpty { pivot = nil }; return true }
  /// Pages stay behind when these go. A divider alone isn't a page.
  var canRemoveChosen: Bool { items.indices.contains { !chosen.contains($0) && !Self.isDivider(items[$0]) } }
  func groupMenu() -> [MenuEntry]? {
    guard !chosen.isEmpty else { return nil }; let l = chosen.sorted(), s = l.count == 1 ? "page" : "pages", named = l.contains { !Self.isDivider(items[$0]) }
    return [MenuEntry("Rename \(s)", shortcut: "⌘R", enabled: named) { [weak self] in self?.renameAll(l) }, MenuEntry("Delete \(s)", enabled: canRemoveChosen) { [weak self] in self?.removeAll(l) }] }
}
extension Editor {
  /// `gap` counts the pages in front of the place where they go.
  func movePages(_ l: [Int], _ gap: Int) {
    let r = l.compactMap(record), at = (0..<gap).filter { !l.contains($0) }.count; guard r.count == l.count else { return }
    if turn("Move pages", { try $0.scene.movePages(r, to: at) }) { pages.chosen = Set(at..<(at + l.count)) } }
  func renamePages(_ l: [Int]) {
    let s = l.filter { pages.items.indices.contains($0) && !PageList.isDivider(pages.items[$0]) }.compactMap { i in record(i).map { (page: $0, name: pages.items[i]) } }; guard ready, !s.isEmpty else { NSSound.beep(); return }
    Popup.current?.close(); endTrial(); helpers.show(RenamePanel(self, [], pages: s)) }
  func removePages(_ l: [Int]) {
    guard pages.canRemoveChosen else { say(Refusal("A file needs at least one page")); return }; let r = l.compactMap(record); guard r.count == l.count, !r.isEmpty, turn(l.count == 1 ? "Delete page" : "Delete pages", { try $0.scene.deletePages(r) }), let root else { return }; let at = revision
    Toast.show(l.count == 1 ? "Deleted a page" : "Deleted \(l.count) pages", .done, in: root, action: ("Undo", { [weak self] in if let self, self.revision == at { self.undoEdit() } })) }
}
