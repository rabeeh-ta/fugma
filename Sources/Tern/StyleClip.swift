import AppKit
import FigCodec

/// Copied styles, while they are what was copied last. The clipboard only carries a ticket.
final class StyleClip {
  static let kind = NSPasteboard.PasteboardType("local.tern.styles"); private static var current: StyleClip?, queue = DispatchQueue(label: "styles copied")
  let ticket = UUID().uuidString, styles: CopiedStyles
  static var ready: StyleClip? { current.flatMap { Share.board.string(forType: kind) == $0.ticket ? $0 : nil } }
  init(_ s: CopiedStyles) { styles = s }
  static func put(_ s: CopiedStyles, _ g: Engine) { let c = StyleClip(s), b = Share.board; b.clearContents(); b.setString(c.ticket, forType: kind); current = c; queue.async { g.sync { try? s.pack(g.archive) } } }     // now, as the file may be closed by the time it is pasted
  static func settle() { queue.sync {} }
}

extension Editor {
  func copy(styles c: StyleChoice) -> Bool {
    guard let g = engine else { return false }
    do { StyleClip.put(try g.sync { try g.scene.copied(styles: c.picks, c.kind) }, g); return true } catch let r as Refusal { say(r) } catch { NSSound.beep() }; return false }
  /// Puts copied styles at the end of the file's list, whatever is selected. False when it is not about styles.
  func pasteStyles() -> Bool {
    guard let c = StyleClip.ready?.styles else { return false }; guard let g = engine, let d = StyleDesk.of(self) else { return true }; if !c.isFrom(g.scene) { StyleClip.settle() }
    var new: [SharedStyle] = [], lost = 0; styled { g in let r = try g.scene.paste(styles: c, g.archive); new = r.new; lost = r.lost; return (r.step, nil) }; guard let l = new.last else { return true }
    let k = c.kind, folders = new.flatMap { s in s.folders.indices.map { Array(s.folders.prefix($0 + 1)) } }; d.shut[k]?.subtract(folders); d.chosen = StyleChoice(kind: k, picks: new.map { .style($0.id) }, last: .style(l.id)); pagePanel?.show()
    if let (v, r) = pagePanel?.place(l.id) { v.scrollToVisible(r.insetBy(dx: 0, dy: -8)) }
    let what = new.count == 1 ? "Style pasted" : "\(new.count) styles pasted"
    if let root, lost > 0 { Toast.show("\(what). This file doesn't have the variables \(new.count == 1 ? "it follows, so it keeps its values" : "they follow, so they keep their values").", .info, in: root) }
    else if let root, !picked.isEmpty { Toast.show(what, .done, in: root) }     // the list is out of sight
    return true }
}

/// ⌘C, ⌘X and ⌘V while the list has the keyboard.
extension StyleBoard: NSMenuItemValidation {
  @objc func copy(_ x: Any?) { if let c = choice { _ = editor?.copy(styles: c) } }
  /// To take them to another file. Layers here keep their look, and undo brings the styles back.
  @objc func cut(_ x: Any?) {
    guard let c = choice, let e = editor, e.copy(styles: c) else { return }; var n = 0
    e.styled { g in let r = try g.scene.delete(styles: c.picks, c.kind); n = r.1; return (r.0, nil) }; guard n > 0 else { return }; desk.chosen = nil
    if let r = e.root { Toast.show(n == 1 ? "Style cut. Paste it in another file." : "\(n) styles cut. Paste them in another file.", .done, in: r) } }
  @objc func paste(_ x: Any?) { editor?.paste(x) }
  func validateMenuItem(_ i: NSMenuItem) -> Bool { i.action == #selector(paste(_:)) ? editor?.canPaste == true : choice != nil }
}
