import AppKit
import FigCodec

extension TextChange {
  /// An address as people type it. Nothing takes the link away.
  static func link(typed s: String) -> TextChange { let t = s.trimmingCharacters(in: .whitespacesAndNewlines); return .link(t.isEmpty ? nil : .web(t.contains(":") || t.hasPrefix("#") || t.hasPrefix("/") ? t : "https://" + t)) }
}

extension Editor {
  /// Text › Create link (⇧⌘U): a small field over the selected words, or over the text layer. Return keeps the address, an empty field removes the link, Escape leaves it.
  @objc func linkBox() {
    guard let g = engine, let panel = textPanel, texting != nil || panel.targets?.isEmpty == false else { NSSound.beep(); return }; texting?.pickLink()
    let view: NSView = texting ?? canvas, at: NSRect
    if let t = texting { at = t.chosenBox } else if let f = canvas.selectionFrame { at = canvas.screen(f) } else { return }
    let looks = (texting?.model ?? panel.model).looks(texting.flatMap { $0.selection.isEmpty ? nil : $0.selection }), all = Set(g.sync { looks.map { g.scene.goal(of: $0).map { g.scene.called($0) ?? "Missing layer" } ?? "" } })
    let f = Field("", icon: "link", numeric: false, help: "Web address"), box = NSView(frame: NSRect(x: 0, y: 0, width: 256, height: 40)); f.translatesAutoresizingMaskIntoConstraints = true; f.frame = NSRect(x: 8, y: 8, width: 240, height: UI.height); f.placeholder = "Paste or type a link"; f.value = all.count == 1 ? all.first! : ""; box.addSubview(f)
    let had = f.value; f.commit = { [weak self] s in Popup.current?.close(); if s != had, let c = self?.link(typed: s) { self?.textPanel?.change(c) } }
    // Above the words, or below them where there is no room.
    let seen = at.intersection(view.bounds), r = seen.isNull ? NSRect(x: view.bounds.midX, y: view.bounds.midY, width: 0, height: 0) : seen, x = min(max(r.midX - 128, 8), view.bounds.width - 264), over = r.minY - 48
    Popup.show(box, from: NSRect(x: x, y: over > 48 ? over : r.maxY + 4, width: 256, height: 0), in: view, focus: f) }
}
