import AppKit
import FigCodec

/// Interactions that were copied, as long as the pasteboard holds nothing newer.
final class LinkClip {
  static let kind = NSPasteboard.PasteboardType("local.tern.links"); private static var current: LinkClip?
  let ticket = UUID().uuidString, links: CopiedLinks
  static var ready: LinkClip? { current.flatMap { Share.board.string(forType: kind) == $0.ticket ? $0 : nil } }
  init(_ l: CopiedLinks) { links = l }
  static func put(_ l: CopiedLinks) { let c = LinkClip(l), b = Share.board; b.clearContents(); b.setString(c.ticket, forType: kind); current = c }
}

/// https://help.figma.com/hc/en-us/articles/360040315773
extension LinkMode {
  // MARK: Copy, cut and paste
  /// The keys mean connections while some are chosen. False when they mean layers.
  func copyChosen() -> Bool {
    guard on, !picks.isEmpty, let g = editor.engine else { return false }; let l = picks.compactMap { p in p.node.map { LinkSeat($0, p.id) } }
    do { LinkClip.put(try g.sync { try g.scene.copied(l) }) } catch let r as Refusal { editor.say(r) } catch { NSSound.beep() }; return true }
  func cutChosen() -> Bool { guard copyChosen() else { return false }; _ = removeChosen(); return true }
  /// Copied connections go on the selected layers. False when something else was copied.
  func pasteLinks() -> Bool {
    guard let c = LinkClip.ready?.links else { return false }; let l = editor.picked; guard !l.isEmpty else { editor.say(Refusal("Select a layer to paste the \(c.count == 1 ? "interaction" : "interactions") on")); return true }
    change(on: l, new: true, open: false) { try $0.paste(c, on: l) }; return true }

  // MARK: Matching interactions
  /// Looks for others that match what is chosen, beside the window. Its button comes once there are some.
  func seekAlike() {
    let l = picks; guard on, !l.isEmpty, l.count <= 50, let g = editor.engine else { alike = nil; return }; if let a = alike, a.of == l, a.stamp == editor.revision { return }
    let seats = l.compactMap { p in p.node.map { LinkSeat($0, p.id) } }, stamp = editor.revision; alike = nil; Self.turn += 1; let t = Self.turn
    Self.seeker.asyncAfter(deadline: .now() + 0.1) { [weak self] in guard Self.turn == t else { return }
      let found = g.shared { pause in seats.flatMap { x in g.scene.matchingLinks(x) { _ = pause() } } }
      DispatchQueue.main.async { guard let self, Self.turn == t, self.editor.engine === g, self.picks == l else { return }
        var out: [LinkPick] = []; for s in found { guard let id = s.id else { continue }; let p = LinkPick(node: s.node, id: id); if !l.contains(p), !out.contains(p) { out.append(p) } }
        self.alike = (l, stamp, out); if !out.isEmpty, SideWindow.current?.aside.key == Self.windowKey { self.editor.settle() } } } }
  private static var turn = 0
  private static let seeker = DispatchQueue(label: "fugma.links", qos: .utility)
  /// The button in the window. nil while nothing matches.
  func matchButton() -> NSView? {
    guard let a = alike, a.of == picks, !a.others.isEmpty else { return nil }
    return Button("Select matching interactions", .secondary, help: "\(a.others.count) more in other frames") { [weak self] in guard let self, let a = alike, a.of == picks else { return }; choose(picks + a.others) } }
}
