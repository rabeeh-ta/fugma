import AppKit
import FigCodec

/// The list that opens at the caret while a name like `:heart` is typed. The text keeps the keyboard: arrows, Return, Tab and Esc come from there.
final class EmojiCard: NSView {
  private unowned let host: TextEditing; private var list: MenuList?; private(set) var range: Range<Int>?
  init(_ t: TextEditing) {
    host = t; super.init(frame: .zero); wantsLayer = true; layer?.cornerRadius = 13; layer?.cornerCurve = .continuous; appearance = NSAppearance(named: .darkAqua); isHidden = true
    let s = NSShadow(); s.shadowColor = .black.withAlphaComponent(0.25); s.shadowBlurRadius = 12; s.shadowOffset = NSSize(width: 0, height: -4); shadow = s; setAccessibilityElement(true); setAccessibilityRole(.list); setAccessibilityLabel("Emoji") }
  required init?(coder: NSCoder) { nil }
  override var isFlipped: Bool { true }
  override var wantsUpdateLayer: Bool { true }
  override func updateLayer() { layer?.backgroundColor = UI.menu.cgColor; layer?.borderColor = UI.menuEdge.cgColor; layer?.borderWidth = 1 }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
  override func mouseDown(with e: NSEvent) {}
  var isOpen: Bool { !isHidden }
  var entries: [MenuEntry] { list?.rows.entries ?? [] }

  /// Letters were typed or taken away.
  func look() {
    guard host.selection.isEmpty, let c = host.model.emojiCode(before: host.selection.lowerBound) else { return close() }
    if c.closed { close(); if let e = Emoji.named(c.word) { host.correct(c.range, e.sign) }; return }
    let found = Emoji.search(c.word); guard !found.isEmpty else { return close() }; range = c.range
    let l = found.map { e in MenuEntry(e.sign + "  " + e.code) { [weak self] in self?.put(e) } }
    list?.removeFromSuperview(); let m = MenuList(l, minWidth: 208, maxHeight: 212); m.rows.grabs = false; m.rows.hot = 0; list = m; addSubview(m)
    let z = m.frame.size, at = host.chosenBox, room = host.bounds, low = at.maxY + 6 + z.height < room.maxY - 72     // the toolbar is down there
    frame = NSRect(x: min(max(at.minX - 16, 8), max(room.width - z.width - 8, 8)).rounded(), y: (low ? at.maxY + 6 : max(at.minY - z.height - 6, 8)).rounded(), width: z.width, height: z.height); isHidden = false; needsDisplay = true; window?.invalidateCursorRects(for: self) }
  func close() { guard !isHidden || range != nil else { return }; range = nil; isHidden = true; list?.removeFromSuperview(); list = nil }
  private func put(_ e: Emoji.Entry) { guard let r = range else { return }; close(); host.correct(r, e.sign) }
  /// Whether a key belongs to the list.
  func takes(_ command: String) -> Bool {
    guard isOpen, let r = list?.rows else { return false }
    switch command {
    case "moveUp:": r.step(-1)
    case "moveDown:": r.step(1)
    case "insertNewline:", "insertTab:": r.choose(r.hot)
    case "cancelOperation:": close()
    default: return false }
    return true }
}

extension Driver {
  /// emoji : what the list at the caret offers.
  func emojiLine(_ w: [String]) -> Bool {
    guard w[0] == "emoji" else { return false }; let c = editor.texting?.emoji; log += "   \(c?.isOpen == true ? "open" : "closed") \((c?.entries ?? []).prefix(4).map(\.title)), text \(editor.texting?.model.text ?? "none")\n"; return true }
}
